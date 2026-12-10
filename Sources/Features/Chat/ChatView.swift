import SwiftUI

struct ChatView: View {
    @EnvironmentObject private var state: AppState
    @StateObject private var chat = ChatViewModel()

    @FocusState private var composerFocused: Bool
    @State private var showConversations = false
    @State private var isAtBottom = true
    @State private var editing: EditDraft?
    @State private var taskDraft: TaskDraft?
    @State private var runRef: RunRef?
    @State private var confirmDeleteCurrent = false

    struct EditDraft: Identifiable { let id: UUID; var text: String }
    struct TaskDraft: Identifiable { let id = UUID(); let title: String; let instructions: String }
    private struct RunRef: Identifiable { let id: String }

    private static let bottomAnchor = "chat-bottom"
    private static let typingAnchor = "chat-typing"

    var body: some View {
        TabScaffold(title: chat.current == nil ? "Chat" : chat.title, displayMode: .inline) {
            VStack(spacing: 0) {
                if state.isOffline {
                    OfflineBanner()
                        .padding(.horizontal, 16)
                        .padding(.top, 6)
                }

                messageList

                if let errorMessage = chat.errorMessage {
                    ErrorBanner(message: errorMessage, retryTitle: "Resend") {
                        chat.retryFailed()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                ChatComposer(chat: chat, focused: $composerFocused)
            }
            .animation(.easeOut(duration: 0.2), value: chat.errorMessage)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showConversations = true
                    } label: {
                        Image(systemName: "sidebar.leading")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    .accessibilityLabel("Conversations")
                    .accessibilityIdentifier("chatConversations")
                }
                ToolbarItem(placement: .principal) {
                    titleMenu
                }
            }
        }
        .task(id: state.actor?.workspaceId ?? "anon") {
            chat.onUnauthorized = { [state] in await state.bootstrap() }
            chat.load(workspaceKey: state.actor?.workspaceId ?? "anon")
        }
        .sheet(isPresented: $showConversations) {
            ConversationListView(chat: chat)
        }
        .sheet(item: $editing) { draft in
            EditMessageSheet(text: draft.text) { newText in
                chat.edit(draft.id, to: newText)
            }
        }
        .sheet(item: $taskDraft) { draft in
            NewTaskView(template: nil, teammate: nil, initialTitle: draft.title, initialInstructions: draft.instructions) { run in
                Task {
                    try? await Task.sleep(nanoseconds: 550_000_000)
                    runRef = RunRef(id: run.id)
                }
            }
            .environmentObject(state)
        }
        .sheet(item: $runRef) { ref in
            RunDetailView(runID: ref.id)
                .environmentObject(state)
        }
        .confirmationDialog("Delete this chat?", isPresented: $confirmDeleteCurrent, titleVisibility: .visible) {
            Button("Delete chat", role: .destructive) {
                if let id = chat.currentID { chat.delete(id) }
            }
        } message: {
            Text("The messages are removed from this device.")
        }
    }

    // MARK: - Title

    private var titleMenu: some View {
        Menu {
            Button {
                chat.startNewConversation()
                composerFocused = true
            } label: {
                Label("New chat", systemImage: "square.and.pencil")
            }
            .disabled(chat.isSending)
            if let current = chat.current {
                ShareLink(item: current.transcript()) {
                    Label("Share transcript", systemImage: "square.and.arrow.up")
                }
                Button {
                    chat.togglePin(current.id)
                } label: {
                    Label(current.pinned ? "Unpin" : "Pin", systemImage: current.pinned ? "pin.slash" : "pin")
                }
                Button(role: .destructive) {
                    confirmDeleteCurrent = true
                } label: {
                    Label("Delete chat", systemImage: "trash")
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(chat.current == nil ? "New chat" : chat.title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
            }
            .frame(maxWidth: 220)
        }
        .accessibilityIdentifier("chatTitleMenu")
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if chat.messages.isEmpty {
                            ChatWelcome(name: state.displayName) { prompt in
                                chat.draft = prompt
                                chat.send()
                            }
                            .padding(.top, 18)
                        }

                        ForEach(Array(chat.messages.enumerated()), id: \.element.id) { index, message in
                            if ChatContext.startsNewDay(at: index, in: chat.messages) {
                                DaySeparator(date: message.at)
                            }
                            MessageRow(
                                message: message,
                                isLatestReply: message.id == chat.lastAssistantID,
                                isRevealing: message.id == chat.revealingID,
                                canAct: !chat.isSending,
                                onCopy: { copy(message) },
                                onRegenerate: { chat.regenerate(message.id) },
                                onEdit: { editing = EditDraft(id: message.id, text: message.text) },
                                onTurnIntoTask: { turnIntoTask(message) },
                                onDelete: { withAnimation { chat.deleteMessage(message.id) } },
                                onRetry: { chat.retryFailed() },
                                onRevealFinished: { chat.finishReveal(message.id) },
                                onRevealStep: { if isAtBottom { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) } }
                            )
                            .id(message.id)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                        }

                        if chat.isAwaitingReply {
                            TypingIndicator(onStop: { chat.stop() })
                                .id(Self.typingAnchor)
                                .transition(.opacity)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchor)
                            .onAppear { isAtBottom = true }
                            .onDisappear { isAtBottom = false }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 12)
                    .animation(.spring(response: 0.32, dampingFraction: 0.86), value: chat.messages.count)
                    .animation(.easeOut(duration: 0.2), value: chat.isAwaitingReply)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: chat.messages.count) { _, _ in scrollToEnd(proxy) }
                .onChange(of: chat.isAwaitingReply) { _, _ in scrollToEnd(proxy) }
                .onChange(of: chat.currentID) { _, _ in scrollToEnd(proxy, animated: false) }
                .onChange(of: composerFocused) { _, focused in
                    if focused { scrollToEnd(proxy) }
                }
                .onAppear { scrollToEnd(proxy, animated: false) }

