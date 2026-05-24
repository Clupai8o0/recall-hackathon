// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class MarkdownRendererTests: XCTestCase {
    func testRendersFrontmatterAndBody() {
        let date = Date(timeIntervalSince1970: 1_788_998_400)  // 2026-09-10 UTC
        let note = RenderedNote(
            id: "f_01HW000000000000000000000A",
            timestamp: date,
            kind: .screen,
            title: "Editing CaptureCoordinator.swift",
            body: "## Captured\n\nhello world",
            appBundle: "com.apple.dt.Xcode",
            windowTitle: "CaptureCoordinator.swift — Recall",
            displayID: 1,
            significance: 0.83,
            extractor: "heuristic"
        )
        let md = MarkdownRenderer().render(note)
        XCTAssertTrue(md.hasPrefix("---\n"))
        XCTAssertTrue(md.contains("\nid: f_01HW000000000000000000000A\n"))
        XCTAssertTrue(md.contains("\nkind: screen\n"))
        XCTAssertTrue(md.contains("\napp: com.apple.dt.Xcode\n"))
        XCTAssertTrue(md.contains("\nsignificance: 0.830\n"))
        XCTAssertTrue(md.contains("\nextractor: heuristic\n"))
        XCTAssertTrue(md.contains("\n## Captured\n\nhello world\n"))
        XCTAssertTrue(md.hasSuffix("\n"))
    }

    func testQuotesYAMLScalarsWithSpecialChars() {
        let note = RenderedNote(
            id: "x",
            timestamp: Date(timeIntervalSince1970: 0),
            kind: .screen,
            title: "Bug: 1Password autofill misfires",
            body: ""
        )
        let md = MarkdownRenderer().render(note)
        XCTAssertTrue(md.contains("title: \"Bug: 1Password autofill misfires\""))
    }

    func testKebabSlug() {
        XCTAssertEqual(
            MarkdownRenderer.kebabSlug(from: "Hello, World!", maxLength: 40),
            "hello-world"
        )
        XCTAssertEqual(
            MarkdownRenderer.kebabSlug(
                from: "  This is a very long title that should be truncated  ",
                maxLength: 20
            ),
            "this-is-a-very-long"
        )
        XCTAssertEqual(
            MarkdownRenderer.kebabSlug(from: "💡✨", maxLength: 10),
            "untitled"
        )
    }

    func testIdentifierIsTimeSortable() {
        let early = NoteIdentifier.ulid(now: Date(timeIntervalSince1970: 1_700_000_000))
        let later = NoteIdentifier.ulid(now: Date(timeIntervalSince1970: 1_788_998_400))
        XCTAssertLessThan(early, later)
        XCTAssertEqual(early.count, 26)
        XCTAssertEqual(later.count, 26)
    }
}
