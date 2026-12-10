import Foundation

/// A block of a chat reply. Inline styling (bold, italics, links, inline code)
/// is kept inside the text and rendered by the view layer.
enum MarkdownBlock: Equatable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case listItem(depth: Int, marker: ListMarker, text: String)
    case code(language: String?, code: String)
    case quote(String)
    case table(header: [String], rows: [[String]])
    case rule

    enum ListMarker: Equatable {
        case bullet
        case ordered(Int)
        case task(done: Bool)
    }
}

/// Block-level Markdown parser tuned for LLM chat replies.
///
/// It is tolerant by design: an unterminated code fence becomes a code block
/// running to the end (replies can be cut off), indented fences inside list
/// items are recognised, and a reply wrapped entirely in a ```markdown fence is
/// unwrapped so it renders as formatted text instead of raw source.
enum MarkdownParser {
    static func parse(_ source: String) -> [MarkdownBlock] {
        let text = unwrapDocumentFence(source.replacingOccurrences(of: "\r\n", with: "\n"))
        let lines = text.components(separatedBy: "\n")
        var blocks: [MarkdownBlock] = []
        var paragraph: [String] = []
        var index = 0

        func flushParagraph() {
            let joined = paragraph.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { blocks.append(.paragraph(joined)) }
            paragraph.removeAll()
        }

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                flushParagraph()
                index += 1
                continue
            }

            // Fenced code (``` or ~~~), possibly indented.
            if let fence = fenceInfo(trimmed) {
                flushParagraph()
                let indent = leadingSpaces(line)
                var body: [String] = []
                index += 1
                while index < lines.count {
                    let candidate = lines[index]
                    let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
                    if candidateTrimmed.hasPrefix(fence.marker), candidateTrimmed.allSatisfy({ $0 == fence.marker.first }) {
                        index += 1
                        break
                    }
                    body.append(dropIndent(candidate, upTo: indent))
                    index += 1
                }
                blocks.append(.code(language: fence.language, code: body.joined(separator: "\n")))
                continue
            }

            if let heading = headingInfo(trimmed) {
                flushParagraph()
                blocks.append(.heading(level: heading.level, text: heading.text))
                index += 1
                continue
            }

            if isRule(trimmed) {
                flushParagraph()
                blocks.append(.rule)
                index += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                var quoted: [String] = []
                while index < lines.count {
                    let q = lines[index].trimmingCharacters(in: .whitespaces)
                    guard q.hasPrefix(">") else { break }
                    var content = String(q.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoted.append(content)
                    index += 1
                }
                blocks.append(.quote(quoted.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)))
                continue
            }

            if trimmed.contains("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
                flushParagraph()
                let header = tableCells(trimmed)
                var rows: [[String]] = []
                index += 2
                while index < lines.count {
                    let rowLine = lines[index].trimmingCharacters(in: .whitespaces)
                    guard !rowLine.isEmpty, rowLine.contains("|") else { break }
                    var cells = tableCells(rowLine)
                    if cells.count < header.count { cells += Array(repeating: "", count: header.count - cells.count) }
                    if cells.count > header.count { cells = Array(cells.prefix(header.count)) }
                    rows.append(cells)
                    index += 1
                }
                blocks.append(.table(header: header, rows: rows))
                continue
            }

            if let item = listItemInfo(line) {
                flushParagraph()
                var text = item.text
                index += 1
                // Lazy continuation lines belong to the item.
                while index < lines.count {
                    let next = lines[index]
                    let nextTrimmed = next.trimmingCharacters(in: .whitespaces)
                    if nextTrimmed.isEmpty || listItemInfo(next) != nil || fenceInfo(nextTrimmed) != nil
                        || headingInfo(nextTrimmed) != nil || nextTrimmed.hasPrefix(">") || isRule(nextTrimmed) {
                        break
                    }
                    guard leadingSpaces(next) > 0 else { break }
                    text += "\n" + nextTrimmed
                    index += 1
                }
                blocks.append(.listItem(depth: item.depth, marker: item.marker, text: text))
                continue
            }

