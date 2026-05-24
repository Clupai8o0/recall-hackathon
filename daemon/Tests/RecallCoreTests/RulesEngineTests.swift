// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class RulesEngineTests: XCTestCase {
    func testBundledDefaultLoads() throws {
        let engine = try RulesEngine.loadBundledDefault()
        XCTAssertEqual(engine.config.version, 1)
        XCTAssertTrue(engine.config.exclusions.appBundleIDs.contains("com.lastpass.LastPass"))
        XCTAssertFalse(engine.config.significanceRules.isEmpty)
    }

    func testExclusionsDropPasswordManagers() throws {
        let engine = try RulesEngine.loadBundledDefault()
        XCTAssertFalse(
            engine.shouldCapture(bundleID: "com.lastpass.LastPass", windowTitle: nil)
        )
        XCTAssertFalse(
            engine.shouldCapture(bundleID: "com.1password.1password8", windowTitle: nil)
        )
        XCTAssertTrue(
            engine.shouldCapture(bundleID: "com.apple.Safari", windowTitle: "Apple")
        )
    }

    func testWindowTitleRegexBlocksPrivateBrowsing() throws {
        let engine = try RulesEngine.loadBundledDefault()
        XCTAssertFalse(
            engine.shouldCapture(
                bundleID: "com.apple.Safari",
                windowTitle: "Private Browsing — Safari"
            )
        )
    }

    func testSignificanceScoresMatchDefaultRules() throws {
        let engine = try RulesEngine.loadBundledDefault()
        XCTAssertEqual(
            engine.score(bundleID: "com.apple.dt.Xcode", windowTitle: nil),
            0.8
        )
        XCTAssertEqual(
            engine.score(bundleID: "us.zoom.xos", windowTitle: nil),
            0.9
        )
        XCTAssertEqual(
            engine.score(bundleID: "md.obsidian", windowTitle: nil),
            0.6
        )
        XCTAssertEqual(
            engine.score(bundleID: "com.unknown.app", windowTitle: nil),
            0.2
        )
    }

    func testRetentionLadderFromYAML() throws {
        let engine = try RulesEngine.loadBundledDefault()
        XCTAssertEqual(engine.config.retention.decide(score: 0.5), .noteOnly)
        XCTAssertEqual(engine.config.retention.decide(score: 0.1), .discard)
    }

    func testCustomRulesSurface() throws {
        let yaml = """
            version: 1
            exclusions:
              apps:
                - bundle_id: com.evil.banking
            significance:
              rules:
                - name: zoom
                  when:
                    app.bundle_id: us.zoom.xos
                  score: 0.95
                - name: default
                  when: always
                  score: 0.1
            retention:
              - if: score >= 0.5
                action: note_only
              - else:
                action: discard
            """
        let engine = try RulesEngine.load(yaml: yaml)
        XCTAssertFalse(engine.shouldCapture(bundleID: "com.evil.banking", windowTitle: nil))
        XCTAssertEqual(engine.score(bundleID: "us.zoom.xos", windowTitle: nil), 0.95)
        XCTAssertEqual(engine.config.retention.decide(score: 0.6), .noteOnly)
        XCTAssertEqual(engine.config.retention.decide(score: 0.4), .discard)
    }

    func testGlobMatching() {
        XCTAssertTrue(Predicate.matches(glob: "com.jetbrains.*", value: "com.jetbrains.intellij"))
        XCTAssertFalse(Predicate.matches(glob: "com.jetbrains.*", value: "com.apple.dt.Xcode"))
        XCTAssertTrue(Predicate.matches(glob: "*.banking.*", value: "com.acme.banking.app"))
    }
}
