import XCTest
@testable import AloopClaw

final class ConversationTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testAutoTitle() {
        XCTAssertEqual(Conversation.autoTitle(from: "  \n# Plan the **launch**\nmore"), "Plan the launch")
        XCTAssertEqual(Conversation.autoTitle(from: "   "), Conversation.untitled)
        let long = Conversation.autoTitle(from: "Summarize every teammate's spend this month and flag anything above the cap please")
        XCTAssertTrue(long.hasSuffix("…"))
        XCTAssertLessThanOrEqual(long.count, 49)
        XCTAssertFalse(long.contains("  "))
    }

    func testHistorySkipsFailedAndRespectsLimits() {
        let messages = [
            ChatMessage(role: .user, text: "one"),
            ChatMessage(role: .assistant, text: "two"),
            ChatMessage(role: .assistant, text: "oops", failed: true),
            ChatMessage(role: .user, text: "three"),
            ChatMessage(role: .assistant, text: "four"),
            ChatMessage(role: .user, text: "current")
        ]
        let all = ChatContext.history(before: 5, in: messages)
        XCTAssertEqual(all.map(\.content), ["one", "two", "three", "four"])
        XCTAssertEqual(all.map(\.role), ["user", "assistant", "user", "assistant"])

        let limited = ChatContext.history(before: 5, in: messages, maxTurns: 2)
        XCTAssertEqual(limited.map(\.content), ["three", "four"])

        let budget = ChatContext.history(before: 5, in: messages, maxCharacters: 9)
        XCTAssertEqual(budget.map(\.content), ["three", "four"])

        XCTAssertEqual(ChatContext.history(before: 0, in: messages).count, 0)
    }

    func testDaySeparators() {
        let calendar = Calendar(identifier: .gregorian)
        let day1 = Date(timeIntervalSince1970: 1_700_000_000)
        let messages = [
            ChatMessage(role: .user, text: "a", at: day1),
            ChatMessage(role: .assistant, text: "b", at: day1.addingTimeInterval(60)),
            ChatMessage(role: .user, text: "c", at: day1.addingTimeInterval(86_400 * 2))
        ]
        XCTAssertTrue(ChatContext.startsNewDay(at: 0, in: messages, calendar: calendar))
        XCTAssertFalse(ChatContext.startsNewDay(at: 1, in: messages, calendar: calendar))
        XCTAssertTrue(ChatContext.startsNewDay(at: 2, in: messages, calendar: calendar))
    }

    func testArchiveRoundTripSortsAndDropsEmpty() throws {
        let archive = ConversationArchive(workspaceKey: "ws/1", directory: directory)
        let old = Conversation(title: "Old", createdAt: Date(timeIntervalSince1970: 1), messages: [ChatMessage(role: .user, text: "x", at: Date(timeIntervalSince1970: 1))])
        let new = Conversation(title: "New", createdAt: Date(timeIntervalSince1970: 5), messages: [ChatMessage(role: .user, text: "y", at: Date(timeIntervalSince1970: 5))])
        var pinned = Conversation(title: "Pinned", createdAt: Date(timeIntervalSince1970: 0), messages: [ChatMessage(role: .user, text: "z", at: Date(timeIntervalSince1970: 0))])
        pinned.pinned = true
        let empty = Conversation(title: "Empty")
        try archive.save([old, empty, new, pinned])

        let loaded = archive.load()
        XCTAssertEqual(loaded.map(\.title), ["Pinned", "New", "Old"])
        XCTAssertTrue(archive.fileURL.lastPathComponent.contains("ws_1"))

        archive.erase()
        XCTAssertTrue(archive.load().isEmpty)
    }

    func testLegacyHistoryMigration() throws {
        let suite = "test.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        // Exact JSON shape written by 1.0's ChatView.Message (default JSONEncoder date strategy).
        let id = UUID().uuidString
        let legacy = """
        [{"id":"\(id)","role":"user","text":"Summarize my budget","at":700000000,"failed":false},
         {"id":"\(UUID().uuidString)","role":"assistant","text":"You have $2 left.","at":700000010,"model":"openai/gpt-4o-mini","failed":false}]
        """
        defaults.set(Data(legacy.utf8), forKey: "chat.history.ws")

        let migrated = try XCTUnwrap(ConversationArchive.migrateLegacyHistory(defaults: defaults, legacyKey: "chat.history.ws"))
        XCTAssertEqual(migrated.title, "Summarize my budget")
        XCTAssertEqual(migrated.messages.count, 2)
        XCTAssertEqual(migrated.messages[0].id.uuidString, id)
        XCTAssertEqual(migrated.messages[1].modelShortName, "gpt-4o-mini")
        XCTAssertNil(defaults.data(forKey: "chat.history.ws"), "Legacy key should be removed after migration.")
        XCTAssertNil(ConversationArchive.migrateLegacyHistory(defaults: defaults, legacyKey: "chat.history.ws"))
    }

    func testPreviewSearchAndTranscript() {
        let conversation = Conversation(title: "Budget", messages: [
            ChatMessage(role: .user, text: "How much is left?"),
            ChatMessage(role: .assistant, text: "```markdown\n**$2.00** remaining\n```")
        ])
        XCTAssertEqual(conversation.preview, "**$2.00** remaining")
        XCTAssertTrue(conversation.matches("remaining"))
        XCTAssertTrue(conversation.matches("budg"))
        XCTAssertFalse(conversation.matches("teammate"))
        let transcript = conversation.transcript()
        XCTAssertTrue(transcript.hasPrefix("Budget — AloopClaw chat"))
        XCTAssertTrue(transcript.contains("You:\nHow much is left?"))
        XCTAssertTrue(transcript.contains("AloopClaw:\n**$2.00** remaining"))
    }
}
