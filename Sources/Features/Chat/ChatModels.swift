import Foundation

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }

    var id: UUID
    var role: Role
    var text: String
    var at: Date
    var model: String?
    var failed: Bool
    var inputTokens: Int?
    var outputTokens: Int?
    var latencyMs: Int?

    init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        at: Date = Date(),
        model: String? = nil,
        failed: Bool = false,
        inputTokens: Int? = nil,
        outputTokens: Int? = nil,
        latencyMs: Int? = nil
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.at = at
        self.model = model
        self.failed = failed
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.latencyMs = latencyMs
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, text, at, model, failed, inputTokens, outputTokens, latencyMs
    }

    // Tolerant decoding: reads the 1.0 history format (id, role, text, at, model, failed)
    // as well as the current one.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? container.decode(UUID.self, forKey: .id)) ?? UUID()
        role = try container.decode(Role.self, forKey: .role)
        text = try container.decode(String.self, forKey: .text)
        at = (try? container.decode(Date.self, forKey: .at)) ?? Date()
        model = try container.decodeIfPresent(String.self, forKey: .model)
        failed = (try container.decodeIfPresent(Bool.self, forKey: .failed)) ?? false
        inputTokens = try container.decodeIfPresent(Int.self, forKey: .inputTokens)
        outputTokens = try container.decodeIfPresent(Int.self, forKey: .outputTokens)
        latencyMs = try container.decodeIfPresent(Int.self, forKey: .latencyMs)
    }

    /// Short model name, e.g. "gpt-4o-mini" from "openai/gpt-4o-mini".
    var modelShortName: String? {
        guard let model, !model.isEmpty else { return nil }
        return model.components(separatedBy: "/").last ?? model
    }

    var tokenCount: Int? {
        guard inputTokens != nil || outputTokens != nil else { return nil }
        return (inputTokens ?? 0) + (outputTokens ?? 0)
    }
}

struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var pinned: Bool
    var messages: [ChatMessage]

    init(id: UUID = UUID(), title: String = Conversation.untitled, createdAt: Date = Date(), pinned: Bool = false, messages: [ChatMessage] = []) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = messages.last?.at ?? createdAt
        self.pinned = pinned
        self.messages = messages
    }

    static let untitled = "New chat"

    var preview: String {
        guard let last = messages.last(where: { !$0.failed }) ?? messages.last else { return "No messages yet" }
        let flat = MarkdownParser.plainText(last.text)
            .replacingOccurrences(of: "```", with: "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return (last.role == .user ? "You: " : "") + String(flat.prefix(140))
    }

    func matches(_ query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        if title.localizedCaseInsensitiveContains(needle) { return true }
        return messages.contains { $0.text.localizedCaseInsensitiveContains(needle) }
    }

    /// A short title from the first prompt: first line, no Markdown punctuation, at most 48 characters on a word boundary.
    static func autoTitle(from prompt: String) -> String {
        let firstLine = prompt
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
        let cleaned = firstLine
            .trimmingCharacters(in: CharacterSet(charactersIn: "#>*-_`~ "))
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "`", with: "")
        guard !cleaned.isEmpty else { return untitled }
        guard cleaned.count > 48 else { return cleaned }
        let cut = String(cleaned.prefix(48))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > 24 {
            return String(cut[..<space]) + "…"
        }
        return cut + "…"
    }

    /// Plain-text transcript for sharing.
    func transcript(dateFormatter: DateFormatter? = nil) -> String {
        let formatter = dateFormatter ?? {
            let f = DateFormatter()
            f.dateStyle = .medium
            f.timeStyle = .short
            return f
        }()
        var lines = ["\(title) — AloopClaw chat", formatter.string(from: createdAt), ""]
        for message in messages where !message.failed {
            lines.append(message.role == .user ? "You:" : "AloopClaw:")
            lines.append(MarkdownParser.plainText(message.text))
            lines.append("")
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum ChatContext {
    /// Turns sent with a request: the newest successful turns before `index`, oldest first,
    /// bounded by turn count and total characters so long chats stay within the model's context.
    static func history(before index: Int, in messages: [ChatMessage], maxTurns: Int = 16, maxCharacters: Int = 12_000) -> [ChatTurn] {
        guard index > 0, index <= messages.count else { return [] }
        var picked: [ChatTurn] = []
        var budget = maxCharacters
        for message in messages[..<index].reversed() where !message.failed {
            let content = MarkdownParser.plainText(message.text)
            guard !content.isEmpty else { continue }
            if content.count > budget { break }
            budget -= content.count
            picked.append(ChatTurn(role: message.role.rawValue, content: content))
            if picked.count == maxTurns { break }
        }
        return picked.reversed()
    }

    /// The day header shown above a message when it starts a new calendar day.
    static func startsNewDay(at index: Int, in messages: [ChatMessage], calendar: Calendar = .current) -> Bool {
        guard messages.indices.contains(index) else { return false }
        guard index > 0 else { return true }
        return !calendar.isDate(messages[index].at, inSameDayAs: messages[index - 1].at)
    }
}

/// Saves conversations as one JSON file per workspace in Application Support.
struct ConversationArchive {
    static let maxConversations = 100
    static let maxMessagesPerConversation = 400

    let fileURL: URL

    init(workspaceKey: String, directory: URL? = nil) {
        let base = directory
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let safeKey = workspaceKey.unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" ? String($0) : "_" }
            .joined()
        fileURL = base
            .appendingPathComponent("Chats", isDirectory: true)
            .appendingPathComponent("conversations-\(safeKey.isEmpty ? "anon" : safeKey).json")
    }

    func load() -> [Conversation] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([Conversation].self, from: data)) ?? []
    }

    func save(_ conversations: [Conversation]) throws {
        let trimmed = Self.sorted(conversations.filter { !$0.messages.isEmpty })
            .prefix(Self.maxConversations)
            .map { conversation -> Conversation in
                var copy = conversation
                if copy.messages.count > Self.maxMessagesPerConversation {
                    copy.messages = Array(copy.messages.suffix(Self.maxMessagesPerConversation))
                }
                return copy
            }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Array(trimmed))
        try data.write(to: fileURL, options: [.atomic])
    }

    func erase() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Pinned first, then most recently active.
    static func sorted(_ conversations: [Conversation]) -> [Conversation] {
        conversations.sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned { return lhs.pinned }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    /// Moves the single 1.0 history (UserDefaults "chat.history.<workspace>") into a conversation and removes the old key.
    static func migrateLegacyHistory(defaults: UserDefaults, legacyKey: String) -> Conversation? {
        guard let data = defaults.data(forKey: legacyKey) else { return nil }
        defer { defaults.removeObject(forKey: legacyKey) }
        guard let messages = try? JSONDecoder().decode([ChatMessage].self, from: data), !messages.isEmpty else { return nil }
        let title = messages.first(where: { $0.role == .user }).map { Conversation.autoTitle(from: $0.text) } ?? Conversation.untitled
        return Conversation(title: title, createdAt: messages.first?.at ?? Date(), messages: messages)
    }
}
