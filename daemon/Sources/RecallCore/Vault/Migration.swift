// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// One forward-only schema change. The `id` is the integer prefix on the
/// filename (e.g. `0001_init.sql` → id 1). `name` is the full stem (without
/// extension) — also the unique key in `_migrations`.
public struct Migration: Sendable, Hashable {
    public let id: Int
    public let name: String
    public let sql: String

    public init(id: Int, name: String, sql: String) {
        self.id = id
        self.name = name
        self.sql = sql
    }
}

public enum MigrationError: Error, CustomStringConvertible {
    case malformedFilename(String)
    case ioFailure(URL, Error)
    case noBundledMigrations

    public var description: String {
        switch self {
        case .malformedFilename(let name):
            return "migration filename '\(name)' must start with a numeric id (e.g. '0001_init.sql')"
        case .ioFailure(let url, let error):
            return "failed to read migration at \(url.path): \(error)"
        case .noBundledMigrations:
            return "no migration .sql files found in the RecallCore bundle"
        }
    }
}

/// Applies forward-only migrations against a `Database`. The runner is
/// idempotent: each migration's `name` is recorded in `_migrations` after
/// the SQL succeeds, in the same transaction.
public final class MigrationRunner {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func apply(_ migrations: [Migration]) throws {
        try database.executeScript(
            """
            CREATE TABLE IF NOT EXISTS _migrations (
                id INTEGER PRIMARY KEY,
                name TEXT NOT NULL UNIQUE,
                applied_at TEXT NOT NULL
            );
            """
        )

        let sorted = migrations.sorted { $0.id < $1.id }
        for migration in sorted {
            let already = try database.queryFirstText(
                "SELECT name FROM _migrations WHERE name = ? LIMIT 1",
                [.text(migration.name)]
            )
            guard already == nil else { continue }

            try database.executeScript("BEGIN;")
            do {
                try database.executeScript(migration.sql)
                try database.execute(
                    "INSERT INTO _migrations (id, name, applied_at) VALUES (?, ?, ?)",
                    [
                        .integer(Int64(migration.id)),
                        .text(migration.name),
                        .text(ISO8601DateFormatter.recall.string(from: Date())),
                    ]
                )
                try database.executeScript("COMMIT;")
            } catch {
                try? database.executeScript("ROLLBACK;")
                throw error
            }
        }
    }

    /// Discover migrations bundled into RecallCore as SwiftPM resources.
    /// Files live in `Sources/RecallCore/Migrations/` and are included via
    /// the `.process("Migrations")` resource declaration in `Package.swift`.
    public static func bundled() throws -> [Migration] {
        guard
            let urls = Bundle.module.urls(
                forResourcesWithExtension: "sql",
                subdirectory: nil
            ),
            !urls.isEmpty
        else {
            throw MigrationError.noBundledMigrations
        }

        return try urls.map { url in
            let stem = url.deletingPathExtension().lastPathComponent
            let parts = stem.split(separator: "_", maxSplits: 1)
            guard let firstPart = parts.first, let id = Int(firstPart) else {
                throw MigrationError.malformedFilename(url.lastPathComponent)
            }
            do {
                let sql = try String(contentsOf: url, encoding: .utf8)
                return Migration(id: id, name: stem, sql: sql)
            } catch {
                throw MigrationError.ioFailure(url, error)
            }
        }
        .sorted { $0.id < $1.id }
    }
}

extension ISO8601DateFormatter {
    /// One shared formatter for ISO-8601 with fractional seconds. Created
    /// once because formatters are expensive.
    public static let recall: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
