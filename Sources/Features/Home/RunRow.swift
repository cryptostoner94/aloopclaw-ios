import SwiftUI

struct RunRow: View {
    let run: Run
    var showChevron: Bool = true

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(
                name: run.agent?.name ?? "AloopClaw",
                hue: run.agent?.avatarHue ?? 258,
                size: 38
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(run.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    StatePill(state: run.state, compact: true)
                    Text(run.agent?.name ?? "Unassigned")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    Text("·")
                        .foregroundStyle(Theme.tertiary)
                    Text(Formatters.ago(run.createdAt))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.tertiary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text(run.actual)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.text)
                Text("of \(run.estimated)")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.tertiary)
            }

            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.tertiary)
            }
        }
        .contentShape(Rectangle())
    }
}

struct RunListCard: View {
    let run: Run
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RunRow(run: run)
                .cardStyle(padding: 13)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(run.title), \(run.state.lowercased())")
    }
}
