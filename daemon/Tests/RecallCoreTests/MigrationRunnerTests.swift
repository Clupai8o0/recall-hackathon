// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class MigrationRunnerTests: XCTestCase {
    private func makeTempDatabase() throws -> (Database, URL) {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-mig-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("test.db")
        return (try Database(url: url), dir)
    }

    func testAppliesMigrationsInIDOrder() throws {
        let (db, dir) = try makeTempDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let runner = MigrationRunner(database: db)

        let m1 = Migration(id: 1, name: "0001_one", sql: "CREATE TABLE a (x INTEGER);")
        let m2 = Migration(id: 2, name: "0002_two", sql: "CREATE TABLE b (y INTEGER);")
        try runner.apply([m2, m1])  // intentionally out of order

        // Both tables exist.
        XCTAssertNotNil(
            try db.queryFirstText("SELECT name FROM sqlite_master WHERE name='a'")
        )
        XCTAssertNotNil(
            try db.queryFirstText("SELECT name FROM sqlite_master WHERE name='b'")
        )
    }

    func testIsIdempotent() throws {
        let (db, dir) = try makeTempDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let runner = MigrationRunner(database: db)

        let m1 = Migration(id: 1, name: "0001_init", sql: "CREATE TABLE a (x INTEGER);")
        try runner.apply([m1])
        try runner.apply([m1])  // re-run; second apply should be a no-op
        let count = try db.queryFirstInt("SELECT COUNT(*) FROM _migrations")
        XCTAssertEqual(count, 1)
    }

    func testFailureRollsBack() throws {
        let (db, dir) = try makeTempDatabase()
        defer { try? FileManager.default.removeItem(at: dir) }
        let runner = MigrationRunner(database: db)

        // Second statement intentionally invalid: 'NOT_A_KEYWORD' is not SQL.
        let bad = Migration(
            id: 1,
            name: "0001_bad",
            sql: "CREATE TABLE good (x INTEGER); NOT_A_KEYWORD;"
        )
        XCTAssertThrowsError(try runner.apply([bad]))
        // Neither table should exist; the failed migration's transaction was rolled back.
        XCTAssertNil(try db.queryFirstText("SELECT name FROM sqlite_master WHERE name='good'"))
        XCTAssertNil(try db.queryFirstText("SELECT name FROM _migrations WHERE name='0001_bad'"))
    }
}
