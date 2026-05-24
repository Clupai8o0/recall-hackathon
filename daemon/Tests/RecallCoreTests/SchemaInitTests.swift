// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class SchemaInitTests: XCTestCase {
    func testBundledMigrationsApply() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-schema-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let db = try Database(url: dir.appendingPathComponent("test.db"))
        let runner = MigrationRunner(database: db)
        let bundled = try MigrationRunner.bundled()
        XCTAssertFalse(bundled.isEmpty, "expected at least one bundled migration")
        try runner.apply(bundled)

        // notes table exists with the expected columns.
        XCTAssertNotNil(
            try db.queryFirstText("SELECT name FROM sqlite_master WHERE name='notes'")
        )
        // FTS5 virtual table exists.
        XCTAssertNotNil(
            try db.queryFirstText("SELECT name FROM sqlite_master WHERE name='notes_fts'")
        )

        // Insert + FTS smoke test.
        try db.execute(
            """
            INSERT INTO notes (id, ts, kind, path, title)
            VALUES (?, ?, ?, ?, ?)
            """,
            [
                .text("01HW000000000000000000000A"),
                .text("2026-05-10T00:00:00.000Z"),
                .text("screen"),
                .text("notes/2026/05/10/test.md"),
                .text("hello world"),
            ]
        )
        try db.execute(
            "INSERT INTO notes_fts (note_id, title, body) VALUES (?, ?, ?)",
            [
                .text("01HW000000000000000000000A"),
                .text("hello world"),
                .text("the quick brown fox"),
            ]
        )
        let hit = try db.queryFirstText(
            "SELECT note_id FROM notes_fts WHERE notes_fts MATCH ? LIMIT 1",
            [.text("brown")]
        )
        XCTAssertEqual(hit, "01HW000000000000000000000A")
    }
}
