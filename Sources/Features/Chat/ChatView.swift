import SwiftUI
import UIKit
import Speech
import AVFoundation

struct ChatView: View {
    @EnvironmentObject private var state: AppState

    // MARK: - Message model

    struct Message: Identifiable, Codable, Equatable {
        enum Role: String, Codable { case user, assistant }
        let id: UUID
        let role: Role
        let text: String
        let at: Date
        var model: String?
        var failed: Bool = false
        var runId: String?
        var streaming: Bool = false

        init(role: Role, text: String, at: Date = Date(), model: String? = nil,
             failed: Bool = false, runId: String? = nil, streaming: Bool = false) {
            self.id = UUID()
            self.role = role
            self.text = text
            self.at = at
            self.model = model
            self.failed = failed
            self.runId = runId
            self.streaming = streaming
        }
    }

    // MARK: - State

    @State private var messages: [Message] = []
    @State private var draft = ""
    @State private var isSending = false
    @State private var errorMessage: String?
    @State private var isStreaming = false
    @State private var currentRunId: String?
    @State private var errorRunId: String?
    @FocusState private var composerFocused: Bool
    @State private var didLoad = false
    @State private var searchText = ""

    @State private var speechRecognizer: SpeechRecognizer?
    @State private var isDictating = false

    private var storageKey: String {
        "chat.history." + (state.actor?.workspaceId ?? "anon")
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isSending && !isStreaming
    }

    // MARK: - Body

