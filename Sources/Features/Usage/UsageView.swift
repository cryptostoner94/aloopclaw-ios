import SwiftUI

struct UsageView: View {
    @EnvironmentObject private var state: AppState

    @State private var usage: UsageSummary?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var usedFraction: Double {
        guard let usage else { return 0 }
        return min(1, max(0, usage.percentUsed))
    }

    private var stateOrder: [String] {
        ["RUNNING", "QUEUED", "WAITING_APPROVAL", "COMPLETED", "FAILED", "CANCELED"]
    }

    var body: some View {
        TabScaffold(title: "Usage") {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if state.isOffline {
                        OfflineBanner()
                    }

                    if isLoading && usage == nil {
                        LoadingList(rows: 3)
                            .padding(.top, 8)
                    } else if let errorMessage, usage == nil {
                        EmptyStateView(
                            icon: "chart.bar.xaxis",
                            title: "Usage couldn't load",
                            message: errorMessage,
                            actionTitle: "Try again"
                        ) {
                            Task { await load() }
                        }
                        .padding(.top, 8)
                    } else if let usage {
                        if let errorMessage {
                            ErrorBanner(message: errorMessage) {
                                Task { await load() }
                            }
                        }

                        hero(usage)
                        breakdown(usage)
                        runStates(usage)
                        planCard(usage)
                    }
                }
                .screenPadding()
                .padding(.top, 6)
                .padding(.bottom, 30)
            }
            .refreshable { await load() }
        }
        .task { if usage == nil { await load() } }
    }

    private func hero(_ usage: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("REMAINING")
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.tertiary)
                    Text(usage.remaining)
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.text)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(usage.plan.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.accentBright)
                    Text("of \(usage.cap) / \(usage.periodDays)d")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                }
            }

            VStack(spacing: 7) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Theme.cardAlt)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: barColors,
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(usedFraction > 0 ? 6 : 0, proxy.size.width * usedFraction))
                    }
                }
                .frame(height: 9)

                HStack {
                    Text("\(usage.spent) spent")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.text.opacity(0.85))
                    Spacer()
                    Text(String(format: "%.2f%% used", usage.percentUsed * 100))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                }
            }

            HStack(spacing: 10) {
                stat("Platform", usage.metered, "compute + tools")
                stat("Model", usage.model, "tokens")
                stat("Est.", usage.estimated, "this cycle")
            }

            if usage.percentUsed > 0.8 {
                Label("You're close to the cap. New runs pause when it's reached.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .cardStyle()
    }

    private var barColors: [Color] {
        if usedFraction > 0.85 { return [Theme.danger, Theme.warning] }
        if usedFraction > 0.65 { return [Theme.warning, Theme.warning.opacity(0.8)] }
        return [Theme.accent, Theme.accentBright]
    }

    private func stat(_ label: String, _ value: String, _ caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 8, weight: .bold))
                .tracking(0.6)
                .foregroundStyle(Theme.tertiary)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.text)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            Text(caption)
                .font(.system(size: 9))
                .foregroundStyle(Theme.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(11)
        .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func breakdown(_ usage: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeader(title: "Where it went", subtitle: "This cycle, by category")

            if usage.breakdown.lines.isEmpty {
                Text("No spend recorded yet in this cycle.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            } else {
                ForEach(usage.breakdown.lines) { line in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(line.label)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Text(line.amount)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Text("\(Int(line.share))%")
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.tertiary)
                                .frame(width: 34, alignment: .trailing)
                        }

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.cardAlt)
                                Capsule()
                                    .fill(color(for: line.category))
                                    .frame(width: max(3, proxy.size.width * min(1, max(0, line.share / 100))))
                            }
                        }
                        .frame(height: 5)

                        if let note = line.note, !note.isEmpty {
                            Text(note)
                                .font(.system(size: 10))
                                .foregroundStyle(Theme.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }

            DividerLine()

            HStack {
                Text("Platform")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Text(usage.breakdown.platform)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
            HStack {
                Text("Bring your own key")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondary)
                Spacer()
                Text(usage.breakdown.byok)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.text)
            }
        }
        .cardStyle()
    }

    private func color(for category: String) -> Color {
        switch category.lowercased() {
        case "compute": return Theme.accent
        case "api": return Theme.info
        case "model": return Theme.success
        case "tools": return Theme.warning
        default: return Theme.accentBright
        }
    }

    private func runStates(_ usage: UsageSummary) -> some View {
        let entries = stateOrder.compactMap { key -> (String, Int)? in
            guard let value = usage.runsByState[key], value > 0 else { return nil }
            return (key, value)
        }

        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Runs", subtitle: entries.isEmpty ? nil : "This cycle")

            if entries.isEmpty {
                Text("No runs in this cycle yet.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondary)
            } else {
                HStack(spacing: 9) {
                    ForEach(entries, id: \.0) { state, count in
                        VStack(spacing: 5) {
                            Text("\(count)")
                                .font(.system(size: 18, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.text)
                            Text(stateLabel(state))
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(stateColor(state))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }

            if usage.pendingApprovals > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.warning)
                    Text("\(usage.pendingApprovals) approval\(usage.pendingApprovals == 1 ? "" : "s") waiting in your Inbox.")
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                    Spacer()
                }
                .padding(10)
                .background(Theme.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
        }
        .cardStyle()
    }

    private func stateLabel(_ state: String) -> String {
        switch state {
        case "WAITING_APPROVAL": return "Paused"
        default: return state.capitalized
        }
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "COMPLETED": return Theme.success
        case "RUNNING": return Theme.info
        case "WAITING_APPROVAL": return Theme.warning
        case "FAILED": return Theme.danger
        default: return Theme.tertiary
        }
    }

    private func planCard(_ usage: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Plan", subtitle: "\(usage.plan.capitalized) · \(usage.periodDays)-day cycle")
            Text(usage.ads
                 ? "This plan is supported by ads. Upgrading removes them."
                 : "No ads on this workspace. Compute is metered against your cap, and unused budget rolls over within the cycle.")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if usage.adminFree {
                Label("Admin-free workspace: platform fees are waived.", systemImage: "checkmark.seal.fill")
                    .font(.caption2)
                    .foregroundStyle(Theme.success)
            }
        }
        .cardStyle()
    }

    @MainActor
    private func load() async {
        if usage == nil { isLoading = true }
        errorMessage = nil
        do {
            let value: UsageSummary = try await state.api.get("/api/usage/summary")
            usage = value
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
