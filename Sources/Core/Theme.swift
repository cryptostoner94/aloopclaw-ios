import SwiftUI

enum Theme {
    static let bg = Color(red: 0.035, green: 0.035, blue: 0.055)
    static let bgElevated = Color(red: 0.055, green: 0.055, blue: 0.082)
    static let card = Color(red: 0.082, green: 0.082, blue: 0.118)
    static let cardAlt = Color(red: 0.110, green: 0.110, blue: 0.153)
    static let accent = Color(red: 0.435, green: 0.373, blue: 0.945)
    static let accentBright = Color(red: 0.584, green: 0.529, blue: 1.0)
    static let text = Color.white
    static let secondary = Color(white: 0.66)
    static let tertiary = Color(white: 0.44)
    static let success = Color(red: 0.196, green: 0.804, blue: 0.482)
    static let warning = Color(red: 0.980, green: 0.667, blue: 0.157)
    static let danger = Color(red: 0.949, green: 0.341, blue: 0.376)
    static let info = Color(red: 0.365, green: 0.678, blue: 0.996)
    static let stroke = Color.white.opacity(0.075)

    static func hueColor(_ hue: Int, brightness: Double = 0.92) -> Color {
        Color(hue: Double(max(0, min(360, hue))) / 360.0, saturation: 0.58, brightness: brightness)
    }

    static func categoryColor(_ category: String) -> Color {
        switch category {
        case "RESEARCH": return Color(red: 0.44, green: 0.42, blue: 0.96)
        case "INBOX": return Color(red: 0.28, green: 0.72, blue: 0.60)
        case "CODE": return Color(red: 0.35, green: 0.66, blue: 0.98)
        case "OPS": return Color(red: 0.95, green: 0.62, blue: 0.22)
        case "CONTENT": return Color(red: 0.92, green: 0.45, blue: 0.62)
        case "FINANCE": return Color(red: 0.42, green: 0.80, blue: 0.42)
        default: return Theme.accent
        }
    }

    static func icon(for name: String?) -> String {
        switch (name ?? "").lowercased() {
        case "search", "magnifyingglass": return "magnifyingglass"
        case "sparkles", "studio": return "sparkles"
        case "mail", "envelope": return "envelope.fill"
        case "headset", "support": return "headphones"
        case "code": return "chevron.left.forwardslash.chevron.right"
        case "chart", "finance": return "chart.line.uptrend.xyaxis"
        case "doc", "content": return "doc.text.fill"
        case "ops", "gear": return "gearshape.2.fill"
        case "inbox": return "tray.full.fill"
        default: return "sparkle"
        }
    }
}

extension View {
    func cardStyle(padding: CGFloat = 16, radius: CGFloat = 20) -> some View {
        self
            .padding(padding)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }

    func screenPadding() -> some View {
        padding(.horizontal, 20)
    }
}

struct ScreenBackground: View {
    var body: some View {
        ZStack {
            Theme.bg
            RadialGradient(
                colors: [Theme.accent.opacity(0.16), .clear],
                center: .topLeading,
                startRadius: 4,
                endRadius: 520
            )
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.35, blue: 0.65).opacity(0.10), .clear],
                center: .bottomTrailing,
                startRadius: 4,
                endRadius: 480
            )
        }
        .ignoresSafeArea()
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.secondary)
                }
            }
            Spacer(minLength: 12)
            if let trailing { trailing }
        }
    }
}
