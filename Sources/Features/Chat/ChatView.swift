import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var state: AppState

    struct Message: Identifiable, Codable, Equatable {
        enum Role: String, Codable { case user, assistant }
        let id: UUID
        let role: Role
        let text: String
        let at: Date
        var model: String?
        var failed: Bool = false

        init(role: Role, text: String, at: Date = Date(), model: String? = nil, failed: Bool = false) {
            self.id = UUID()
            self.role = role
            self.text = text
            self.at = at
            self.model = model
            self.failed = failed
        }
    }

    @State private var messages: [Message] = []
    @State private var draft = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @FocusState private var composerFocused: Bool
    @State private var didLoad = false

    private var storageKey: String {
        "chat.history." + (state.actor?.workspaceId ?? "anon")
    }

    private var suggestions: [String] {
        [
            "What can my teammates do on this plan?",
            "Summarize my workspace budget.",
            "Draft a short status update for my team."
        ]
    }

    var body: some View {
        TabScaffold(title: "Chat") {
            VStack(spacing: 0) {
                if state.isOffline {
                    OfflineBanner()
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            if messages.isEmpty {
                                welcome
                                    .padding(.top, 26)
                            }

                            ForEach(messages) { message in
                                bubble(message)
                                    .id(message.id)
                            }

                            if isSending {
                                typingIndicator
                                    .id("typing")
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 14)
                        .padding(.bottom, 18)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: messages.count) { _ in
                        scrollToEnd(proxy)
                    }
                    .onChange(of: isSending) { _ in
                        scrollToEnd(proxy)
                    }
                }

                if let errorMessage {
                    ErrorBanner(message: errorMessage) {
                        Task { await resendLast() }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }

                composer
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            loadHistory()
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 11) {
                    OrbView(size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("AloopClaw assistant")
                            .font(.headline)
                            .foregroundStyle(Theme.text)
                        Text("Grounded in your workspace, teammates and budget.")
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                    }
                }
                Text("Ask about your teammates, plan a task, or get a second opinion before a run ships.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .cardStyle()

            VStack(alignment: .leading, spacing: 10) {
                Text("TRY ASKING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(Theme.tertiary)
                ForEach(suggestions, id: \.self) { suggestion in
                    Button {
                        draft = suggestion
                        send()
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "arrow.up.right")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Theme.accentBright)
                            Text(suggestion)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.text.opacity(0.9))
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func bubble(_ message: Message) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .user { Spacer(minLength: 44) }

            if message.role == .assistant {
                OrbView(size: 26)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 5) {
                Text(message.text)
                    .font(.system(size: 15))
                    .foregroundStyle(message.role == .user ? Color.white : Theme.text)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .background(
                        message.role == .user
                            ? Theme.accent
                            : (message.failed ? Theme.danger.opacity(0.13) : Theme.card),
                        in: RoundedRectangle(cornerRadius: 17, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .stroke(message.role == .assistant ? Theme.stroke : .clear, lineWidth: 1)
                    )

                HStack(spacing: 5) {
                    if message.failed {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.danger)
                    }
                    Text(Formatters.clock(message.at))
                        .font(.system(size: 9))
                        .foregroundStyle(Theme.tertiary)
                    if let model = message.model, !model.isEmpty {
                        Text(model.components(separatedBy: "/").last ?? model)
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.tertiary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 4)
            }

            if message.role == .assistant { Spacer(minLength: 44) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.role == .user ? "You" : "Assistant") said: \(message.text)")
    }

    private var typingIndicator: some View {
        HStack(alignment: .bottom, spacing: 8) {
            OrbView(size: 26)
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { index in
                    Circle()
                        .fill(Theme.secondary)
                        .frame(width: 6, height: 6)
                        .opacity(0.35)
                        .scaleEffect(1)
                        .animation(
                            .easeInOut(duration: 0.6).repeatForever().delay(Double(index) * 0.15),
                            value: isSending
                        )
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
            Spacer(minLength: 44)
        }
        .accessibilityLabel("Assistant is typing")
    }

    private var composer: some View {
        VStack(spacing: 0) {
            DividerLine()
            HStack(alignment: .bottom, spacing: 10) {
                ZStack(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text("Message AloopClaw")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.tertiary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .allowsHitTesting(false)
                    }
                    TextField("", text: $draft, axis: .vertical)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1...5)
                        .focused($composerFocused)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .submitLabel(.send)
                        .onSubmit { send() }
                        .accessibilityIdentifier("chatComposer")
                }
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )

                Button {
                    send()
                } label: {
                    ZStack {
                        Circle()
                            .fill(canSend ? Theme.accent : Theme.cardAlt)
                            .frame(width: 42, height: 42)
                        if isSending {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(canSend ? .white : Theme.tertiary)
                        }
                    }
                }
                .disabled(!canSend)
                .accessibilityLabel("Send message")
            }
            .padding(.horizontal, 20)
            .padding(.top, 10)
            .padding(.bottom, 6)
        }
        .background(Theme.bg.opacity(0.96))
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if isSending {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }
        draft = ""
        errorMessage = nil
        messages.append(Message(role: .user, text: text))
        persist()
        Task { await requestReply() }
    }

    private func resendLast() async {
        errorMessage = nil
        messages.removeAll { $0.role == .assistant && $0.failed }
        guard messages.last?.role == .user else { return }
        await requestReply()
    }

    private func requestReply() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }

        guard let index = messages.lastIndex(where: { $0.role == .user }) else { return }
        let last = messages[index]
        let history = messages[..<index]
            .filter { !$0.failed }
            .suffix(12)
            .map { ChatTurn(role: $0.role.rawValue, content: $0.text) }

        do {
            let reply: ChatReply = try await state.api.post(
                "/api/chat",
                body: ChatRequest(message: last.text, history: Array(history)),
                timeout: 90
            )
            let answer = reply.reply.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = answer.isEmpty ? "I couldn't put an answer together. Try rephrasing that." : answer
            messages.append(Message(role: .assistant, text: text, model: reply.model))
            persist()
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
                errorMessage = "Your session expired. Sign in again, then resend."
            } else {
                errorMessage = APIError.describe(error)
            }
            messages.append(Message(role: .assistant, text: "That message didn't go through. Your text is saved — tap resend.", failed: true))
            persist()
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(messages.suffix(60)) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private func loadHistory() {
        guard
            let data = UserDefaults.standard.data(forKey: storageKey),
            let saved = try? JSONDecoder().decode([Message].self, from: data)
        else { return }
        messages = saved
    }
}
