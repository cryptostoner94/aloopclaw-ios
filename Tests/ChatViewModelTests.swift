import XCTest
@testable import AloopClaw

@MainActor
final class ChatViewModelTests: XCTestCase {
    private var directory: URL!
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        suite = "chatvm.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeModel(_ respond: @escaping ChatViewModel.Responder) -> ChatViewModel {
        let model = ChatViewModel(defaults: defaults, respond: respond)
        model.load(workspaceKey: "ws", directory: directory)
        return model
    }

    private func waitUntilIdle(_ model: ChatViewModel, file: StaticString = #filePath, line: UInt = #line) async {
        for _ in 0..<200 where model.isSending {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertFalse(model.isSending, "Request never finished", file: file, line: line)
    }

    func testSendCreatesConversationAndStoresReplyWithMetadata() async {
        var captured: [ChatRequest] = []
        let model = makeModel { request in
            captured.append(request)
            return ChatReply(reply: "Hello **there**", provider: "openrouter", model: "openai/gpt-4o-mini", inputTokens: 10, outputTokens: 5)
        }
        model.draft = "  Hi there  "
        XCTAssertTrue(model.canSend)
        model.send()
        XCTAssertEqual(model.draft, "")
        XCTAssertTrue(model.isAwaitingReply)
        await waitUntilIdle(model)

        XCTAssertEqual(model.conversations.count, 1)
        XCTAssertEqual(model.title, "Hi there")
        XCTAssertEqual(model.messages.map(\.role), [.user, .assistant])
        XCTAssertEqual(model.messages.last?.text, "Hello **there**")
        XCTAssertEqual(model.messages.last?.tokenCount, 15)
        XCTAssertNotNil(model.messages.last?.latencyMs)
        XCTAssertEqual(model.revealingID, model.messages.last?.id)
        XCTAssertEqual(captured.first?.message, "Hi there")
        XCTAssertEqual(captured.first?.history.count, 0)

        // Persisted: a fresh model on the same workspace sees it.
        let reloaded = makeModel { _ in ChatReply(reply: "", provider: nil, model: nil, inputTokens: nil, outputTokens: nil) }
        XCTAssertEqual(reloaded.messages.count, 2)
    }

    func testFollowUpSendsHistory() async {
        var captured: [ChatRequest] = []
        let model = makeModel { request in
            captured.append(request)
            return ChatReply(reply: "answer \(captured.count)", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "first")
        await waitUntilIdle(model)
        model.send(text: "second")
        await waitUntilIdle(model)
        XCTAssertEqual(captured.last?.message, "second")
        XCTAssertEqual(captured.last?.history.map(\.content), ["first", "answer 1"])
    }

    func testFailureAddsResendableBubbleAndRetryRecovers() async {
        var shouldFail = true
        let model = makeModel { _ in
            if shouldFail { throw APIError.offline }
            return ChatReply(reply: "Back online", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "ping")
        await waitUntilIdle(model)
        XCTAssertEqual(model.errorMessage, APIError.offline.errorDescription)
        XCTAssertEqual(model.messages.last?.failed, true)

        shouldFail = false
        model.retryFailed()
        await waitUntilIdle(model)
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.messages.map(\.text), ["ping", "Back online"])
        XCTAssertFalse(model.messages.contains(where: \.failed))
    }

    func testStopCancelsWithoutFailure() async {
        let model = makeModel { _ in
            try await Task.sleep(nanoseconds: 5_000_000_000)
            return ChatReply(reply: "late", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "long question")
        XCTAssertTrue(model.isSending)
        model.stop()
        XCTAssertFalse(model.isSending)
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(model.messages.map(\.text), ["long question"])
        XCTAssertNil(model.errorMessage)
    }

    func testRegenerateReplacesLatestReply() async {
        var count = 0
        let model = makeModel { _ in
            count += 1
            return ChatReply(reply: "reply \(count)", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "q")
        await waitUntilIdle(model)
        let replyID = try? XCTUnwrap(model.lastAssistantID)
        model.regenerate(replyID!)
        await waitUntilIdle(model)
        XCTAssertEqual(model.messages.map(\.text), ["q", "reply 2"])
    }

    func testEditTruncatesAndResends() async {
        var prompts: [String] = []
        let model = makeModel { request in
            prompts.append(request.message)
            return ChatReply(reply: "re: \(request.message)", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "draft one")
        await waitUntilIdle(model)
        model.send(text: "follow up")
        await waitUntilIdle(model)
        let firstID = model.messages[0].id
        model.edit(firstID, to: "draft two")
        await waitUntilIdle(model)
        XCTAssertEqual(model.messages.map(\.text), ["draft two", "re: draft two"])
        XCTAssertEqual(model.title, "draft two")
        XCTAssertEqual(prompts, ["draft one", "follow up", "draft two"])
    }

    func testConversationManagement() async {
        let model = makeModel { request in
            ChatReply(reply: "ok \(request.message)", provider: nil, model: nil, inputTokens: nil, outputTokens: nil)
        }
        model.send(text: "alpha")
        await waitUntilIdle(model)
        let alpha = model.currentID!
        model.startNewConversation()
        XCTAssertNil(model.current)
        model.send(text: "beta")
        await waitUntilIdle(model)
        let beta = model.currentID!
        XCTAssertNotEqual(alpha, beta)
        XCTAssertEqual(model.conversations.first?.id, beta)

        model.togglePin(alpha)
        XCTAssertEqual(model.conversations.first?.id, alpha)
        model.rename(alpha, to: "  Renamed  ")
        XCTAssertEqual(model.conversations.first?.title, "Renamed")
        XCTAssertEqual(model.filtered("ok beta").map(\.id), [beta])

        model.select(alpha)
        model.delete(alpha)
        XCTAssertEqual(model.conversations.map(\.id), [beta])
        XCTAssertEqual(model.currentID, beta)

        model.deleteAll()
        XCTAssertTrue(model.conversations.isEmpty)
        let reloaded = makeModel { _ in ChatReply(reply: "", provider: nil, model: nil, inputTokens: nil, outputTokens: nil) }
        XCTAssertTrue(reloaded.conversations.isEmpty)
    }

    func testRejectsOverlongMessage() {
        let model = makeModel { _ in ChatReply(reply: "", provider: nil, model: nil, inputTokens: nil, outputTokens: nil) }
        model.draft = String(repeating: "a", count: ChatViewModel.maxMessageLength + 1)
        XCTAssertFalse(model.canSend)
        model.send()
        XCTAssertNotNil(model.errorMessage)
        XCTAssertTrue(model.conversations.isEmpty)
    }

    func testTurnIntoTaskFindsPrompt() async {
        let model = makeModel { _ in ChatReply(reply: "Plan: do X", provider: nil, model: nil, inputTokens: nil, outputTokens: nil) }
        model.send(text: "Plan the launch")
        await waitUntilIdle(model)
        let reply = model.messages[1]
        XCTAssertEqual(model.prompt(for: reply.id)?.text, "Plan the launch")
    }
}
