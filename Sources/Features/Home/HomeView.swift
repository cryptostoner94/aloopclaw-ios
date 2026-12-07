import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var state: AppState

    @State private var profile: ProfileEnvelope?
    @State private var templates: [Template] = []
    @State private var runs: [Run] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var showNewTask = false
    @State private var selectedTemplate: Template?
    @State private var runRef: RunRef?

    private struct RunRef: Identifiable { let id: String }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 0..<12: return "Good morning"
        case 12..<18: return "Good afternoon"
        default: return "Good evening"
        }
    }

    var body: some View {
        TabScaffold(title: "Home") {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    header

                    if isLoading && profile == nil {
                        LoadingList(rows: 3)
                            .padding(.top, 4)
                    } else if let errorMessage, profile == nil {
                        EmptyStateView(
                            icon: "arrow.clockwise.circle",
                            title: "Home couldn't load",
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

                        if let profile {
                            stats(profile)
                        }

                        templatesSection

                        runsSection
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
        }
        .task {
            if profile == nil { await load() }
        }
        .sheet(isPresented: $showNewTask) {
            NewTaskView(template: selectedTemplate, teammate: nil) { run in
                Task { await load() }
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
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                Text(profile?.profile.name.components(separatedBy: " ").first ?? state.actor?.name ?? "there")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                if let workspace = profile?.workspace {
                    HStack(spacing: 7) {
                        Text(workspace.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                        Text(workspace.plan.capitalized)
                            .font(.system(size: 9, weight: .bold))
                            .tracking(0.4)
                            .foregroundStyle(Theme.accentBright)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Theme.accent.opacity(0.16), in: Capsule())
                    }
                    .padding(.top, 2)
                }
            }
            Spacer(minLength: 10)
            Button {
                selectedTemplate = nil
                showNewTask = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .bold))
                    Text("New task")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(colors: [Theme.accent, Theme.accent.opacity(0.85)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: Capsule()
                )
            }
            .accessibilityLabel("Start a new task")
        }
    }

    private func stats(_ envelope: ProfileEnvelope) -> some View {
        HStack(spacing: 10) {
            StatTile(label: "Teammates", value: "\(envelope.counts.teammates)", caption: "in this workspace")
            StatTile(label: "Pending", value: "\(envelope.counts.pendingApprovals)", caption: "need a decision",
                     tint: envelope.counts.pendingApprovals > 0 ? Theme.warning : Theme.text)
            StatTile(label: "Spent", value: envelope.workspace.spent, caption: "of \(envelope.workspace.cap)")
        }
    }

    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Quick-start templates", subtitle: "A good task, already scoped")

            if templates.isEmpty {
                EmptyStateView(
                    icon: "square.grid.2x2",
                    title: "No templates yet",
                    message: "Templates appear here as soon as your workspace has them."
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(templates.prefix(8)) { template in
                            TemplateCard(template: template) {
                                selectedTemplate = template
                                showNewTask = true
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollClipDisabled()
            }
        }
    }

    private var runsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Recent runs",
                trailing: AnyView(
                    Text("\(runs.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.tertiary)
                )
            )

            if runs.isEmpty {
                EmptyStateView(
                    icon: "bolt.badge.clock",
                    title: "No runs yet",
                    message: "Pick a template above and your first teammate run lands here.",
                    actionTitle: "Start a task"
                ) {
                    selectedTemplate = nil
                    showNewTask = true
                }
            } else {
                VStack(spacing: 10) {
                    ForEach(runs.prefix(8)) { run in
                        RunListCard(run: run) {
                            runRef = RunRef(id: run.id)
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        if profile == nil { isLoading = true }
        errorMessage = nil
        do {
            async let profileTask: ProfileEnvelope = state.api.get("/api/profile")
            async let templatesTask: TemplatesEnvelope = state.api.get("/api/templates")
            async let runsTask: RunsEnvelope = state.api.get("/api/runs?limit=20")
            let (profileValue, templatesValue, runsValue) = try await (profileTask, templatesTask, runsTask)
            profile = profileValue
            templates = templatesValue.templates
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

struct TemplateCard: View {
    let template: Template
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 11) {
                ZStack {
                    Circle()
                        .fill(Theme.categoryColor(template.category).opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: Theme.icon(for: template.icon))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.categoryColor(template.category))
                }

                Text(template.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 36, alignment: .topLeading)

                Text(template.blurb ?? template.instructions ?? "")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 28, alignment: .topLeading)

                HStack(spacing: 6) {
                    CategoryChip(category: template.category)
                    Text(template.permission.capitalized)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Theme.tertiary)
                }
            }
            .frame(width: 158, alignment: .leading)
            .cardStyle(padding: 14)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(template.name), \(template.category.lowercased()) template")
    }
}
