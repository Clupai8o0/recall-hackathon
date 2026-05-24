// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SQLite3

/// Strongly-typed wrapper for the values we bind into prepared statements.
public enum SQLValue {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)
}

public enum DatabaseError: Error, CustomStringConvertible {
    case open(code: Int32, message: String)
    case prepare(message: String, sql: String)
    case step(code: Int32, message: String, sql: String)
    case bind(code: Int32, parameter: Int)
    case exec(code: Int32, message: String, sql: String)

    public var description: String {
        switch self {
        case .open(let code, let message):
            return "sqlite open failed (\(code)): \(message)"
        case .prepare(let message, let sql):
            return "sqlite prepare failed: \(message) — sql: \(sql)"
        case .step(let code, let message, let sql):
            return "sqlite step failed (\(code)): \(message) — sql: \(sql)"
        case .bind(let code, let parameter):
            return "sqlite bind failed (\(code)) for parameter \(parameter)"
        case .exec(let code, let message, let sql):
            return "sqlite exec failed (\(code)): \(message) — sql: \(sql)"
        }
    }
}

/// Thin wrapper around a single connection to the index database. Opens
/// with `SQLITE_OPEN_FULLMUTEX`, so concurrent reads from the API layer
/// and writes from the pipeline are serialized by SQLite.
public final class Database {
    private let handle: OpaquePointer

    /// Lower-level access for facades that prepare statements directly
    /// (e.g. `NoteQueryService`). Stays internal-ish — public so the
    /// facades can live in RecallCore.
    public var handlePointer: OpaquePointer { handle }

    public init(url: URL) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = sqlite3_open_v2(url.path, &db, flags, nil)
        guard result == SQLITE_OK, let opened = db else {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let db { sqlite3_close(db) }
            throw DatabaseError.open(code: result, message: message)
        }
        handle = opened
        try executeScript(
            """
            PRAGMA journal_mode = WAL;
            PRAGMA synchronous = NORMAL;
            PRAGMA foreign_keys = ON;
            """
        )
    }

    deinit {
        sqlite3_close(handle)
    }

    /// Run a multi-statement script. Use for migrations and pragmas.
    public func executeScript(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &error)
        if result != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? "unknown error"
            sqlite3_free(error)
            throw DatabaseError.exec(code: result, message: message, sql: sql)
        }
    }

    /// Run a single prepared statement with bound parameters.
    @discardableResult
    public func execute(_ sql: String, _ params: [SQLValue] = []) throws -> Int32 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
            let stmt = statement
        else {
            throw DatabaseError.prepare(
                message: String(cString: sqlite3_errmsg(handle)),
                sql: sql
            )
        }
        defer { sqlite3_finalize(stmt) }
        try bindAll(params, to: stmt)
        let step = sqlite3_step(stmt)
        if step != SQLITE_DONE, step != SQLITE_ROW {
            throw DatabaseError.step(
                code: step,
                message: String(cString: sqlite3_errmsg(handle)),
                sql: sql
            )
        }
        return step
    }

    /// Returns the first column of the first row, or nil. Sufficient for the
    /// migration "have I applied this?" check; richer reads land later.
    public func queryFirstText(_ sql: String, _ params: [SQLValue] = []) throws -> String? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
            let stmt = statement
        else {
            throw DatabaseError.prepare(
                message: String(cString: sqlite3_errmsg(handle)),
                sql: sql
            )
        }
        defer { sqlite3_finalize(stmt) }
        try bindAll(params, to: stmt)
        let step = sqlite3_step(stmt)
        guard step == SQLITE_ROW else { return nil }
        guard let cstr = sqlite3_column_text(stmt, 0) else { return nil }
        return String(cString: cstr)
    }

    /// Returns the first column of all rows as strings. Used for lightweight
    /// bulk reads (e.g. recent note titles for LM6 continuity context).
    public func queryColumn(_ sql: String, _ params: [SQLValue] = []) throws -> [String] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
            let stmt = statement
        else {
            throw DatabaseError.prepare(
                message: String(cString: sqlite3_errmsg(handle)),
                sql: sql
            )
        }
        defer { sqlite3_finalize(stmt) }
        try bindAll(params, to: stmt)
        var results: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let cstr = sqlite3_column_text(stmt, 0) else { continue }
            results.append(String(cString: cstr))
        }
        return results
    }

    public func queryFirstInt(_ sql: String, _ params: [SQLValue] = []) throws -> Int64? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK,
            let stmt = statement
        else {
            throw DatabaseError.prepare(
                message: String(cString: sqlite3_errmsg(handle)),
                sql: sql
            )
        }
        defer { sqlite3_finalize(stmt) }
        try bindAll(params, to: stmt)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return sqlite3_column_int64(stmt, 0)
    }

    /// SQLite's `SQLITE_TRANSIENT` sentinel — copies the value at bind time.
    /// Defined as `(sqlite3_destructor_type)-1` in the C header.
    private static let transientDestructor = unsafeBitCast(
        OpaquePointer(bitPattern: -1),
        to: sqlite3_destructor_type.self
    )

    /// Static binding for facades that prepare their own statements.
    public static func bind(_ params: [SQLValue], to stmt: OpaquePointer) throws {
        try doBind(params, to: stmt)
    }

    private func bindAll(_ params: [SQLValue], to stmt: OpaquePointer) throws {
        try Self.doBind(params, to: stmt)
    }

    private static func doBind(_ params: [SQLValue], to stmt: OpaquePointer) throws {
        for (zeroIndex, value) in params.enumerated() {
            let position = Int32(zeroIndex + 1)
            let result: Int32
            switch value {
            case .null:
                result = sqlite3_bind_null(stmt, position)
            case .integer(let i):
                result = sqlite3_bind_int64(stmt, position, i)
            case .real(let d):
                result = sqlite3_bind_double(stmt, position, d)
            case .text(let s):
                result = sqlite3_bind_text(stmt, position, s, -1, transientDestructor)
            case .blob(let data):
                result = data.withUnsafeBytes { buf in
                    sqlite3_bind_blob(
                        stmt,
                        position,
                        buf.baseAddress,
                        Int32(buf.count),
                        transientDestructor
                    )
                }
            }
            if result != SQLITE_OK {
                throw DatabaseError.bind(code: result, parameter: zeroIndex + 1)
            }
        }
    }
}
