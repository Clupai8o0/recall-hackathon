// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class VaultLocatorTests: XCTestCase {
    func testDateShardedDirectory() {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-test-\(UUID().uuidString)", isDirectory: true)
        let locator = VaultLocator(root: tmp)
        let date = Date(timeIntervalSince1970: 1_788_998_400)  // 2026-09-10 (UTC)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let url = locator.notesDirectory(for: date, calendar: calendar)
        XCTAssertTrue(
            url.path.hasSuffix("/notes/2026/09/10"),
            "expected …/notes/2026/09/10 — got \(url.path)"
        )
    }

    func testEnsureExistsIsIdempotent() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let locator = VaultLocator(root: tmp)
        try locator.ensureExists()
        try locator.ensureExists()  // no throw on re-run
        var isDir: ObjCBool = false
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: locator.notesDirectory.path, isDirectory: &isDir)
        )
        XCTAssertTrue(isDir.boolValue)

        let gitignore = locator.notesDirectory.appendingPathComponent(".gitignore")
        XCTAssertTrue(FileManager.default.fileExists(atPath: gitignore.path))
        let content = try String(contentsOf: gitignore, encoding: .utf8)
        XCTAssertTrue(content.contains("*.heic"))
        XCTAssertTrue(content.contains("*.m4a"))
    }

    func testMigratesLegacyWatcherDirectoryOnce() throws {
        let fm = FileManager.default
        let support = fm.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: support) }
        let legacy = support.appendingPathComponent("Watcher", isDirectory: true)
        let modern = support.appendingPathComponent("Recall", isDirectory: true)
        try fm.createDirectory(
            at: legacy.appendingPathComponent("vault/notes"),
            withIntermediateDirectories: true
        )
        let marker = legacy.appendingPathComponent("vault/notes/marker.md")
        try "hello".write(to: marker, atomically: true, encoding: .utf8)

        // First call migrates legacy -> modern.
        VaultLocator.migrateLegacyDirectoryIfNeeded(in: support)
        XCTAssertTrue(fm.fileExists(atPath: modern.path))
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        XCTAssertEqual(
            try String(contentsOf: modern.appendingPathComponent("vault/notes/marker.md")),
            "hello"
        )

        // Second call is a no-op (modern already exists).
        VaultLocator.migrateLegacyDirectoryIfNeeded(in: support)
        XCTAssertTrue(fm.fileExists(atPath: modern.path))
    }

    func testEnsureExistsDoesNotOverwriteUserGitignore() throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let locator = VaultLocator(root: tmp)
        try locator.ensureExists()

        let gitignore = locator.notesDirectory.appendingPathComponent(".gitignore")
        try "user override\n".write(to: gitignore, atomically: true, encoding: .utf8)

        try locator.ensureExists()  // should not clobber the user's edit
        XCTAssertEqual(
            try String(contentsOf: gitignore, encoding: .utf8),
            "user override\n"
        )
    }
}
