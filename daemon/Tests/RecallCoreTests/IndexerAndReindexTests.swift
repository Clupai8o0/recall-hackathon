// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class IndexerAndReindexTests: XCTestCase {
    private struct Setup {
        let locator: VaultLocator
        let database: Database
        let vault: MarkdownVault
        let dir: URL
    }

    private func makeSetup() throws -> Setup {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-idx-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let locator = VaultLocator(root: dir)
        try locator.ensureExists()
        let db = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: db).apply(MigrationRunner.bundled())
        return Setup(
            locator: locator,
            database: db,
            vault: MarkdownVault(locator: locator),
            dir: dir
        )
    }

    func testUpsertRoundTripsThroughFTS() throws {
        let setup = try makeSetup()
        defer { try? FileManager.default.removeItem(at: setup.dir) }

        let note = RenderedNote(
            id: "f_TESTID1",
            timestamp: Date(timeIntervalSince1970: 1_700_000_000),
            kind: .screen,
            title: "deployment plan",
            body: "## Captured\n\nrolling out tomorrow morning"
        )
        let url = try setup.vault.write(note)
        let indexer = Indexer(database: setup.database)
        try indexer.upsert(note: note, relativePath: setup.vault.relativePath(of: url))

        // Title hits.
        XCTAssertEqual(
            try setup.database.queryFirstText(
                "SELECT note_id FROM notes_fts WHERE notes_fts MATCH ? LIMIT 1",
                [.text("deployment")]
            ),
            "f_TESTID1"
        )
        // Body hits.
        XCTAssertEqual(
            try setup.database.queryFirstText(
                "SELECT note_id FROM notes_fts WHERE notes_fts MATCH ? LIMIT 1",
                [.text("rolling")]
            ),
            "f_TESTID1"
        )
    }

    func testReindexRebuildsFromDisk() throws {
        let setup = try makeSetup()
        defer { try? FileManager.default.removeItem(at: setup.dir) }

        let notes = (0..<3).map { i in
            RenderedNote(
                id: "f_BATCH\(i)",
                timestamp: Date(timeIntervalSince1970: 1_700_000_000 + Double(i)),
                kind: .screen,
                title: "title \(i)",
                body: "## Captured\n\nbody-\(i) sentinel"
            )
        }
        let indexer = Indexer(database: setup.database)
        for note in notes {
            let url = try setup.vault.write(note)
            try indexer.upsert(note: note, relativePath: setup.vault.relativePath(of: url))
        }

        // Wipe just the index — the markdown tree is intact.
        try setup.database.executeScript("DELETE FROM notes; DELETE FROM notes_fts;")
        XCTAssertEqual(try setup.database.queryFirstInt("SELECT COUNT(*) FROM notes"), 0)

        let stats = try VaultReindexer(
            locator: setup.locator,
            database: setup.database
        ).rebuild()
        XCTAssertEqual(stats.indexed, 3)
        XCTAssertEqual(stats.skippedMalformed, 0)

        XCTAssertEqual(
            try setup.database.queryFirstInt("SELECT COUNT(*) FROM notes"),
            3
        )
        // FTS still finds bodies after rebuild. Use a phrase query because
        // FTS5 reads `-` as the NOT operator otherwise.
        XCTAssertEqual(
            try setup.database.queryFirstText(
                "SELECT note_id FROM notes_fts WHERE notes_fts MATCH ? ORDER BY note_id LIMIT 1",
                [.text("sentinel")]
            ),
            "f_BATCH0"
        )
    }
}
