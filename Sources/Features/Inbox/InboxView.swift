import SwiftUI

struct InboxView: View {
    @EnvironmentObject private var state: AppState

    @State private var approvals: [Approval] = []
    @State private var runs: [Run] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var actionError: String?
    @State private var actingID: String?
    @State private var runRef: RunRef?
    @State private var segment: Segment = .decisions

    private struct RunRef: Identifiable { let id: String }

    private enum Segment: String, CaseIterable {
        case decisions = "Decisions"
        case activity = "Activity"
    }

    // Expired approvals are filtered server-side, but never show one as
    // actionable even if a stale response slips through (the old QA.tech
    // "409 expired approval window" failure).
    private var liveApprovals: [Approval] {
        approvals.filter { $0.expiresAt > Date() && $0.expiresInSeconds > 0 }
    }

    private var attentionRuns: [Run] {
        runs.filter { $0.state == "WAITING_APPROVAL" || $0.state == "FAILED" }
    }

    private var activityRuns: [Run] {
        runs.filter { $0.state != "WAITING_APPROVAL" }
    }

    var body: some View {
        TabScaffold(title: "Inbox") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    segmentedControl

                    if isLoading && approvals.isEmpty && runs.isEmpty {
                        LoadingList(rows: 3)
                            .padding(.top, 6)
                    } else if let errorMessage, approvals.isEmpty && runs.isEmpty {
                        EmptyStateView(
                            icon: "tray",
                            title: "Inbox couldn't load",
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
                        if let actionError {
                            ErrorBanner(message: actionError)
                        }

                        if segment == .decisions {
                            decisions
                        } else {
                            activity
                        }
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
        }
        .task {
            if approvals.isEmpty && runs.isEmpty { await load() }
        }
        .sheet(item: $runRef) { ref in
            RunDetailView(runID: ref.id)
                .environmentObject(state)
        }
    }

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            ForEach(Segment.allCases, id: \.self) { value in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { segment = value }
                } label: {
                    HStack(spacing: 6) {
                        Text(value.rawValue)
                        if value == .decisions && !liveApprovals.isEmpty {
                            Text("\(liveApprovals.count)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Theme.warning, in: Capsule())
                        }
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(segment == value ? Theme.text : Theme.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        segment == value ? Theme.cardAlt : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Theme.stroke, lineWidth: 1)
        )
    }

    @ViewBuilder
    private var decisions: some View {
        if liveApprovals.isEmpty && attentionRuns.isEmpty {
            EmptyStateView(
                icon: "checkmark.circle",
                title: "Nothing needs you",
                message: "Approvals and failed runs land here. Everything else keeps running."
            )
            .padding(.top, 6)
        } else {
            if !liveApprovals.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    SectionHeader(title: "Waiting on you", subtitle: "The run is paused until you decide.")
                    ForEach(liveApprovals) { approval in
                        approvalCard(approval)
                    }
                }
            }

            if !attentionRuns.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    SectionHeader(title: "Runs that need attention")
                    ForEach(attentionRuns) { run in
                        RunListCard(run: run) {
                            runRef = RunRef(id: run.id)
                        }
                    }
                }
            }
        }
    }

    private func approvalCard(_ approval: Approval) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle()
                        .fill(Theme.warning.opacity(0.15))
                        .frame(width: 36, height: 36)
                    Image(systemName: approvalIcon(approval.type))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.warning)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(approval.runTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(2)
                    Text("\(approval.type.capitalized) · \(approval.agent?.name ?? "Teammate")")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 4)
                Text(approval.estimated)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
            }

            if let explanation = approval.policyExplanation, !explanation.isEmpty {
                Text(explanation)
                    .font(.caption)
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 6) {
                Image(systemName: "scope")
                    .font(.system(size: 9))
                Text(approval.target)
                    .lineLimit(1)
                Spacer(minLength: 6)
                Image(systemName: "clock")
                    .font(.system(size: 9))
                Text(Formatters.countdown(approval.expiresInSeconds))
            }
            .font(.system(size: 10))
            .foregroundStyle(Theme.tertiary)

            if let diff = approval.diffPreview, !diff.isEmpty {
                Text(diff)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.text.opacity(0.8))
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(9)
                    .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: 9))
            }

            HStack(spacing: 9) {
                Button {
                    Task { await decide(approval, approve: false) }
                } label: {
                    if actingID == approval.id {
                        ProgressView().tint(Theme.text)
                    } else {
                        Text("Reject")
                    }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(actingID != nil)

                Button {
                    Task { await decide(approval, approve: true) }
                } label: {
                    if actingID == approval.id {
                        ProgressView().tint(.white)
                    } else {
                        Text("Approve")
                    }
                }
                .buttonStyle(PrimaryButtonStyle(fullWidth: false))
                .disabled(actingID != nil)

                Spacer()

                Button {
                    runRef = RunRef(id: approval.runId)
                } label: {
                    Text("Details")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.accentBright)
                }
            }
        }
        .cardStyle(padding: 14)
    }

    private func approvalIcon(_ type: String) -> String {
        switch type.lowercased() {
        case "email", "mail": return "envelope.badge"
        case "payment", "purchase": return "creditcard"
        case "destructive", "delete": return "trash"
        case "write", "publish": return "square.and.arrow.up"
        default: return "hand.raised.fill"
        }
    }

    @ViewBuilder
    private var activity: some View {
        if activityRuns.isEmpty {
            EmptyStateView(
                icon: "bolt.slash",
                title: "No activity yet",
                message: "Runs you start show up here with their latest state."
            )
            .padding(.top, 6)
        } else {
            VStack(spacing: 10) {
                ForEach(activityRuns) { run in
                    RunListCard(run: run) {
                        runRef = RunRef(id: run.id)
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        if approvals.isEmpty && runs.isEmpty { isLoading = true }
        errorMessage = nil
        do {
            async let approvalsTask: ApprovalsEnvelope = state.api.get("/api/approvals")
            async let runsTask: RunsEnvelope = state.api.get("/api/runs?limit=40")
            let (approvalsValue, runsValue) = try await (approvalsTask, runsTask)
            approvals = approvalsValue.approvals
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

    private func decide(_ approval: Approval, approve: Bool) async {
        actingID = approval.id
        actionError = nil
        defer { actingID = nil }

        struct Result: Codable { let ok: Bool; let run: Run }
        do {
            let _: Result = try await state.api.post(
                "/api/approvals/\(approval.id)/\(approve ? "approve" : "reject")"
            )
            withAnimation(.easeOut(duration: 0.2)) {
                approvals.removeAll { $0.id == approval.id }
            }
            await load()
        } catch {
            if let apiError = error as? APIError, apiError == .unauthorized {
                await state.bootstrap()
            }
            actionError = APIError.describe(error)
            await load()
        }
    }
}
