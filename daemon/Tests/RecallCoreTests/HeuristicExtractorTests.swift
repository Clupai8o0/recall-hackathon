// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class HeuristicExtractorTests: XCTestCase {
    private let extractor = HeuristicExtractor()
    private let fixedTimestamp = Date(timeIntervalSince1970: 1_700_000_000)

    private func extract(_ ocrText: String, context: ExtractorContext = .init()) async throws -> ExtractedNote {
        try await extractor.extract(
            input: ExtractorInput(ocrText: ocrText, timestamp: fixedTimestamp, context: context)
        )
    }

    // MARK: - Stage tests

    func testCleanLinesDropsTinyAndEmpty() {
        let cleaned = HeuristicExtractor.cleanLines(
            from: """

                ok
                this is a line

                x
                """
        )
        XCTAssertEqual(cleaned, ["this is a line"])
    }

    func testFindsURLsAndEmails() {
        let urls = HeuristicExtractor.findAll(
            pattern: HeuristicExtractor.urlPattern,
            in: ["see https://example.com/x and https://example.com/x"]
        )
        XCTAssertEqual(urls, ["https://example.com/x"])  // dedup preserved order

        let emails = HeuristicExtractor.findAll(
            pattern: HeuristicExtractor.emailPattern,
            in: ["mail me at hi@example.org or other@a.io"]
        )
        XCTAssertEqual(emails, ["hi@example.org", "other@a.io"])
    }

    func testFindsTodos() {
        // The regex is intentionally permissive: any TODO followed by a
        // word boundary character qualifies. CamelCase identifiers
        // (`todoCamelCase`) are skipped because they fail the `\b` after.
        let todos = HeuristicExtractor.findAll(
            pattern: HeuristicExtractor.todoPattern,
            in: [
                "TODO: write tests",
                "TODO refactor the renderer",
                "todoCamelCaseShouldNotMatch",
            ]
        )
        XCTAssertEqual(
            todos,
            ["TODO: write tests", "TODO refactor the renderer"]
        )
    }

    func testFindsFilePaths() {
        let paths = HeuristicExtractor.findAll(
            pattern: HeuristicExtractor.pathPattern,
            in: ["edit /Users/me/proj/foo.swift quickly"]
        )
        XCTAssertEqual(paths, ["/Users/me/proj/foo.swift"])
    }

    // MARK: - End-to-end fixture-style tests

    func testCodeEditorFixture() async throws {
        let ocr = """

            Sources/RecallCore/Capture/CaptureCoordinator.swift
            public func start() {

            TODO: replace stub with reconcileSessions
            }
            See https://developer.apple.com/documentation/screencapturekit
            """

        let note = try await extract(
            ocr,
            context: ExtractorContext(
                appBundle: "com.apple.dt.Xcode",
                windowTitle: "CaptureCoordinator.swift — Recall"
            )
        )

        // Title: longest prose-ish line wins over windowTitle. The TODO line
        // qualifies (no /=|, length 41).
        XCTAssertEqual(note.title, "TODO: replace stub with reconcileSessions")

        // Section ordering and content presence.
        XCTAssertTrue(note.body.contains("## Context\n\n- app: `com.apple.dt.Xcode`"))
        XCTAssertTrue(note.body.contains("- window: CaptureCoordinator.swift — Recall"))
        XCTAssertTrue(note.body.contains("## Captured\n\nSources/RecallCore/Capture/CaptureCoordinator.swift"))
        XCTAssertTrue(note.body.contains("## Links\n\n- https://developer.apple.com/documentation/screencapturekit"))
        XCTAssertTrue(note.body.contains("## Todos\n\n- TODO: replace stub with reconcileSessions"))

        // Determinism: same input → identical output across two runs.
        let again = try await extract(
            ocr,
            context: ExtractorContext(
                appBundle: "com.apple.dt.Xcode",
                windowTitle: "CaptureCoordinator.swift — Recall"
            )
        )
        XCTAssertEqual(note, again)
    }

    func testPlainProseFixture() async throws {
        // Two prose lines, no URLs/paths/todos. Title should be the longer.
        let ocr = """
            Quarterly review notes for the platform team
            Next sync is on Friday
            """
        let note = try await extract(
            ocr,
            context: ExtractorContext(
                appBundle: "md.obsidian",
                windowTitle: "Q3 review.md"
            )
        )
        XCTAssertEqual(note.title, "Quarterly review notes for the platform team")
        XCTAssertTrue(note.body.contains("## Context"))
        XCTAssertTrue(note.body.contains("## Captured"))
        XCTAssertFalse(note.body.contains("## Links"))
        XCTAssertFalse(note.body.contains("## Todos"))
    }
}