    var body: some View {
        TabScaffold(title: "Chat") {
            VStack(spacing: 0) {
                if state.isOffline {
                    OfflineBanner()
                        .padding(.horizontal, 20)
                        .padding(.top, 4)
                }

                if !messages.isEmpty {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.tertiary)
                        TextField("Search conversation", text: $searchText)
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.text)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            if messages.isEmpty {
                                welcome
                                    .padding(.top, 26)
                            }

                            ForEach(filteredMessages) { message in
                                bubble(message)
                                    .id(message.id)
                                    .contextMenu {
                                        Button {
                                            copy(message.text)
                                        } label: {
                                            Label("Copy", systemImage: "doc.on.doc")
                                        }
                                        if message.role == .user {
                                            Button {
                                                editAndResend(message)
                                            } label: {
                                                Label("Edit & resend", systemImage: "square.and.pencil")
                                            }
                                            Button {
                                                delete(message)
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }
                                        }
                                        if message.role == .assistant {
                                            Button {
                                                retry(message)
                                            } label: {
                                                Label("Retry", systemImage: "arrow.clockwise")
                                            }
                                            Button {
                                                share(message.text)
                                            } label: {
                                                Label("Share", systemImage: "square.and.arrow.up")
                                            }
                                        }
                                    }
                            }

                            if isStreaming {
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
                    .onChange(of: isStreaming) { _ in
                        scrollToEnd(proxy)
                    }
                }

                if let errorMessage, let errorRunId = errorRunId {
                    ErrorBanner(message: errorMessage) {
                        Task { await retryRun(errorRunId) }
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

    // MARK: - Welcome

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

    private var suggestions: [String] {
        [
            "What can my teammates do on this plan?",
            "Summarize my workspace budget.",
            "Draft a short status update for my team."
        ]
    }

    // MARK: - Filtered messages

    private var filteredMessages: [Message] {
        guard !searchText.isEmpty else { return messages }
        return messages.filter { $0.text.localizedCaseInsensitiveContains(searchText) }
    }

    // MARK: - Message bubble

    @ViewBuilder
    private func bubble(_ message: Message) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if message.role == .user { Spacer(minLength: 44) }

            if message.role == .assistant {
                OrbView(size: 26)
            }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 5) {
                if message.streaming {
                    StreamingMessageView(text: message.text)
                        .font(.system(size: 15))
                        .foregroundStyle(Theme.text)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 17, style: .continuous)
                                .stroke(Theme.stroke, lineWidth: 1)
                        )
                } else {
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
                }

                HStack(spacing: 5) {
                    if message.failed {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.danger)
                    }
                    if message.streaming {
                        Image(systemName: "ellipsis.circle")
                            .font(.system(size: 9))
                            .foregroundStyle(Theme.info)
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

            if message.role == .assistant, message.runId != nil, isStreaming {
                Button {
                    cancelCurrentRun()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Theme.danger, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop response")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(message.role == .user ? "You" : "Assistant") said: \(message.text)")
    }

    // MARK: - Typing indicator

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
                            value: isStreaming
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

    // MARK: - Composer

    private var composer: some View {
        VStack(spacing: 0) {
            DividerLine()
            HStack(alignment: .bottom, spacing: 10) {
                Button {
                    toggleDictation()
                } label: {
                    Image(systemName: isDictating ? "mic.fill" : "mic")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(isDictating ? Theme.danger : Theme.text)
                        .frame(width: 36, height: 36)
                        .background(isDictating ? Theme.danger.opacity(0.15) : Theme.cardAlt, in: Circle())
                }
                .disabled(isSending || isStreaming)
                .accessibilityLabel(isDictating ? "Stop dictation" : "Start dictation")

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
                    pickAttachment()
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.accentBright)
                }
                .disabled(isSending || isStreaming)
                .accessibilityLabel("Attach file")

                Button {
                    send()
                } label: {
                    ZStack {
                        Circle()
                            .fill(canSend ? Theme.accent : Theme.cardAlt)
                            .frame(width: 42, height: 42)
                        if isSending || isStreaming {
                            ProgressView().tint(.white)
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

    // MARK: - Actions

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            if isStreaming {
                proxy.scrollTo("typing", anchor: .bottom)
            } else if let last = messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending, !isStreaming else { return }
        draft = ""
        errorMessage = nil
        errorRunId = nil

        messages.append(Message(role: .user, text: text))
        persist()
        Haptics.send()

        Task { await requestReply(message: text) }
    }

    @MainActor
    private func requestReply(message: String) async {
        guard !isStreaming else { return }
        isStreaming = true
        defer { isStreaming = false }

        guard let agentId = await resolveChatAgent() else {
            errorMessage = "No teammate available to run this chat. Create a teammate first, then try again."
            let failed = Message(role: .assistant, text: errorMessage ?? "Send failed", failed: true)
            messages.append(failed)
            persist()
            Haptics.error()
            return
        }

        let taskReq = APIClient.TaskRequest(
            agentId: agentId,
            title: String(message.prefix(80)),
            instructions: message,
            bulkContext: "",
            requireApproval: false,
            templateId: nil,
            model: nil
        )

        do {
            let response: APIClient.TaskResponse = try await state.api.createTask(taskReq)
            let runId = response.run.id
            currentRunId = runId

            let streamingMsg = Message(role: .assistant, text: "", runId: runId, streaming: true)
            messages.append(streamingMsg)
            persist()

            var accumulated = ""
            var cursor = 0
            var terminal = false

            while !terminal {
                // Poll for new events
                do {
                    let url = URL(string: state.api.baseURL.absoluteString + "/api/runs/\(runId)/events?after=\(cursor)")!
                    var req = URLRequest(url: url)
                    req.httpMethod = "GET"
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (data, resp) = try await state.api.streamingSession.data(for: req)
                    guard let http = resp as? HTTPURLResponse else { break }
                    if http.statusCode == 401 {
                        await state.bootstrap()
                        errorMessage = "Your session expired. Sign in again, then resend."
                        errorRunId = runId
                        markStreamingFailed(runId: runId, text: accumulated)
                        Haptics.error()
                        return
                    }
                    if !(200..<300).contains(http.statusCode) { break }
                    guard let textStr = String(data: data, encoding: .utf8) else { break }
                    let frames = textStr.components(separatedBy: "\n\n")
                    for frame in frames {
                        if frame.hasPrefix("data: ") {
                            let json = String(frame.dropFirst(6))
                            if let jsonData = json.data(using: .utf8),
                               let evt = try? JSONDecoder().decode(RunEvent.self, from: jsonData) {
                                cursor = evt.seq
                                if !evt.detail.isEmpty {
                                    accumulated += evt.detail + "\n"
                                    updateStreamingMessage(runId: runId, text: accumulated.trimmingCharacters(in: .whitespacesAndNewlines))
                                }
                            }
                        }
                    }
                } catch {
                    if let apiError = error as? APIError, apiError == .unauthorized {
                        await state.bootstrap()
                        errorMessage = "Your session expired. Sign in again, then resend."
                        errorRunId = runId
                    } else {
                        errorMessage = APIError.describe(error)
                        errorRunId = runId
                    }
                    markStreamingFailed(runId: runId, text: accumulated)
                    Haptics.error()
                    return
                }

                // Check terminal state
                do {
                    let run: Run = try await state.api.get("/api/runs/\(runId)")
                    if ["COMPLETED", "FAILED", "CANCELED"].contains(run.state) {
                        terminal = true
                        if let model = run.model, !model.isEmpty {
                            updateStreamingModel(runId: runId, model: model)
                        }
                    }
                } catch {
                    break
                }

                if !terminal {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }

            finalizeStreamingMessage(runId: runId, accumulated: accumulated)
            Haptics.complete()
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
                errorMessage = "Your session expired. Sign in again, then resend."
                errorRunId = nil
            } else {
                errorMessage = APIError.describe(error)
                errorRunId = nil
            }
            let failed = Message(role: .assistant, text: "That message didn't go through. Your text is saved — tap resend.", failed: true)
            messages.append(failed)
            persist()
            Haptics.error()
        }
    }

    private func resolveChatAgent() async -> String? {
        do {
            let mates: TeammatesEnvelope = try await state.api.get("/api/teammates")
            return mates.teammates.first?.id
        } catch {
            return nil
        }
    }

    private func cancelCurrentRun() {
        guard let runId = currentRunId else { return }
        Task {
            do {
                _ = try await state.api.cancelRun(runId)
                for idx in messages.indices where messages[idx].runId == runId && messages[idx].streaming {
                    messages[idx].streaming = false
                    messages[idx].text += "\n\n[Stopped]"
                }
                persist()
                Haptics.send()
            } catch {
                errorMessage = APIError.describe(error)
            }
        }
    }

    private func retryRun(_ runId: String) {
        errorMessage = nil
        errorRunId = nil
        guard let userMsg = messages.reversed().first(where: { $0.role == .user }) else { return }
        draft = userMsg.text
        send()
    }

    private func retry(_ message: Message) {
        guard let runId = message.runId else { return }
        retryRun(runId)
    }

    private func editAndResend(_ message: Message) {
        draft = message.text
        delete(message)
        composerFocused = true
    }

    private func delete(_ message: Message) {
        messages.removeAll { $0.id == message.id }
        persist()
    }

    private func copy(_ text: String) {
        UIPasteboard.general.string = text
        Haptics.send()
    }

    private func share(_ text: String) {
        let controller = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.windows.first?.rootViewController {
            root.present(controller, animated: true)
        }
        Haptics.send()
    }

    // MARK: - Helpers

    private func updateStreamingMessage(runId: String, text: String) {
        if let idx = messages.firstIndex(where: { $0.runId == runId && $0.streaming }) {
            messages[idx].text = text
            persist()
        }
    }

    private func updateStreamingModel(runId: String, model: String) {
        if let idx = messages.firstIndex(where: { $0.runId == runId && $0.streaming }) {
            messages[idx].model = model
            persist()
        }
    }

    private func markStreamingFailed(runId: String, text: String) {
        if let idx = messages.firstIndex(where: { $0.runId == runId && $0.streaming }) {
            messages[idx].streaming = false
            messages[idx].failed = true
            messages[idx].text = text.isEmpty ? "That message didn't go through. Tap resend." : text
            persist()
        }
    }

    private func finalizeStreamingMessage(runId: String, accumulated: String) {
        if let idx = messages.firstIndex(where: { $0.runId == runId && $0.streaming }) {
            messages[idx].streaming = false
            messages[idx].text = accumulated.isEmpty ? "I couldn't put an answer together. Try rephrasing that." : accumulated
            persist()
        }
    }

    // MARK: - Persistence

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

    // MARK: - Voice input

    private func toggleDictation() {
        if isDictating {
            isDictating = false
            speechRecognizer?.stopTranscribing()
        } else {
            startDictation()
        }
    }

    private func startDictation() {
        speechRecognizer = SpeechRecognizer()
        speechRecognizer?.onResult = { [weak self] text in
            Task { @MainActor in
                self?.draft = text
            }
        }
        speechRecognizer?.startTranscribing()
        isDictating = true
        Haptics.send()
    }

    // MARK: - Attachments

    private func pickAttachment() {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.item])
        let delegate = AttachmentPickerDelegate { [weak self] url in
            self?.handleAttachment(url)
        }
        controller.delegate = delegate
        // Keep delegate alive
        objc_setAssociatedObject(controller, &AttachmentPickerDelegate.assocKey, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        if let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let root = scene.windows.first?.rootViewController {
            root.present(controller, animated: true)
        }
    }

    private func handleAttachment(_ url: URL) {
        Task {
            do {
                let file = try await state.api.uploadFile(
                    url: url,
                    fieldName: "file",
                    fileName: url.lastPathComponent,
                    mimeType: mimeType(for: url)
                )
                draft = (draft.isEmpty ? "" : draft + "\n") + "[Attachment] \(file.name) (\(file.url))"
            } catch {
                errorMessage = APIError.describe(error)
            }
        }
    }

    private func mimeType(for url: URL) -> String {
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "pdf": return "application/pdf"
        case "doc": return "application/msword"
        case "docx": return "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - Streaming message view

struct StreamingMessageView: View {
    let text: String
    var body: some View {
        Text(text + "▋")
            .font(.system(size: 15))
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Haptics

enum Haptics {
    static let light = UIImpactFeedbackGenerator(style: .light)
    static let medium = UIImpactFeedbackGenerator(style: .medium)
    static let heavy = UIImpactFeedbackGenerator(style: .heavy)

    static func send() { light.impactOccurred() }
    static func start() { medium.impactOccurred() }
    static func complete() { light.impactOccurred() }
    static func error() { heavy.impactOccurred() }
}

// MARK: - Speech recognition

final class SpeechRecognizer: NSObject {
    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let speechRecognizer = SFSpeechRecognizer()

    var onResult: ((String) -> Void)?

    func startTranscribing() {
        #if targetEnvironment(simulator)
        return
        #endif
        SFSpeechRecognizer.requestAuthorization { status in
            guard status == .authorized else { return }
            let request = SFSpeechAudioBufferRecognitionRequest()
            self.recognitionRequest = request
            let engine = AVAudioEngine()
            self.audioEngine = engine
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            engine.prepare()
            try? engine.start()
            self.recognitionTask = self.speechRecognizer?.recognitionTask(with: request) { result, error in
                if let result {
                    self.onResult?(result.bestTranscription.formattedString)
                }
                if error != nil || result?.isFinal == true {
                    self.stopTranscribing()
                }
            }
        }
    }

    func stopTranscribing() {
        audioEngine?.stop()
        audioEngine?.inputNode.removeTap(onBus: 0)
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        audioEngine = nil
    }
}

// MARK: - Attachment picker delegate

private var AttachmentPickerDelegateAssocKey: UInt8 = 0

final class AttachmentPickerDelegate: NSObject, UIDocumentPickerDelegate {
    static var assocKey: UInt8 { AttachmentPickerDelegateAssocKey }
    let onPick: (URL) -> Void
    init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { onPick(url) }
    }
}
