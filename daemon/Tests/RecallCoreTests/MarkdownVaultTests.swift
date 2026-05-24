// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class MarkdownVaultTests: XCTestCase {
    private func tempLocator() -> (VaultLocator, URL) {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-vault-\(UUID().uuidString)", isDirectory: true)
        return (VaultLocator(root: tmp), tmp)
    }

    func testWritesAtomicallyAndPathIsRelative() throws {
        let (locator, dir) = tempLocator()
        defer { try? FileManager.default.removeItem(at: dir) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let vault = MarkdownVault(locator: locator, calendar: calendar)

        let note = RenderedNote(
            id: "f_TESTID",
            timestamp: Date(timeIntervalSince1970: 1_788_998_400 + 51_781),  // 14:23:01 UTC
            kind: .screen,
            title: "Editing CaptureCoordinator.swift",
            body: "## Captured\n\nhello"
        )
        let url = try vault.write(note)

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(url.lastPathComponent.hasSuffix("--f_TESTID.md"))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("14-23-01--"))
        XCTAssertTrue(url.path.contains("/notes/2026/09/10/"))

        let rel = vault.relativePath(of: url)
        XCTAssertTrue(rel.hasPrefix("notes/2026/09/10/"))

        // No leftover .tmp files.
        let dayDir = locator.notesDirectory(for: note.timestamp, calendar: calendar)
        let files = try FileManager.default.contentsOfDirectory(atPath: dayDir.path)
        XCTAssertFalse(files.contains(where: { $0.hasSuffix(".tmp") }))
    }

    func testOverwritesExistingFinal() throws {
        let (locator, dir) = tempLocator()
        defer { try? FileManager.default.removeItem(at: dir) }
        let vault = MarkdownVault(locator: locator)

        let note = RenderedNote(
            id: "f_DUPE",
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            kind: .screen,
            body: "first"
        )
        let url1 = try vault.write(note)
        let url2 = try vault.write(note)  // same id, same timestamp → same filename
        XCTAssertEqual(url1, url2)
    }
}
