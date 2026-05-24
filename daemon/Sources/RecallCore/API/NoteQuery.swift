// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SQLite3

/// Read-side facade over `notes` + `notes_fts`. Sits between the route
/// handlers and the raw SQLite queries; tests target this rather than
/// the routes so the API surface can change without re-fixturing.
public struct NoteQueryService: Sendable {
    public struct NoteSummary: Sendable, Codable {
        public let id: String
        public let ts: String
        public let kind: String
        public let path: String
        public let title: String?
        public let appBundle: String?
        public let windowTitle: String?
        public let displayID: Int?
        public let durationMs: Int?
        public let significance: Double?
        public let extractor: String?
    }

    public let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func count() throws -> Int64 {
        try database.queryFirstInt("SELECT COUNT(*) FROM notes") ?? 0
    }

    /// List notes ordered by timestamp DESC, with cursor + limit pagination.
    public func list(
        since: Date? = nil,
        until: Date? = nil,
        kind: String? = nil,
        app: String? = nil,
        limit: Int = 50,
        cursor: String? = nil
    ) throws -> [NoteSummary] {
        var sql = """
            SELECT id, ts, kind, path, title, app_bundle, window_title,
                   display_id, duration_ms, significance, extractor
            FROM notes
            WHERE 1=1
            """
        var params: [SQLValue] = []
        if let since {
            sql += " AND ts >= ?"
            params.append(.text(ISO8601DateFormatter.recall.string(from: since)))
        }
        if let until {
            sql += " AND ts <= ?"
            params.append(.text(ISO8601DateFormatter.recall.string(from: until)))
        }
        if let kind {
            sql += " AND kind = ?"
            params.append(.text(kind))
        }
        if let app {
            sql += " AND app_bundle = ?"
            params.append(.text(app))
        }
        if let cursor {
            // cursor is the ts of the last seen note; we want strictly older.
            sql += " AND ts < ?"
            params.append(.text(cursor))
        }
        sql += " ORDER BY ts DESC LIMIT ?"
        params.append(.integer(Int64(min(max(limit, 1), 500))))
        return try queryRows(sql: sql, params: params)
    }

    public func find(id: String) throws -> NoteSummary? {
        try queryRows(
            sql: """
                SELECT id, ts, kind, path, title, app_bundle, window_title,
                       display_id, duration_ms, significance, extractor
                FROM notes WHERE id = ?
                """,
            params: [.text(id)]
        )
        .first
    }

    /// FTS5 search over title + body. Returns matching summaries, ranked by
    /// FTS5's bm25.
    public func search(query: String, limit: Int = 50) throws -> [NoteSummary] {
        try queryRows(
            sql: """
                SELECT n.id, n.ts, n.kind, n.path, n.title, n.app_bundle,
                       n.window_title, n.display_id, n.duration_ms,
                       n.significance, n.extractor
                FROM notes_fts f
                JOIN notes n ON n.id = f.note_id
                WHERE notes_fts MATCH ?
                ORDER BY bm25(notes_fts)
                LIMIT ?
                """,
            params: [
                .text(query),
                .integer(Int64(min(max(limit, 1), 500))),
            ]
        )
    }

    private func queryRows(sql: String, params: [SQLValue]) throws -> [NoteSummary] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database.handlePointer, sql, -1, &statement, nil) == SQLITE_OK,
            let stmt = statement
        else {
            throw DatabaseError.prepare(
                message: String(cString: sqlite3_errmsg(database.handlePointer)),
                sql: sql
            )
        }
        defer { sqlite3_finalize(stmt) }

        try Database.bind(params, to: stmt)

        var rows: [NoteSummary] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(
                NoteSummary(
                    id: textColumn(stmt, 0),
                    ts: textColumn(stmt, 1),
                    kind: textColumn(stmt, 2),
                    path: textColumn(stmt, 3),
                    title: optionalText(stmt, 4),
                    appBundle: optionalText(stmt, 5),
                    windowTitle: optionalText(stmt, 6),
                    displayID: optionalInt(stmt, 7),
                    durationMs: optionalInt(stmt, 8),
                    significance: optionalReal(stmt, 9),
                    extractor: optionalText(stmt, 10)
                )
            )
        }
        return rows
    }

    private func textColumn(_ stmt: OpaquePointer, _ index: Int32) -> String {
        guard let cstr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: cstr)
    }

    private func optionalText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        guard let cstr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: cstr)
    }

    private func optionalInt(_ stmt: OpaquePointer, _ index: Int32) -> Int? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return Int(sqlite3_column_int64(stmt, index))
    }

    private func optionalReal(_ stmt: OpaquePointer, _ index: Int32) -> Double? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL else { return nil }
        return sqlite3_column_double(stmt, index)
    }
}
