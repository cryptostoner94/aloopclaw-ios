import SwiftUI

struct InboxView: View {
    @EnvironmentObject private var state: AppState

    @State private var approvals: [Approval] = []
    @State private var runs: [Run] = []
    @State private var isLoading = true
    @State private var errorMessage: String? = nil
    @State private var actionError: String? = nil
    @State private var actingID: String? = nil
    @State private var runRef: RunRef? = nil
    @State private var segment: Segment = .decisions
    @State private var searchText = ""
    @State private var sort: Sort = .recent
    @State private var selectedForBulk: Set<String> = []

    private struct RunRef: Identifiable { let id: String }

    private enum Segment: String, CaseIterable {
        case decisions = "Decisions"
        case activity = "Activity"
    }

    private enum Sort: String, CaseIterable {
        case recent = "Recent"
        case oldest = "Oldest"
        case cost = "Cost"
    }

    private var attentionRuns: [Run] {
        runs.filter { $0.state == "WAITING_APPROVAL" || $0.state == "FAILED" }
    }

    private var activityRuns: [Run] {
        runs.filter { $0.state != "WAITING_APPROVAL" }
    }

    private var filteredApprovals: [Approval] {
        guard !searchText.isEmpty else { return approvals.sorted(by: sortOrder) }
        return approvals.filter { $0.runTitle.localizedCaseInsensitiveContains(searchText) || ($0.agent?.name ?? "").localizedCaseInsensitiveContains(searchText) }.sorted(by: sortOrder)
    }

    private var filteredActivity: [Run] {
        guard !searchText.isEmpty else { return activityRuns.sorted(by: sortOrder) }
        return activityRuns.filter { $0.title.localizedCaseInsensitiveContains(searchText) || ($0.agent?.name ?? "").localizedCaseInsensitiveContains(searchText) }.sorted(by: sortOrder)
    }

    private func sortOrder(_ a: Approval, _ b: Approval) -> Bool {
        switch sort {
        case .recent: return (a.expiresAt ?? .distantPast) > (b.expiresAt ?? .distantPast)
        case .oldest: return (a.expiresAt ?? .distantPast) < (b.expiresAt ?? .distantPast)
        case .cost: return a.estimatedMicro > b.estimatedMicro
        }
    }

    private func sortOrder(_ a: Run, _ b: Run) -> Bool {
        switch sort {
        case .recent: return (a.createdAt ?? .distantPast) > (b.createdAt ?? .distantPast)
        case .oldest: return (a.createdAt ?? .distantPast) < (b.createdAt ?? .distantPast)
        case .cost: return a.actualMicro > b.actualMicro
        }
    }

    var body: some View {
        TabScaffold(title: "Inbox") {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    // Search bar
                    if !approvals.isEmpty || !runs.isEmpty {
                        searchBar
                            .padding(.top, 6)
                    }

                    segmentedControl

                    // Sort (activity only)
                    if segment == .activity && !activityRuns.isEmpty {
                        sortPicker
                            .padding(.top, 8)
                    }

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
                            decisionsSection
                        } else {
                            activitySection
                        }

                        // Bulk actions
                        if !selectedForBulk.isEmpty {
                            bulkActionsBar
                        }
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
            .task {
                if approvals.isEmpty && runs.isEmpty { await load() }
            }
            .sheet(item: $runRef) { ref in
                RunDetailView(runID: ref.id)
                    .environmentObject(state)
            }
        }
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13))
                .foregroundStyle(Theme.tertiary)
            TextField("Search runs", text: $searchText)
                .font(.system(size: 14))
                .foregroundStyle(Theme.text)
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.tertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .padding(.horizontal, 20)
    }

    private var sortPicker: some View {
        Picker("Sort", selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { value in
                Text(value.rawValue).tag(value)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 20)
    }

    private var segmentedControl: some View {
        HStack(spacing: 4) {
            ForEach(Segment.allCases, id: \.self) { value in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { segment = value }
                } label: {
                    HStack(spacing: 6) {
                        Text(value.rawValue)
                        if value == .decisions && !approvals.isEmpty {
                            Text("\(approvals.count)")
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
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var decisionsSection: some View {
        if filteredApprovals.isEmpty && attentionRuns.isEmpty {
            EmptyStateView(
                icon: "checkmark.circle",
                title: "Nothing needs you",
                message: "Approvals and failed runs land here. Everything else keeps running."
            )
            .padding(.top, 6)
        } else {
            if !filteredApprovals.isEmpty {
                VStack(alignment: .leading, spacing: 11) {
                    SectionHeader(title: "Waiting on you", subtitle: "The run is paused until you decide.")
                    ForEach(filteredApprovals) { approval in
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
    private var activitySection: some View {
        if filteredActivity.isEmpty {
            EmptyStateView(
                icon: "bolt.slash",
                title: "No activity yet",
                message: "Runs you start show up here with their latest state."
            )
            .padding(.top, 6)
        } else {
            VStack(spacing: 10) {
                ForEach(filteredActivity) { run in
                    RunListCard(run: run) {
                        runRef = RunRef(id: run.id)
                    }
                }
            }
        }
    }

    private var bulkActionsBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(selectedForBulk.count) selected")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Spacer()
                Button {
                    selectedForBulk.removeAll()
                } label: {
                    Text("Clear selection")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 10) {
                Button {
                    Task { await bulkRetry() }
                } label: {
                    Text("Retry selected")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    Task { await bulkCancel() }
                } label: {
                    Text("Cancel selected")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.danger, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 10)
        }
        .background(Theme.bgElevated)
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

    private func bulkRetry() async {
        let ids = Array(selectedForBulk)
        for id in ids {
            do {
                _ = try await state.api.retryRun(id)
            } catch {
                // continue with others
            }
        }
        selectedForBulk.removeAll()
        await load()
    }

    private func bulkCancel() async {
        let ids = Array(selectedForBulk)
        for id in ids {
            do {
                _ = try await state.api.cancelRun(id)
            } catch {
                // continue with others
            }
        }
        selectedForBulk.removeAll()
        await load()
    }
}
