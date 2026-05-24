// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class ActivityDigesterTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func captures(_ n: Int) -> [CaptureSummary] {
        (0..<n).map {
            CaptureSummary(
                timestamp: base.addingTimeInterval(Double($0) * 60),
                appBundle: "com.example.app",
                windowTitle: "Window \($0)",
                text: "screen text \($0)"
            )
        }
    }

    func testParsesWellFormedJSON() {
        let json = """
            {"summary": "Worked on auth.", "threads": [{"task": "Fix token refresh", "minutes": 25, "detail": "actor"}], \
            "focus": "auth", "next_actions": ["open PR", "add test"]}
            """
        let digest = ActivityDigester.parse(json, model: "m", captures: captures(3))
        XCTAssertEqual(digest.summary, "Worked on auth.")
        XCTAssertEqual(digest.focus, "auth")
        XCTAssertEqual(digest.threads.count, 1)
        XCTAssertEqual(digest.threads.first?.task, "Fix token refresh")
        XCTAssertEqual(digest.threads.first?.minutes, 25)
        XCTAssertEqual(digest.nextActions, ["open PR", "add test"])
        XCTAssertEqual(digest.captureCount, 3)
        XCTAssertEqual(digest.windowStart, base)
    }

    func testParsesJSONWrappedInProse() {
        // Some models prepend a sentence or a code fence despite instructions.
        let messy = "Sure! Here is the JSON:\n```json\n{\"summary\":\"S\",\"threads\":[],\"next_actions\":[]}\n```"
        let digest = ActivityDigester.parse(messy, model: "m", captures: captures(2))
        XCTAssertEqual(digest.summary, "S")
        XCTAssertTrue(digest.threads.isEmpty)
    }

    func testParsesIntegerMinutesGivenAsString() {
        let json = #"{"summary":"S","threads":[{"task":"T","minutes":"15 min","detail":null}]}"#
        let digest = ActivityDigester.parse(json, model: "m", captures: captures(1))
        XCTAssertEqual(digest.threads.first?.minutes, 15)
    }

    func testFallsBackToRawTextOnGarbage() {
        let digest = ActivityDigester.parse("not json at all", model: "m", captures: captures(1))
        XCTAssertEqual(digest.summary, "not json at all")
        XCTAssertTrue(digest.threads.isEmpty)
        XCTAssertTrue(digest.nextActions.isEmpty)
    }

    func testSampleCapsCountAndKeepsEnds() {
        let many = captures(200)
        let sampled = ActivityDigester.sample(many)
        XCTAssertEqual(sampled.count, ActivityDigester.maxCaptures)
        XCTAssertEqual(sampled.first?.timestamp, many.first?.timestamp)
        XCTAssertEqual(sampled.last?.timestamp, many.last?.timestamp)
    }

    func testSampleLeavesSmallWindowsUntouched() {
        let few = captures(5)
        XCTAssertEqual(ActivityDigester.sample(few).count, 5)
    }

    func testBuildPromptIncludesHeaderAndCaptures() {
        let prompt = ActivityDigester.buildPrompt(captures: captures(2))
        XCTAssertTrue(prompt.contains("activity analyst"))
        XCTAssertTrue(prompt.contains("com.example.app"))
        XCTAssertTrue(prompt.contains("screen text 0"))
    }

    func testTokensPerSecond() {
        var t = OllamaClient.Timings()
        t.evalCount = 100
        t.evalDurationNs = 2_000_000_000  // 2s
        XCTAssertEqual(t.tokensPerSecond ?? 0, 50, accuracy: 0.001)
        XCTAssertNil(OllamaClient.Timings().tokensPerSecond)
    }
}
