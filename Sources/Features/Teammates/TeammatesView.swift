import SwiftUI

struct TeammatesView: View {
    @EnvironmentObject private var state: AppState

    @State private var teammates: [Teammate] = []
    @State private var runs: [Run] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showCreate = false
    @State private var filter: String = "ALL"
    @State private var selected: Teammate?

    private let categories = ["ALL", "RESEARCH", "INBOX", "CODE", "OPS", "CONTENT", "FINANCE"]

    private var filtered: [Teammate] {
        guard filter != "ALL" else { return teammates }
        return teammates.filter { $0.category == filter }
    }

    var body: some View {
        TabScaffold(title: "Teammates") {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    if isLoading && teammates.isEmpty {
                        LoadingList(rows: 3)
                            .padding(.top, 8)
                    } else if let errorMessage, teammates.isEmpty {
                        EmptyStateView(
                            icon: "person.2.slash",
                            title: "Teammates couldn't load",
                            message: errorMessage,
                            actionTitle: "Try again"
                        ) {
                            Task { await load() }
                        }
                        .padding(.top, 8)
                    } else {
                        if let errorMessage {
                            ErrorBanner(message: errorMessage) {
                                Task { await load() }
                            }
                        }

                        if teammates.isEmpty {
                            EmptyStateView(
                                icon: "person.2.badge.plus",
                                title: "Build your first teammate",
                                message: "A teammate is a scoped worker with its own budget, permissions and tools. Give it a job and it runs tasks for you.",
                                actionTitle: "Create teammate"
                            ) {
                                showCreate = true
                            }
                            .padding(.top, 8)
                            .accessibilityIdentifier("createTeammateEmpty")
                        } else {
                            summary
                            categoryFilter

                            VStack(spacing: 11) {
                                ForEach(filtered) { mate in
                                    Button {
                                        selected = mate
                                    } label: {
                                        TeammateCard(teammate: mate, lastRun: runs.first { $0.agent?.id == mate.id })
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(mate.name), \(mate.category.lowercased()) teammate, \(mate.runs) runs")
                                }
                            }

                            if filtered.isEmpty {
                                EmptyStateView(
                                    icon: "line.3.horizontal.decrease.circle",
                                    title: "No \(filter.lowercased()) teammates",
                                    message: "Try another category or create a teammate for this kind of work."
                                )
                            }
                        }
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
            .safeAreaInset(edge: .bottom) {
                if !teammates.isEmpty {
                    Button {
                        showCreate = true
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                            Text("New teammate")
                        }
                    }
                    .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                    .padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(Theme.bg.opacity(0.92))
                }
            }
        }
        .task { if teammates.isEmpty { await load() } }
        .sheet(isPresented: $showCreate) {
            CreateTeammateView { _ in
                Task { await load() }
            }
            .environmentObject(state)
        }
        .sheet(item: $selected) { mate in
            TeammateDetailView(teammate: mate, runs: runs.filter { $0.agent?.id == mate.id }) {
                Task { await load() }
            }
            .environmentObject(state)
        }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            StatTile(label: "Teammates", value: "\(teammates.count)", caption: "active")
            StatTile(
                label: "Runs",
                value: "\(teammates.reduce(0) { $0 + $1.runs })",
                caption: "all time"
            )
            StatTile(
                label: "Budget",
                value: "$" + String(format: "%.0f", teammates.reduce(0) { $0 + Double($1.monthlyCapMicro) / 1_000_000 }),
                caption: "monthly caps"
            )
        }
    }

    private var categoryFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories, id: \.self) { category in
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { filter = category }
                    } label: {
                        Text(category == "ALL" ? "All" : category.capitalized)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(filter == category ? .white : Theme.secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                filter == category ? Theme.accent : Theme.card,
                                in: Capsule()
                            )
                            .overlay(
                                Capsule().stroke(Theme.stroke, lineWidth: filter == category ? 0 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 1)
        }
        .scrollClipDisabled()
    }

    @MainActor
    private func load() async {
        if teammates.isEmpty { isLoading = true }
        errorMessage = nil
        do {
            async let mates: TeammatesEnvelope = state.api.get("/api/teammates")
            async let recent: RunsEnvelope = state.api.get("/api/runs?limit=40")
            let (matesValue, runsValue) = try await (mates, recent)
            teammates = matesValue.teammates
            runs = runsValue.runs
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

struct TeammateCard: View {
    let teammate: Teammate
    let lastRun: Run?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AvatarView(name: teammate.name, hue: teammate.avatarHue, size: 46)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(teammate.name)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    CategoryChip(category: teammate.category)
                }

                Text(teammate.instructions.isEmpty ? "No standing instructions yet." : teammate.instructions)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 9) {
                    miniLabel("shield.lefthalf.filled", teammate.permission.capitalized)
                    miniLabel("creditcard", teammate.capLabel)
                    miniLabel("bolt", "\(teammate.runs) runs")
                    if teammate.browserTool {
                        miniLabel("safari", "Browser")
                    }
                    if teammate.sshTool {
                        miniLabel("terminal", "SSH")
                    }
                }

                if let lastRun {
                    Text("Last: \(lastRun.title) · \(lastRun.state.capitalized.lowercased())")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.tertiary)
                .padding(.top, 4)
        }
        .cardStyle(padding: 14)
        .contentShape(Rectangle())
    }

    private func miniLabel(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 8, weight: .semibold))
            Text(text)
                .font(.system(size: 9, weight: .medium))
        }
        .foregroundStyle(Theme.tertiary)
    }
}
