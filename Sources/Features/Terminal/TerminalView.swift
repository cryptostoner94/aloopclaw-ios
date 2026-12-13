import SwiftUI

struct TerminalView: View {
    @EnvironmentObject private var state: AppState

    @State private var command = ""
    @State private var result: TerminalResult? = nil
    @State private var history: [TerminalResult] = []
    @State private var isLoading = false
    @State private var errorMessage: String? = nil

    var body: some View {
        TabScaffold(title: "Terminal") {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    // Command input
                    Group {
                        fieldLabel("Run a command")
                        HStack(spacing: 8) {
                            TextField("ls, pwd, whoami...", text: $command)
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(Theme.text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.done)
                                .onSubmit {
                                    Task { await runCommand() }
                                }

                            Button {
                                Task { await runCommand() }
                            } label: {
                                if isLoading {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 13, weight: .bold))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                            .disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isLoading)
                        }

                        if let errorMessage {
                            ErrorBanner(message: errorMessage)
                        }
                    }

                    // Result
                    if let result {
                        TerminalResultCard(result: result)
                    }

                    // History
                    if !history.isEmpty {
                        SectionHeader(title: "History", subtitle: "\(history.count) command\(history.count == 1 ? "" : "s")")
                            .padding(.top, 8)

                        ForEach(history) { item in
                            TerminalResultCard(result: item, compact: true)
                        }
                    }

                    if result == nil && history.isEmpty {
                        EmptyStateView(
                            icon: "terminal",
                            title: "Run shell commands",
                            message: "Type a command above to run it on your connected environment. Output appears below."
                        )
                        .padding(.top, 10)
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { }
            .task { }
        }
    }

    private func fieldLabel(_ value: String) -> some View {
        Text(value.uppercased())
            .font(.system(size: 10, weight: .bold))
            .tracking(0.7)
            .foregroundStyle(Theme.tertiary)
            .padding(.bottom, -8)
    }

    @MainActor
    private func runCommand() async {
        guard !command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        isLoading = true
        errorMessage = nil
        let cmd = command.trimmingCharacters(in: .whitespacesAndNewlines)
        command = ""

        do {
            let result = try await state.api.postTerminal(command: cmd)
            history.insert(result, at: 0)
            self.result = result
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
        isLoading = false
    }
}

struct TerminalResultCard: View {
    let result: TerminalResult
    var compact: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            if !compact {
                HStack(spacing: 8) {
                    Image(systemName: "terminal")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.accentBright)
                    Text("> \(result.command)")
                        .font(.system(size: 13, weight: .medium, design: .monospaced))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(result.exitCode == 0 ? "✓" : "✗") \(result.exitCode)")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(result.exitCode == 0 ? Theme.success : Theme.danger)
                }
            }

            if !result.stdout.isEmpty {
                Text(result.stdout)
                    .font(.system(size: compact ? 11 : 13, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !result.stderr.isEmpty {
                Text(result.stderr)
                    .font(.system(size: compact ? 11 : 13, design: .monospaced))
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !compact {
                HStack {
                    Text(result.cwd)
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                    Text("·")
                        .foregroundStyle(Theme.tertiary)
                    Text("\(result.durationMs)ms")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .padding(compact ? 10 : 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }
}
