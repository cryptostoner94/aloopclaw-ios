import SwiftUI

struct RunDetailView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let runID: String

    @State private var run: Run?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var actionMessage: String?
    @State private var isActing = false
    @State private var confirmCancel = false

    private struct ApprovalResult: Codable {
        let ok: Bool
        let run: Run
    }

    var body: some View {
        NavigationStack {
            ZStack {
                ScreenBackground()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if isLoading && run == nil {
                            LoadingList(rows: 3)
                        } else if let run {
                            if let errorMessage {
                                ErrorBanner(message: errorMessage) {
                                    Task { await load() }
                                }
                            }
                            if let actionMessage {
                                ErrorBanner(message: actionMessage)
                            }

                            header(run)
                            if let error = run.error, !error.isEmpty {
                                ErrorBanner(message: error)
                            }
                            approvalCard(run)
                            timeline(run)
                            tools(run)
                            artifacts(run)
                        } else if let errorMessage {
                            EmptyStateView(
                                icon: "exclamationmark.circle",
                                title: "Run unavailable",
                                message: errorMessage,
                                actionTitle: "Try again"
                            ) {
                                Task { await load() }
                            }
                        }
                    }
                    .screenPadding()
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
                .refreshable { await load() }
            }
            .navigationTitle("Run")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.bg, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .foregroundStyle(Theme.secondary)
                }
                if let run {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        if run.isActive {
                            Button("Cancel") { confirmCancel = true }
                                .foregroundStyle(Theme.danger)
                                .disabled(isActing)
                        } else if ["FAILED", "CANCELED"].contains(run.state) {
                            Button("Retry") { Task { await retry() } }
                                .foregroundStyle(Theme.accentBright)
                                .disabled(isActing)
                        }
                    }
                }
            }
            .confirmationDialog("Cancel this run?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Cancel run", role: .destructive) { Task { await cancel() } }
                Button("Keep running", role: .cancel) {}
            } message: {
                Text("No further side effects will be applied.")
            }
        }
        .task { await start() }
    }

    private func header(_ run: Run) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 11) {
                AvatarView(name: run.agent?.name ?? "AloopClaw", hue: run.agent?.avatarHue ?? 258, size: 42)
                VStack(alignment: .leading, spacing: 4) {
                    Text(run.title)
                        .font(.headline)
                        .foregroundStyle(Theme.text)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 7) {
                        StatePill(state: run.state)
                        Text(run.agent?.name ?? "Unassigned")
                            .font(.caption)
                            .foregroundStyle(Theme.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                miniStat("Actual", run.actual)
                miniStat("Estimated", run.estimated)
                miniStat("Created", Formatters.ago(run.createdAt))
            }

            if let model = run.model, !model.isEmpty {
                Text(model)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .cardStyle()
    }

    private func miniStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Theme.tertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func approvalCard(_ run: Run) -> some View {
        if let approval = run.approval {
            let expired = (approval.expiresAt ?? Date()) <= Date()
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Approval", subtitle: approval.type.capitalized)

                if let explanation = approval.policyExplanation, !explanation.isEmpty {
                    Text(explanation)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let diff = approval.diffPreview, !diff.isEmpty {
                    Text(diff)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.text.opacity(0.85))
                        .lineLimit(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: 10))
                }

                HStack(spacing: 8) {
                    Text("Target: \(approval.target)")
                        .font(.caption2)
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    Spacer()
                    Text(approval.estimated)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.text)
                }

                if expired || approval.status != "PENDING" {
                    Text(expired ? "The approval window expired. Cancel the run, then start a fresh task." : "Approval \(approval.status.lowercased()).")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                } else {
                    Text(Formatters.countdown(max(0, Int((approval.expiresAt ?? Date()).timeIntervalSinceNow))))
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                    HStack(spacing: 10) {
                        Button("Reject") { Task { await reject(approval.id) } }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(isActing)
                        Button("Approve") { Task { await approve(approval.id) } }
                            .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                            .disabled(isActing)
                    }
                }
            }
            .cardStyle()
        }
    }

    @ViewBuilder
    private func timeline(_ run: Run) -> some View {
        if !run.timeline.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Timeline")
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(run.timeline.enumerated()), id: \.element.id) { index, event in
                        HStack(alignment: .top, spacing: 11) {
                            VStack(spacing: 0) {
                                Circle()
                                    .fill(Theme.accent)
                                    .frame(width: 7, height: 7)
                                    .padding(.top, 5)
                                if index < run.timeline.count - 1 {
                                    Rectangle()
                                        .fill(Theme.stroke)
                                        .frame(width: 1)
                                        .frame(maxHeight: .infinity)
                                }
                            }
                            .frame(width: 7)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(event.label)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(Theme.text)
                                    Spacer()
                                    Text(Formatters.clock(event.at))
                                        .font(.system(size: 10))
                                        .foregroundStyle(Theme.tertiary)
                                }
                                if !event.detail.isEmpty {
                                    Text(event.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Theme.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.bottom, 12)
                        }
                    }
                }
            }
            .cardStyle()
        }
    }

    @ViewBuilder
    private func tools(_ run: Run) -> some View {
        if !run.tools.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Tool calls")
                ForEach(run.tools) { call in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accentBright)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(call.tool)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.text)
                            Text(call.target)
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(2)
                            if !call.resultSummary.isEmpty {
                                Text(call.resultSummary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.tertiary)
                                    .lineLimit(3)
                            }
                        }
                        Spacer(minLength: 6)
                        Text(call.cost)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.tertiary)
                    }
                    DividerLine()
                }
            }
            .cardStyle()
        }
    }

    @ViewBuilder
    private func artifacts(_ run: Run) -> some View {
        if !run.outputs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Output")
                ForEach(run.outputs) { artifact in
                    DisclosureGroup {
                        if let body = artifact.body, !body.isEmpty {
                            Text(body)
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.text.opacity(0.88))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 6)
                        } else {
                            Text("No preview for this artifact.")
                                .font(.caption)
                                .foregroundStyle(Theme.secondary)
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "doc.text.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.success)
                            Text(artifact.name)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer()
                            Text("\(artifact.bytes) B")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.tertiary)
                        }
                    }
                    .tint(Theme.secondary)
                }
            }
            .cardStyle()
        }
    }

    private func start() async {
        await load()
        var attempts = 0
        while !Task.isCancelled, let current = run, current.isActive, attempts < 90 {
            attempts += 1
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if Task.isCancelled { break }
            await load(silent: true)
        }
    }

    @MainActor
    private func load(silent: Bool = false) async {
        if !silent { isLoading = isLoading && run == nil }
        do {
            let envelope: RunEnvelope = try await state.api.get("/api/runs/\(runID)")
            run = envelope.run
            errorMessage = nil
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
                return
            }
            if !silent { errorMessage = APIError.describe(error) }
        }
        isLoading = false
    }

    private func cancel() async {
        isActing = true
        actionMessage = nil
        do {
            let envelope: RunEnvelope = try await state.api.post("/api/runs/\(runID)/cancel")
            run = envelope.run
        } catch {
            actionMessage = APIError.describe(error)
        }
        isActing = false
    }

    private func retry() async {
        isActing = true
        actionMessage = nil
        do {
            let envelope: RunEnvelope = try await state.api.post("/api/runs/\(runID)/retry")
            run = envelope.run
            await start()
        } catch {
            actionMessage = APIError.describe(error)
        }
        isActing = false
    }

    private func approve(_ id: String) async {
        isActing = true
        actionMessage = nil
        do {
            let result: ApprovalResult = try await state.api.post("/api/approvals/\(id)/approve")
            run = result.run
        } catch {
            actionMessage = APIError.describe(error)
        }
        isActing = false
    }

    private func reject(_ id: String) async {
        isActing = true
        actionMessage = nil
        do {
            let result: ApprovalResult = try await state.api.post("/api/approvals/\(id)/reject")
            run = result.run
        } catch {
            actionMessage = APIError.describe(error)
        }
        isActing = false
    }
}
