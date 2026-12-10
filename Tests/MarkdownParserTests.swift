import XCTest
@testable import AloopClaw

final class MarkdownParserTests: XCTestCase {
    func testHeadingsParagraphsAndRules() {
        let blocks = MarkdownParser.parse("# Title\nFirst line\nsecond line\n\n---\n### Small ###")
        XCTAssertEqual(blocks, [
            .heading(level: 1, text: "Title"),
            .paragraph("First line\nsecond line"),
            .rule,
            .heading(level: 3, text: "Small")
        ])
    }

    func testHashWithoutSpaceIsNotAHeading() {
        XCTAssertEqual(MarkdownParser.parse("#hashtag"), [.paragraph("#hashtag")])
    }

    func testBulletOrderedAndTaskLists() {
        let blocks = MarkdownParser.parse("- one\n  - nested\n2. two\n3) three\n- [ ] todo\n- [x] done")
        XCTAssertEqual(blocks, [
            .listItem(depth: 0, marker: .bullet, text: "one"),
            .listItem(depth: 1, marker: .bullet, text: "nested"),
            .listItem(depth: 0, marker: .ordered(2), text: "two"),
            .listItem(depth: 0, marker: .ordered(3), text: "three"),
            .listItem(depth: 0, marker: .task(done: false), text: "todo"),
            .listItem(depth: 0, marker: .task(done: true), text: "done")
        ])
    }

    func testListContinuationLines() {
        let blocks = MarkdownParser.parse("- **Bold**: start\n  continues here\nNext paragraph")
        XCTAssertEqual(blocks, [
            .listItem(depth: 0, marker: .bullet, text: "**Bold**: start\ncontinues here"),
            .paragraph("Next paragraph")
        ])
    }

    func testFencedCodeKeepsIndentationAndLanguage() {
        let blocks = MarkdownParser.parse("Intro\n```swift\nfunc a() {\n    print(1)\n}\n```\nAfter")
        XCTAssertEqual(blocks, [
            .paragraph("Intro"),
            .code(language: "swift", code: "func a() {\n    print(1)\n}"),
            .paragraph("After")
        ])
    }

    func testIndentedFenceInsideListIsDedented() {
        let blocks = MarkdownParser.parse("- Tip\n\n  ```swift\n  let x = 1\n  ```")
        XCTAssertEqual(blocks, [
            .listItem(depth: 0, marker: .bullet, text: "Tip"),
            .code(language: "swift", code: "let x = 1")
        ])
    }

    func testUnterminatedFenceRunsToEnd() {
        XCTAssertEqual(MarkdownParser.parse("```\nabc\ndef"), [.code(language: nil, code: "abc\ndef")])
    }

    func testDocumentFenceIsUnwrapped() {
        // Shape returned by the live /api/chat endpoint for "give me markdown".
        let reply = "```markdown\n# Swift Tips\n\n- **Use Optionals**\n\n  ```swift\n  var name: String? = nil\n  ```\n```"
        let blocks = MarkdownParser.parse(reply)
        XCTAssertEqual(blocks.first, .heading(level: 1, text: "Swift Tips"))
        XCTAssertTrue(blocks.contains(.code(language: "swift", code: "var name: String? = nil")))
        XCTAssertFalse(blocks.contains { if case .code(let lang, _) = $0 { return lang == "markdown" } else { return false } })
    }

    func testNonMarkdownFenceIsKept() {
        let reply = "```python\nprint(1)\n```"
        XCTAssertEqual(MarkdownParser.plainText(reply), reply)
        XCTAssertEqual(MarkdownParser.parse(reply), [.code(language: "python", code: "print(1)")])
    }

    func testQuoteAndTable() {
        let blocks = MarkdownParser.parse("> quoted\n> more\n\n| Plan | Cap |\n|---|:---:|\n| Starter | $2 |\n| Pro |")
        XCTAssertEqual(blocks, [
            .quote("quoted\nmore"),
            .table(header: ["Plan", "Cap"], rows: [["Starter", "$2"], ["Pro", ""]])
        ])
    }

    func testPipeWithoutSeparatorIsParagraph() {
        XCTAssertEqual(MarkdownParser.parse("a | b"), [.paragraph("a | b")])
    }

    func testCRLFAndEmptyInput() {
        XCTAssertEqual(MarkdownParser.parse(""), [])
        XCTAssertEqual(MarkdownParser.parse("a\r\nb"), [.paragraph("a\nb")])
    }
}