            paragraph.append(trimmed)
            index += 1
        }
        flushParagraph()
        return blocks
    }

    /// Removes a fence that wraps the whole reply when it is labelled as Markdown
    /// (or unlabelled and clearly contains Markdown structure).
    static func unwrapDocumentFence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```"), trimmed.hasSuffix("```"), trimmed.count > 6 else { return text }
        guard let firstBreak = trimmed.firstIndex(of: "\n") else { return text }
        let label = trimmed[trimmed.index(trimmed.startIndex, offsetBy: 3)..<firstBreak]
            .trimmingCharacters(in: .whitespaces).lowercased()
        guard label == "markdown" || label == "md" else { return text }
        var inner = String(trimmed[trimmed.index(after: firstBreak)...])
        inner.removeLast(3)
        return inner.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Plain text for copying or sharing: the reply without a document fence.
    static func plainText(_ source: String) -> String {
        unwrapDocumentFence(source.replacingOccurrences(of: "\r\n", with: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Line classifiers

    private static func fenceInfo(_ trimmed: String) -> (marker: String, language: String?)? {
        for marker in ["```", "~~~"] where trimmed.hasPrefix(marker) {
            let rest = trimmed.dropFirst(3)
            // A closing-only line like "```" also opens a block when no block is open.
            let language = rest.trimmingCharacters(in: .whitespaces)
                .components(separatedBy: .whitespaces).first ?? ""
            if language.contains("`") { return nil }
            return (marker, language.isEmpty ? nil : language.lowercased())
        }
        return nil
    }

    private static func headingInfo(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        for character in trimmed {
            if character == "#" { level += 1 } else { break }
        }
        guard (1...6).contains(level) else { return nil }
        let rest = trimmed.dropFirst(level)
        guard rest.isEmpty || rest.first == " " else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        while text.hasSuffix("#") { text.removeLast() }
        return (level, text.trimmingCharacters(in: .whitespaces))
    }

    private static func isRule(_ trimmed: String) -> Bool {
        let compact = trimmed.replacingOccurrences(of: " ", with: "")
        guard compact.count >= 3, let first = compact.first, "-*_".contains(first) else { return false }
        return compact.allSatisfy { $0 == first }
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("-"), trimmed.contains("|") || trimmed.hasPrefix(":") || trimmed.hasPrefix("-") else { return false }
        let cells = tableCells(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let c = cell.trimmingCharacters(in: .whitespaces)
            return !c.isEmpty && c.contains("-") && c.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }

    private static func tableCells(_ trimmed: String) -> [String] {
        var row = trimmed
        if row.hasPrefix("|") { row.removeFirst() }
        if row.hasSuffix("|") { row.removeLast() }
        return row.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func listItemInfo(_ line: String) -> (depth: Int, marker: MarkdownBlock.ListMarker, text: String)? {
        let indent = leadingSpaces(line)
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let first = trimmed.first else { return nil }

        var marker: MarkdownBlock.ListMarker
        var rest: Substring

        if "-*+".contains(first) {
            let after = trimmed.dropFirst()
            guard after.first == " " else { return nil }
            marker = .bullet
            rest = after.dropFirst()
        } else if first.isNumber {
            let digits = trimmed.prefix(while: { $0.isNumber })
            guard digits.count <= 4 else { return nil }
            let after = trimmed.dropFirst(digits.count)
            guard let punctuation = after.first, punctuation == "." || punctuation == ")" else { return nil }
            let body = after.dropFirst()
            guard body.first == " " else { return nil }
            marker = .ordered(Int(digits) ?? 1)
            rest = body.dropFirst()
        } else {
            return nil
        }

        var text = String(rest).trimmingCharacters(in: .whitespaces)
        if case .bullet = marker {
            let lower = text.lowercased()
            if lower.hasPrefix("[ ] ") || lower == "[ ]" {
                marker = .task(done: false)
                text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            } else if lower.hasPrefix("[x] ") || lower == "[x]" {
                marker = .task(done: true)
                text = String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            }
        }
        return (min(indent / 2, 4), marker, text)
    }

    private static func leadingSpaces(_ line: String) -> Int {
        var count = 0
        for character in line {
            if character == " " { count += 1 }
            else if character == "\t" { count += 4 }
            else { break }
        }
        return count
    }

    private static func dropIndent(_ line: String, upTo indent: Int) -> String {
        guard indent > 0 else { return line }
        var removed = 0
        var index = line.startIndex
        while index < line.endIndex, removed < indent, line[index] == " " {
            removed += 1
            index = line.index(after: index)
        }
        return String(line[index...])
    }
}
