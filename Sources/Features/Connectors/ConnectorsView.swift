import SwiftUI

struct ConnectorsView: View {
    @EnvironmentObject private var state: AppState

    @State private var connectors: [Connector] = []
    @State private var isLoading = true
    @State private var errorMessage: String? = nil
    @State private var showConnect = false
    @State private var connectProvider = ""
    @State private var connectSecret = ""
    @State private var isConnecting = false

    var body: some View {
        TabScaffold(title: "Connectors") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    // Connect new
                    Group {
                        fieldLabel("Connect a service")
                        HStack(spacing: 8) {
                            TextField("Provider (e.g. github, slack, linear)", text: $connectProvider)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                            TextField("Secret / API key", text: $connectSecret)
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.text)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()

                            Button {
                                connect()
                            } label: {
                                if isConnecting {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "plus")
                                        .font(.system(size: 13, weight: .bold))
                                }
                            }
                            .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                            .disabled(connectProvider.isEmpty || connectSecret.isEmpty || isConnecting)
                        }

                        if let errorMessage {
                            ErrorBanner(message: errorMessage)
                        }
                    }

                    // Connector list
                    if isLoading && connectors.isEmpty {
                        LoadingList(rows: 3)
                            .padding(.top, 6)
                    } else if let errorMessage, connectors.isEmpty {
                        EmptyStateView(
                            icon: "link",
                            title: "Connectors couldn't load",
                            message: errorMessage,
                            actionTitle: "Try again"
                        ) {
                            Task { await load() }
                        }
                    } else {
                        if let errorMessage {
                            ErrorBanner(message: errorMessage) {
                                Task { await load() }
                            }
                        }

                        if connectors.isEmpty {
                            EmptyStateView(
                                icon: "plus.circle",
                                title: "No connectors yet",
                                message: "Connect services like GitHub, Slack, or Linear so teammates can act on your behalf."
                            )
                            .padding(.top, 6)
                        } else {
                            SectionHeader(title: "Connected services", subtitle: "\(connectors.count) connector\(connectors.count == 1 ? "" : "s")")
                                .padding(.top, 4)

                            ForEach(connectors) { connector in
                                ConnectorRow(connector: connector)
                            }
                        }
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
            .task {
                if connectors.isEmpty { await load() }
            }
            .sheet(isPresented: $showConnect) {
                // inline connect form already shown above; sheet kept for future provider picker
                EmptyView()
            }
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
    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            connectors = try await state.api.getConnectors()
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
        isLoading = false
    }

    @MainActor
    private func connect() async {
        guard !connectProvider.isEmpty, !connectSecret.isEmpty else { return }
        isConnecting = true
        errorMessage = nil
        defer { isConnecting = false }

        do {
            let (provider, connected) = try await state.api.postConnectors(
                provider: connectProvider.trimmingCharacters(in: .whitespacesAndNewlines),
                secret: connectSecret.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            _ = provider
            if connected {
                connectProvider = ""
                connectSecret = ""
                await load()
            } else {
                errorMessage = "\(connectProvider) could not be connected. Check your credentials."
            }
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            } else {
                errorMessage = APIError.describe(error)
            }
        }
    }
}

struct ConnectorRow: View {
    let connector: Connector

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(connector.isConnected ? Theme.success.opacity(0.15) : Theme.cardAlt.opacity(0.5))
                    .frame(width: 36, height: 36)
                Image(systemName: connectorIcon(connector.provider))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(connector.isConnected ? Theme.success : Theme.secondary)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(connector.provider.capitalized)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                HStack(spacing: 6) {
                    Circle()
                        .fill(connector.isConnected ? Theme.success : Theme.tertiary)
                        .frame(width: 6, height: 6)
                    Text(connector.isConnected ? "Connected" : "Not connected")
                        .font(.system(size: 11))
                        .foregroundStyle(connector.isConnected ? Theme.success : Theme.secondary)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                if let label = connector.label, !label.isEmpty {
                    Text(label)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                if let lastSync = connector.lastSync {
                    Text("Synced \(Formatters.ago(lastSync))")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                }
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(connector.provider.capitalized), \(connector.isConnected ? "connected" : "not connected")")
    }

    private func connectorIcon(_ provider: String) -> String {
        switch provider.lowercased() {
        case "github": return "at"
        case "slack": return "message.fill"
        case "linear": return "arrow.triangle.branch"
        case "notion": return "doc.fill"
        case "jira": return "briefcase.fill"
        case "gmail", "google": return "envelope.fill"
        case "vercel": return "square.fill"
        case "aws": return "cloud.fill"
        default: return "link.circle"
        }
    }
}