                if !isAtBottom && !chat.messages.isEmpty {
                    Button {
                        scrollToEnd(proxy)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(Theme.text)
                            .frame(width: 36, height: 36)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(Theme.stroke, lineWidth: 1))
                            .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
                    }
                    .padding(.bottom, 10)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel("Scroll to latest message")
                }
            }
            .animation(.easeOut(duration: 0.18), value: isAtBottom)
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let action = { proxy.scrollTo(Self.bottomAnchor, anchor: .bottom) }
        if animated {
            withAnimation(.easeOut(duration: 0.25)) { action() }
        } else {
            DispatchQueue.main.async { action() }
        }
    }

    // MARK: - Actions

    private func copy(_ message: ChatMessage) {
        UIPasteboard.general.string = MarkdownParser.plainText(message.text)
        Haptics.tap()
    }

    private func turnIntoTask(_ message: ChatMessage) {
        let prompt = chat.prompt(for: message.id)?.text ?? ""
        let title = Conversation.autoTitle(from: prompt.isEmpty ? message.text : prompt)
        var instructions = prompt
        let answer = String(MarkdownParser.plainText(message.text).prefix(4_000))
        if !answer.isEmpty {
            instructions += (instructions.isEmpty ? "" : "\n\n") + "Context from chat:\n" + answer
        }
        taskDraft = TaskDraft(title: title == Conversation.untitled ? "" : title, instructions: instructions)
    }
}

// MARK: - Message row

struct MessageRow: View {
    let message: ChatMessage
    let isLatestReply: Bool
    let isRevealing: Bool
    let canAct: Bool
    let onCopy: () -> Void
    let onRegenerate: () -> Void
    let onEdit: () -> Void
    let onTurnIntoTask: () -> Void
    let onDelete: () -> Void
    let onRetry: () -> Void
    let onRevealFinished: () -> Void
    let onRevealStep: () -> Void

    var body: some View {
        Group {
            if message.role == .user {
                userBubble
            } else if message.failed {
                failedBubble
            } else {
                assistantBlock
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.role == .user ? "You" : "Assistant") said: \(MarkdownParser.plainText(message.text))")
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 52)
            VStack(alignment: .trailing, spacing: 4) {
                Text(message.text)
                    .font(.system(size: 15))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.84)], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 5, topTrailingRadius: 18, style: .continuous)
                    )
                    .contextMenu { userMenu }
                Text(Formatters.clock(message.at))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
                    .padding(.trailing, 4)
            }
        }
    }

    @ViewBuilder
    private var userMenu: some View {
        Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
        Button(action: onEdit) { Label("Edit and resend", systemImage: "pencil") }
            .disabled(!canAct)
        ShareLink(item: message.text) { Label("Share", systemImage: "square.and.arrow.up") }
        Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
    }

    private var failedBubble: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(Theme.danger)
                .font(.system(size: 16))
            VStack(alignment: .leading, spacing: 8) {
                Text(message.text)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Resend", action: onRetry)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accentBright)
                    .disabled(!canAct)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.danger.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.danger.opacity(0.25), lineWidth: 1))
    }

    private var assistantBlock: some View {
        HStack(alignment: .top, spacing: 10) {
            OrbView(size: 24)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                RevealingMarkdown(
                    text: message.text,
                    animate: isRevealing,
                    onStep: onRevealStep,
                    onFinished: onRevealFinished
                )
                .contextMenu { assistantMenu }

                if !isRevealing {
                    actionBar
                        .transition(.opacity)
                }
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 14) {
            iconButton("doc.on.doc", label: "Copy reply", action: onCopy)
            ShareLink(item: MarkdownParser.plainText(message.text)) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.tertiary)
            }
            .accessibilityLabel("Share reply")
            if isLatestReply {
                iconButton("arrow.clockwise", label: "Regenerate reply", action: onRegenerate)
                    .disabled(!canAct)
            }
            iconButton("checklist", label: "Turn into task", action: onTurnIntoTask)

            Spacer(minLength: 8)

            Text(metaLine)
                .font(.system(size: 10))
                .foregroundStyle(Theme.tertiary)
                .lineLimit(1)
        }
        .padding(.top, 1)
    }

    private var metaLine: String {
        var parts = [Formatters.clock(message.at)]
        if let model = message.modelShortName { parts.append(model) }
        if let tokens = message.tokenCount { parts.append("\(tokens) tok") }
        if let latency = message.latencyMs { parts.append(String(format: "%.1fs", Double(latency) / 1000)) }
        return parts.joined(separator: " · ")
    }

    private func iconButton(_ systemName: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.tertiary)
                .frame(minWidth: 18, minHeight: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private var assistantMenu: some View {
        Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
        ShareLink(item: MarkdownParser.plainText(message.text)) { Label("Share", systemImage: "square.and.arrow.up") }
        if isLatestReply {
            Button(action: onRegenerate) { Label("Regenerate", systemImage: "arrow.clockwise") }
                .disabled(!canAct)
        }
        Button(action: onTurnIntoTask) { Label("Turn into task", systemImage: "checklist") }
        Button(role: .destructive, action: onDelete) { Label("Delete", systemImage: "trash") }
    }
}

