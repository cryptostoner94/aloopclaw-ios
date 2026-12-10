import SwiftUI
import UIKit

/// Renders a chat reply: headings, paragraphs, nested and task lists, quotes,
/// tables, rules and code blocks with a copy button. Inline Markdown (bold,
/// italics, strikethrough, links, inline code) is rendered by Foundation.
struct MarkdownView: View {
    let source: String
    var textColor: Color = Theme.text

    var body: some View {
        let blocks = MarkdownParser.parse(source)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func view(for block: MarkdownBlock) -> some View {
        switch block {
        case let .heading(level, text):
            InlineMarkdownText(text: text)
                .font(headingFont(level))
                .foregroundStyle(textColor)
                .padding(.top, level <= 2 ? 4 : 2)
        case let .paragraph(text):
            InlineMarkdownText(text: text)
                .font(.system(size: 15))
                .foregroundStyle(textColor)
                .lineSpacing(2.5)
        case let .listItem(depth, marker, text):
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                markerView(marker)
                    .frame(minWidth: 14, alignment: .trailing)
                InlineMarkdownText(text: text)
                    .font(.system(size: 15))
                    .foregroundStyle(textColor)
                    .strikethrough(marker == .task(done: true), color: Theme.tertiary)
                    .lineSpacing(2.5)
            }
            .padding(.leading, CGFloat(depth) * 16)
        case let .code(language, code):
            CodeBlockView(language: language, code: code)
        case let .quote(text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Theme.accentBright.opacity(0.7))
                    .frame(width: 3)
                InlineMarkdownText(text: text)
                    .font(.system(size: 15).italic())
                    .foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        case let .table(header, rows):
            TableBlockView(header: header, rows: rows)
        case .rule:
            DividerLine().padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func markerView(_ marker: MarkdownBlock.ListMarker) -> some View {
        switch marker {
        case .bullet:
            Circle()
                .fill(Theme.accentBright)
                .frame(width: 5, height: 5)
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] + 3 }
        case let .ordered(number):
            Text("\(number).")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.accentBright)
                .monospacedDigit()
        case let .task(done):
            Image(systemName: done ? "checkmark.square.fill" : "square")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(done ? Theme.success : Theme.secondary)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .system(size: 21, weight: .bold, design: .rounded)
        case 2: return .system(size: 18, weight: .bold, design: .rounded)
        case 3: return .system(size: 16, weight: .semibold)
        default: return .system(size: 15, weight: .semibold)
        }
    }
}

/// Inline Markdown through Foundation's parser; falls back to plain text if parsing fails.
struct InlineMarkdownText: View {
    let text: String

    var body: some View {
        Text(Self.attributed(text))
            .tint(Theme.accentBright)
            .fixedSize(horizontal: false, vertical: true)
    }

    static func attributed(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            allowsExtendedAttributes: false,
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        guard var attributed = try? AttributedString(markdown: text, options: options) else {
            return AttributedString(text)
        }
        for run in attributed.runs {
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributed[run.range].font = .system(size: 14, design: .monospaced)
                attributed[run.range].foregroundColor = Theme.accentBright
                attributed[run.range].backgroundColor = Theme.cardAlt
            }
        }
        return attributed
    }
}

struct CodeBlockView: View {
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language?.uppercased() ?? "CODE")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(0.6)
                    .foregroundStyle(Theme.tertiary)
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    Haptics.tap()
                    withAnimation(.easeOut(duration: 0.15)) { copied = true }
                    Task {
                        try? await Task.sleep(nanoseconds: 1_600_000_000)
                        withAnimation(.easeOut(duration: 0.2)) { copied = false }
                    }
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(copied ? Theme.success : Theme.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copied ? "Code copied" : "Copy code")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Color.white.opacity(0.03))

            DividerLine()

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code.isEmpty ? " " : code)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(Theme.text.opacity(0.92))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: true)
                    .padding(12)
            }
        }
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct TableBlockView: View {
    let header: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        InlineMarkdownText(text: cell)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .frame(minWidth: 70, alignment: .leading)
                    }
                }
                .background(Theme.cardAlt)
                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            InlineMarkdownText(text: cell)
                                .font(.system(size: 13))
                                .foregroundStyle(Theme.text.opacity(0.9))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(minWidth: 70, alignment: .leading)
                        }
                    }
                    .background(rowIndex.isMultiple(of: 2) ? Color.clear : Color.white.opacity(0.025))
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.stroke, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
