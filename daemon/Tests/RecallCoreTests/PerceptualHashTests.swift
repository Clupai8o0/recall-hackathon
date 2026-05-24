// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class PerceptualHashTests: XCTestCase {
    func testHammingDistanceIsSymmetric() {
        let a = PerceptualHash(value: 0xFF00_FF00_FF00_FF00)
        let b = PerceptualHash(value: 0xFF00_FF00_FF00_FF01)
        XCTAssertEqual(a.hammingDistance(to: b), 1)
        XCTAssertEqual(b.hammingDistance(to: a), 1)
    }

    func testRingBufferRejectsNearDuplicates() {
        let buffer = PerceptualHashRingBuffer(capacity: 4, threshold: 2)
        let original = PerceptualHash(value: 0xFFFF_0000_FFFF_0000)
        XCTAssertTrue(buffer.observeIfNovel(original))
        // Flip one bit — within threshold → rejected.
        let oneBitDifferent = PerceptualHash(value: original.value ^ 1)
        XCTAssertFalse(buffer.observeIfNovel(oneBitDifferent))
        // Flip many bits — well past threshold → accepted.
        let veryDifferent = PerceptualHash(value: ~original.value)
        XCTAssertTrue(buffer.observeIfNovel(veryDifferent))
    }

    func testRingBufferEvictsOldEntries() {
        let buffer = PerceptualHashRingBuffer(capacity: 2, threshold: 0)
        let a = PerceptualHash(value: 1)
        let b = PerceptualHash(value: 2)
        let c = PerceptualHash(value: 3)
        XCTAssertTrue(buffer.observeIfNovel(a))
        XCTAssertTrue(buffer.observeIfNovel(b))
        XCTAssertTrue(buffer.observeIfNovel(c))  // evicts a
        // a is now considered novel again
        XCTAssertTrue(buffer.observeIfNovel(a))
        XCTAssertEqual(buffer.count, 2)
    }
}
