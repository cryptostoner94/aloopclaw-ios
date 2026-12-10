import Foundation
import SwiftUI

/// Owns the chat conversations for the signed-in workspace: sending, stopping,
/// regenerating, editing and persisting messages.
@MainActor
final class ChatViewModel: ObservableObject {
    typealias Responder = (ChatRequest) async throws -> ChatReply

    static let maxMessageLength = 8_000

    @Published private(set) var conversations: [Conversation] = []
    @Published private(set) var currentID: UUID?
    @Published private(set) var isSending = false
    @Published private(set) var pendingConversationID: UUID?
    @Published var errorMessage: String?
    @Published var draft = ""
    /// The reply currently being revealed with the typing animation.
    @Published private(set) var revealingID: UUID?

    var onUnauthorized: (() async -> Void)?

    private let respond: Responder
    private var archive: ConversationArchive?
    private var workspaceKey: String?
    private var inFlight: Task<Void, Never>?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, respond: @escaping Responder) {
        self.defaults = defaults
        self.respond = respond
    }

    convenience init(api: APIClient = .shared) {
        self.init(respond: { request in
            try await api.post("/api/chat", body: request, timeout: 90)
        })
    }

    // MARK: - Loading

    /// Loads the workspace's conversations, migrating the 1.0 single-thread history once.
    func load(workspaceKey key: String, directory: URL? = nil) {
        guard key != workspaceKey else { return }
        inFlight?.cancel()
        workspaceKey = key
        let archive = ConversationArchive(workspaceKey: key, directory: directory)
        self.archive = archive
        var loaded = archive.load()
        if let legacy = ConversationArchive.migrateLegacyHistory(defaults: defaults, legacyKey: "chat.history." + key) {
            loaded.append(legacy)
            try? archive.save(loaded)
        }
        conversations = ConversationArchive.sorted(loaded)
        currentID = conversations.first?.id
        isSending = false
        pendingConversationID = nil
        errorMessage = nil
        revealingID = nil
    }

    // MARK: - Derived state

    var current: Conversation? {
        guard let currentID else { return nil }
        return conversations.first { $0.id == currentID }
    }

    var messages: [ChatMessage] { current?.messages ?? [] }

    var title: String { current?.title ?? "Chat" }

    /// True while a reply for the open conversation is outstanding.
    var isAwaitingReply: Bool { isSending && pendingConversationID == currentID && currentID != nil }

    var canSend: Bool {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        return !text.isEmpty && text.count <= Self.maxMessageLength && !isSending
    }

    var lastAssistantID: UUID? {
        messages.last(where: { $0.role == .assistant && !$0.failed })?.id
    }

    func filtered(_ query: String) -> [Conversation] {
        conversations.filter { $0.matches(query) }
    }

    // MARK: - Conversations

    func startNewConversation() {
        guard !isSending else { return }
        currentID = nil
        draft = ""
        errorMessage = nil
    }

    func select(_ id: UUID) {
        guard conversations.contains(where: { $0.id == id }) else { return }
        currentID = id
        errorMessage = nil
        revealingID = nil
    }

    func rename(_ id: UUID, to title: String) {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        mutate(id) { $0.title = String(cleaned.prefix(80)) }
        persist()
    }

    func togglePin(_ id: UUID) {
        mutate(id) { $0.pinned.toggle() }
        conversations = ConversationArchive.sorted(conversations)
        persist()
    }

    func delete(_ id: UUID) {
        if pendingConversationID == id { stop() }
        conversations.removeAll { $0.id == id }
        if currentID == id { currentID = conversations.first?.id }
        persist()
    }

    func deleteAll() {
        stop()
        conversations.removeAll()
        currentID = nil
        archive?.erase()
    }

    // MARK: - Messages

    func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        guard text.count <= Self.maxMessageLength else {
            errorMessage = "That message is too long. Keep it under \(Self.maxMessageLength.formatted()) characters."
            return
        }
        draft = ""
        send(text: text)
    }

    func send(text: String) {
        guard !isSending else { return }
        errorMessage = nil
        let id = ensureConversation(firstPrompt: text)
        mutate(id) { conversation in
            conversation.messages.removeAll { $0.failed }
            conversation.messages.append(ChatMessage(role: .user, text: text))
            conversation.updatedAt = Date()
        }
        conversations = ConversationArchive.sorted(conversations)
        persist()
        requestReply(in: id)
    }

    /// Cancels the outstanding request. Nothing is recorded as failed.
    func stop() {
        inFlight?.cancel()
        inFlight = nil
        isSending = false
        pendingConversationID = nil
    }

    /// Replaces the given assistant reply (and anything after it) with a fresh answer.
    func regenerate(_ messageID: UUID) {
        guard !isSending, let id = currentID, let conversation = current,
              let index = conversation.messages.firstIndex(where: { $0.id == messageID }),
              conversation.messages[index].role == .assistant else { return }
        mutate(id) { $0.messages.removeSubrange(index...) }
        guard current?.messages.last?.role == .user else { return }
        persist()
        requestReply(in: id)
    }

    /// Rewrites a sent prompt: the conversation is cut back to that prompt and answered again.
    func edit(_ messageID: UUID, to newText: String) {
        let text = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSending, !text.isEmpty, let id = currentID, let conversation = current,
              let index = conversation.messages.firstIndex(where: { $0.id == messageID }),
              conversation.messages[index].role == .user else { return }
        mutate(id) { conversation in
            conversation.messages.removeSubrange(index...)
            conversation.messages.append(ChatMessage(role: .user, text: text))
            conversation.updatedAt = Date()
            if index == 0 { conversation.title = Conversation.autoTitle(from: text) }
        }
        persist()
        requestReply(in: id)
    }

    func retryFailed() {
        guard !isSending, let id = currentID else { return }
        errorMessage = nil
        mutate(id) { $0.messages.removeAll { $0.failed } }
        guard current?.messages.last?.role == .user else { return }
        persist()
        requestReply(in: id)
    }

    func deleteMessage(_ messageID: UUID) {
        guard let id = currentID else { return }
        mutate(id) { $0.messages.removeAll { $0.id == messageID } }
        if current?.messages.isEmpty == true {
            conversations.removeAll { $0.id == id }
            currentID = conversations.first?.id
        }
        persist()
    }

    func finishReveal(_ messageID: UUID) {
        if revealingID == messageID { revealingID = nil }
    }

    /// The prompt that produced an assistant reply, used for "Turn into task".
    func prompt(for assistantID: UUID) -> ChatMessage? {
        guard let index = messages.firstIndex(where: { $0.id == assistantID }) else { return nil }
        return messages[..<index].last { $0.role == .user }
    }

    // MARK: - Networking

    private func requestReply(in conversationID: UUID) {
        guard let conversation = conversations.first(where: { $0.id == conversationID }),
              let index = conversation.messages.lastIndex(where: { $0.role == .user }) else { return }
        let prompt = conversation.messages[index].text
        let history = ChatContext.history(before: index, in: conversation.messages)
        let request = ChatRequest(message: prompt, history: history)

        isSending = true
        pendingConversationID = conversationID
        let started = Date()

        inFlight = Task { [weak self] in
            guard let self else { return }
            do {
                let reply = try await self.respond(request)
                try Task.checkCancellation()
                self.handle(reply: reply, in: conversationID, latency: Date().timeIntervalSince(started))
            } catch is CancellationError {
                // Stopped by the user: leave the prompt in place, no failure bubble.
            } catch APIError.cancelled {
                // Same as above, surfaced by URLSession.
            } catch {
                await self.handle(error: error, in: conversationID)
            }
        }
    }

    private func handle(reply: ChatReply, in conversationID: UUID, latency: TimeInterval) {
        guard pendingConversationID == conversationID else { return }
        let answer = MarkdownParser.plainText(reply.reply)
        let message = ChatMessage(
            role: .assistant,
            text: answer.isEmpty ? "I couldn't put an answer together. Try rephrasing that." : answer,
            model: reply.model,
            inputTokens: reply.inputTokens,
            outputTokens: reply.outputTokens,
            latencyMs: Int((latency * 1000).rounded())
        )
        mutate(conversationID) { conversation in
            conversation.messages.append(message)
            conversation.updatedAt = message.at
        }
        if currentID == conversationID { revealingID = message.id }
        isSending = false
        pendingConversationID = nil
        inFlight = nil
        persist()
    }

    private func handle(error: Error, in conversationID: UUID) async {
        guard pendingConversationID == conversationID else { return }
        isSending = false
        pendingConversationID = nil
        inFlight = nil
        if let apiError = error as? APIError, apiError == .unauthorized {
            errorMessage = "Your session expired. Sign in again, then resend."
            persist()
            await onUnauthorized?()
            return
        }
        errorMessage = APIError.describe(error)
        mutate(conversationID) { conversation in
            conversation.messages.append(ChatMessage(role: .assistant, text: "That message didn't go through. Your text is saved — tap resend.", failed: true))
        }
        persist()
    }

    // MARK: - Helpers

    private func ensureConversation(firstPrompt: String) -> UUID {
        if let currentID, conversations.contains(where: { $0.id == currentID }) { return currentID }
        let conversation = Conversation(title: Conversation.autoTitle(from: firstPrompt))
        conversations.insert(conversation, at: 0)
        currentID = conversation.id
        return conversation.id
    }

    private func mutate(_ id: UUID, _ change: (inout Conversation) -> Void) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        change(&conversations[index])
    }

    private func persist() {
        guard let archive else { return }
        try? archive.save(conversations)
    }
}