/// Reveals a fresh reply progressively (word chunks, about a second in total),
/// then shows it in full. Tapping skips ahead. Respects Reduce Motion.
struct RevealingMarkdown: View {
    let text: String
    let animate: Bool
    let onStep: () -> Void
    let onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int?

    var body: some View {
        MarkdownView(source: visibleText)
            .contentShape(Rectangle())
            .onTapGesture {
                if shown != nil { finish() }
            }
            .task(id: animate) {
                guard animate, !reduceMotion, text.count > 24 else {
                    if animate { finish() }
                    return
                }
                let total = text.count
                let steps = min(60, max(8, total / 12))
                let chunk = max(1, total / steps)
                var position = 0
                shown = 0
                while position < total {
                    position = min(total, nextBoundary(after: position + chunk))
                    shown = position
                    onStep()
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    if Task.isCancelled { break }
                }
                finish()
            }
    }

    private var visibleText: String {
        guard let shown, shown < text.count else { return text }
        return String(text.prefix(shown))
    }

    private func nextBoundary(after offset: Int) -> Int {
        guard offset < text.count else { return text.count }
        let start = text.index(text.startIndex, offsetBy: offset)
        if let space = text[start...].firstIndex(where: { $0 == " " || $0 == "\n" }) {
            return text.distance(from: text.startIndex, to: space)
        }
        return text.count
    }

    private func finish() {
        shown = nil
        onFinished()
    }
}

// MARK: - Supporting views

struct TypingIndicator: View {
    let onStop: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            OrbView(size: 24)
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        let phase = sin((time * 2 * .pi / 1.1) - Double(index) * 0.7)
                        Circle()
                            .fill(Theme.secondary)
                            .frame(width: 7, height: 7)
                            .opacity(0.35 + 0.65 * max(0, phase))
                            .offset(y: -2.5 * max(0, phase))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Theme.card, in: Capsule())
            .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))

            Text("Thinking…")
                .font(.system(size: 12))
                .foregroundStyle(Theme.tertiary)

            Spacer()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Assistant is typing")
    }
}

struct DaySeparator: View {
    let date: Date

    private var label: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    var body: some View {
        HStack(spacing: 10) {
            DividerLine()
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.8)
                .foregroundStyle(Theme.tertiary)
                .fixedSize()
            DividerLine()
        }
        .padding(.vertical, 2)
    }
}

struct ChatWelcome: View {
    let name: String
    let onPick: (String) -> Void

    private struct Suggestion: Identifiable {
        let id = UUID()
        let icon: String
        let title: String
        let prompt: String
    }

    private let suggestions: [Suggestion] = [
        Suggestion(icon: "person.2.fill", title: "Plan with teammates", prompt: "What can my teammates do on this plan, and which one should I set up first?"),
        Suggestion(icon: "chart.pie.fill", title: "Budget check", prompt: "Summarize my workspace budget and how to keep runs within the cap."),
        Suggestion(icon: "text.badge.checkmark", title: "Draft an update", prompt: "Draft a short status update for my team with three bullet points."),
        Suggestion(icon: "wand.and.stars", title: "Write a task brief", prompt: "Help me write a clear task brief for a research teammate, with goals and a definition of done.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 14) {
                OrbView(size: 52)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Hi \(name.components(separatedBy: " ").first ?? name), how can I help?")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Ask about your teammates, plan a task, or get a second opinion before a run ships. Replies support lists, tables and code.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(suggestions) { suggestion in
                    Button {
                        Haptics.tap()
                        onPick(suggestion.prompt)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Image(systemName: suggestion.icon)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accentBright)
                                .frame(width: 30, height: 30)
                                .background(Theme.accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            Text(suggestion.title)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.text)
                            Text(suggestion.prompt)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
                        .padding(12)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(suggestion.title)
                    .accessibilityHint(suggestion.prompt)
                }
            }
        }
    }
}

struct EditMessageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var text: String
    let onSave: (String) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()
                VStack(alignment: .leading, spacing: 10) {
                    Text("Editing a prompt removes the replies after it and asks again.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                    TextEditor(text: $text)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                        .scrollContentBackground(.hidden)
                        .focused($focused)
                        .padding(10)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
                }
                .padding(16)
            }
            .navigationTitle("Edit prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") {
                        onSave(text)
                        dismiss()
                    }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
