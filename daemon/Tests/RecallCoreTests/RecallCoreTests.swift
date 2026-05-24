// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class RecallCoreTests: XCTestCase {
    func testVersionIsNonEmpty() {
        XCTAssertFalse(Recall.version.isEmpty)
    }

    func testBundleIdentifierIsReverseDNS() {
        XCTAssertTrue(Recall.bundleIdentifier.contains("."))
        XCTAssertEqual(Recall.bundleIdentifier, "dev.recall.app")
    }
}
