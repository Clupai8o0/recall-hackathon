// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class RetentionPolicyTests: XCTestCase {
    func testDefaultLadder() {
        let evaluator = RetentionEvaluator.default
        XCTAssertEqual(evaluator.decide(score: 0.85), .noteOnly)
        XCTAssertEqual(evaluator.decide(score: 0.30), .noteOnly)
        XCTAssertEqual(evaluator.decide(score: 0.29), .discard)
        XCTAssertEqual(evaluator.decide(score: 0.0), .discard)
    }

    func testHigherThresholdWins() {
        let evaluator = RetentionEvaluator(
            rules: [
                RetentionRule(scoreThreshold: 0.3, action: .noteOnly),
                RetentionRule(scoreThreshold: 0.8, action: .noteWithRaw),
            ]
        )
        XCTAssertEqual(evaluator.decide(score: 0.9), .noteWithRaw)
        XCTAssertEqual(evaluator.decide(score: 0.5), .noteOnly)
        XCTAssertEqual(evaluator.decide(score: 0.1), .discard)
    }
}
