import SwiftUI

// MARK: - Avatars and state

struct AvatarView: View {
    let name: String
    var hue: Int = 250
    var size: CGFloat = 44

    private var initials: String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [Theme.hueColor(hue), Theme.hueColor(hue, brightness: 0.62)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            Circle()
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
            Text(initials.isEmpty ? "A" : initials)
                .font(.system(size: size * 0.34, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct StatePill: View {
    let state: String
    var compact: Bool = false

    private var color: Color {
        switch state.uppercased() {
        case "COMPLETED": return Theme.success
        case "RUNNING": return Theme.info
        case "QUEUED": return Theme.secondary
        case "WAITING_APPROVAL": return Theme.warning
        case "FAILED": return Theme.danger
        case "CANCELED": return Theme.tertiary
        default: return Theme.secondary
        }
    }

    private var label: String {
        switch state.uppercased() {
        case "WAITING_APPROVAL": return "Needs approval"
        case "QUEUED": return "Queued"
        case "RUNNING": return "Running"
        case "COMPLETED": return "Completed"
        case "FAILED": return "Failed"
        case "CANCELED": return "Canceled"
        default: return state.capitalized
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: compact ? 5 : 6, height: compact ? 5 : 6)
            Text(label)
                .font(.system(size: compact ? 10 : 11, weight: .semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, compact ? 7 : 9)
        .padding(.vertical, compact ? 3 : 4)
        .background(color.opacity(0.13), in: Capsule())
        .accessibilityLabel("Status \(label)")
    }
}

struct CategoryChip: View {
    let category: String

    var body: some View {
        Text(category.capitalized)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.categoryColor(category))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.categoryColor(category).opacity(0.14), in: Capsule())
    }
}

// MARK: - Errors and empty states

struct ErrorBanner: View {
    let message: String
    var retryTitle: String = "Try again"
    var retry: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.warning)
                .font(.system(size: 15, weight: .semibold))
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.text.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button(retryTitle, action: retry)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accentBright)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Theme.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.warning.opacity(0.22), lineWidth: 1)
        )
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.13))
                    .frame(width: 64, height: 64)
                Image(systemName: icon)
                    .font(.system(size: 25, weight: .semibold))
                    .foregroundStyle(Theme.accentBright)
            }
            VStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(Theme.text)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 20)
        .cardStyle(padding: 0)
    }
}

struct LoadingList: View {
    var rows: Int = 4
    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<rows, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.card)
                    .frame(height: 74)
                    .overlay(
                        ProgressView()
                            .tint(Theme.secondary)
                    )
            }
        }
        .accessibilityLabel("Loading")
    }
}

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var fullWidth: Bool = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, 13)
            .padding(.horizontal, fullWidth ? 0 : 18)
            .background(
                LinearGradient(
                    colors: [Theme.accent, Theme.accent.opacity(0.82)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.text)
            .padding(.vertical, 11)
            .padding(.horizontal, 16)
            .background(Theme.cardAlt, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// MARK: - Brand

struct OrbView: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Theme.accentBright, Theme.accent, Color(red: 0.22, green: 0.18, blue: 0.55)],
                        center: .init(x: 0.35, y: 0.3),
                        startRadius: 2,
                        endRadius: size * 0.75
                    )
                )
            Circle()
                .stroke(Color.white.opacity(0.22), lineWidth: 1)
            Circle()
                .fill(Color.white.opacity(0.25))
                .frame(width: size * 0.16, height: size * 0.16)
                .offset(x: -size * 0.18, y: -size * 0.18)
                .blur(radius: 3)
        }
        .frame(width: size, height: size)
        .shadow(color: Theme.accent.opacity(0.5), radius: size * 0.22, x: 0, y: size * 0.08)
        .accessibilityHidden(true)
    }
}

struct OfflineBanner: View {
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.exclamationmark")
            Text("You're offline — showing the last data loaded.")
                .font(.caption)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.warning)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(Theme.warning.opacity(0.10), in: Capsule())
    }
}

// MARK: - Layout helpers

struct StatTile: View {
    let label: String
    let value: String
    var caption: String? = nil
    var tint: Color = Theme.text

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .bold))
                .tracking(0.7)
                .foregroundStyle(Theme.tertiary)
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .minimumScaleFactor(0.7)
                .lineLimit(1)
            if let caption {
                Text(caption)
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 13)
    }
}

struct DividerLine: View {
    var body: some View {
        Rectangle()
            .fill(Theme.stroke)
            .frame(height: 1)
    }
}
