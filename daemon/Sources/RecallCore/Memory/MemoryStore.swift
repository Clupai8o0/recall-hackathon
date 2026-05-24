// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SQLite3

/// Coarse taxonomy for a consolidated memory. Mirrors mem0's capture
/// categories, narrowed to what a screen-activity stream actually reveals.
public enum MemoryCategory: String, Sendable, CaseIterable, Codable {
    case professional   // role, work habits, career goals
    case project        // a recurring codebase / initiative the user works on
    case tool           // languages, frameworks, apps the user relies on
    case habit          // time-of-day / cadence patterns
    case preference     // stated likes/dislikes, working style
    case person         // recurring collaborators (qualified, e.g. "teammate Sam")
    case misc

    public init(lenient raw: String?) {
        self = raw.flatMap { MemoryCategory(rawValue: $0.lowercased()) } ?? .misc
    }
}

/// A time/app-bounded bucket of captures — the ground-truth episode that
/// fact extraction reasons over.
public struct MemoryEpisode: Sendable, Equatable {
    public let id: String
    public let startedAt: Date
    public let endedAt: Date
    public let appBundle: String?
    public let text: String
    public let captureCount: Int
    public let processedAt: Date?

    public init(
        id: String,
        startedAt: Date,
        endedAt: Date,
        appBundle: String?,
        text: String,
        captureCount: Int,
        processedAt: Date? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.appBundle = appBundle
        self.text = text
        self.captureCount = captureCount
        self.processedAt = processedAt
    }
}

/// One consolidated, durable fact about the user.
public struct MemoryRecord: Sendable, Equatable {
    public let id: String
    public var text: String
    public var category: MemoryCategory
    public var embedding: [Double]?
    public let createdAt: Date
    public var updatedAt: Date
    public var lastSeenAt: Date
    public var hitCount: Int
    public var sourceEpisodeIDs: [String]

    public init(
        id: String,
        text: String,
        category: MemoryCategory,
        embedding: [Double]? = nil,
        createdAt: Date,
        updatedAt: Date,
        lastSeenAt: Date,
        hitCount: Int,
        sourceEpisodeIDs: [String]
    ) {
        self.id = id
        self.text = text
        self.category = category
        self.embedding = embedding
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastSeenAt = lastSeenAt
        self.hitCount = hitCount
        self.sourceEpisodeIDs = sourceEpisodeIDs
    }
}

/// Persistence + similarity search for the memory layer. Sits over the same
/// index database the notes index uses; the `0003_memory` migration creates
/// the tables. Read/write helpers mirror `NoteQueryService`'s style.
public struct MemoryStore: Sendable {
    public let database: Database

    public init(database: Database) {
        self.database = database
    }

    // MARK: - Episodes

    public func insertEpisode(_ episode: MemoryEpisode) throws {
        try database.execute(
            """
            INSERT OR REPLACE INTO memory_episodes
                (id, started_at, ended_at, app_bundle, text, capture_count, processed_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .text(episode.id),
                .text(iso(episode.startedAt)),
                .text(iso(episode.endedAt)),
                episode.appBundle.map(SQLValue.text) ?? .null,
                .text(episode.text),
                .integer(Int64(episode.captureCount)),
                episode.processedAt.map { .text(iso($0)) } ?? .null,
            ]
        )
    }

    /// True if an episode already covers (or starts within) this instant —
    /// lets the engine avoid re-bucketing the same window on every refresh.
    public func episodeExists(startedAt: Date) throws -> Bool {
        (try database.queryFirstInt(
            "SELECT COUNT(*) FROM memory_episodes WHERE started_at = ?",
            [.text(iso(startedAt))]
        ) ?? 0) > 0
    }

    public func latestEpisodeEnd() throws -> Date? {
        guard let raw = try database.queryFirstText(
            "SELECT ended_at FROM memory_episodes ORDER BY ended_at DESC LIMIT 1"
        ) else { return nil }
        return ISO8601DateFormatter.recall.date(from: raw)
    }

    public func pendingEpisodes(limit: Int = 50) throws -> [MemoryEpisode] {
        try queryEpisodes(
            sql: """
                SELECT id, started_at, ended_at, app_bundle, text, capture_count, processed_at
                FROM memory_episodes WHERE processed_at IS NULL
                ORDER BY started_at ASC LIMIT ?
                """,
            params: [.integer(Int64(limit))]
        )
    }

    public func markEpisodeProcessed(_ id: String, at date: Date = .now) throws {
        try database.execute(
            "UPDATE memory_episodes SET processed_at = ? WHERE id = ?",
            [.text(iso(date)), .text(id)]
        )
    }

    // MARK: - Memories

    public func allMemories() throws -> [MemoryRecord] {
        try queryMemories(
            sql: """
                SELECT id, text, category, embedding, created_at, updated_at,
                       last_seen_at, hit_count, source_episode_ids
                FROM memories ORDER BY last_seen_at DESC
                """,
            params: []
        )
    }

    public func memoryCount() throws -> Int {
        Int(try database.queryFirstInt("SELECT COUNT(*) FROM memories") ?? 0)
    }

    public func insertMemory(_ memory: MemoryRecord) throws {
        try database.execute(
            """
            INSERT OR REPLACE INTO memories
                (id, text, category, embedding, created_at, updated_at,
                 last_seen_at, hit_count, source_episode_ids)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                .text(memory.id),
                .text(memory.text),
                .text(memory.category.rawValue),
                memory.embedding.map { .blob(Self.encode($0)) } ?? .null,
                .text(iso(memory.createdAt)),
                .text(iso(memory.updatedAt)),
                .text(iso(memory.lastSeenAt)),
                .integer(Int64(memory.hitCount)),
                .text(memory.sourceEpisodeIDs.joined(separator: ",")),
            ]
        )
    }

    public func deleteMemory(id: String) throws {
        try database.execute("DELETE FROM memories WHERE id = ?", [.text(id)])
    }

    /// Rank existing memories against a query vector / text and return the
    /// closest `limit`. Uses cosine over embeddings when both sides have one,
    /// otherwise falls back to token-overlap so the engine still works without
    /// a sentence-embedding model installed.
    public func candidates(
        forVector vector: [Double]?,
        text: String,
        limit: Int = 6
    ) throws -> [(memory: MemoryRecord, score: Double)] {
        let all = try allMemories()
        let scored = all.map { memory -> (MemoryRecord, Double) in
            if let vector, let other = memory.embedding,
                let cos = Self.cosine(vector, other) {
                return (memory, cos)
            }
            return (memory, Self.tokenOverlap(text, memory.text))
        }
        return scored
            .sorted { $0.1 > $1.1 }
            .prefix(limit)
            .map { (memory: $0.0, score: $0.1) }
    }

    // MARK: - Meta (custom profile context + generated profile)

    public func meta(_ key: String) throws -> String? {
        try database.queryFirstText(
            "SELECT value FROM memory_meta WHERE key = ?",
            [.text(key)]
        )
    }

    public func setMeta(_ key: String, _ value: String) throws {
        try database.execute(
            "INSERT OR REPLACE INTO memory_meta (key, value) VALUES (?, ?)",
            [.text(key), .text(value)]
        )
    }

    public static let metaCustomContext = "custom_context"
    public static let metaProfile = "profile_markdown"
    public static let metaProfileGeneratedAt = "profile_generated_at"

    // MARK: - Embedding (de)serialization

    /// Pack a `[Double]` vector into a little-endian Float64 blob.
    static func encode(_ vector: [Double]) -> Data {
        var data = Data(capacity: vector.count * 8)
        for value in vector {
            var bits = value.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
        }
        return data
    }

    static func decode(_ data: Data) -> [Double] {
        let count = data.count / 8
        var out = [Double]()
        out.reserveCapacity(count)
        for i in 0..<count {
            let start = i * 8
            var bits: UInt64 = 0
            for b in 0..<8 {
                bits |= UInt64(data[data.startIndex + start + b]) << (8 * b)
            }
            out.append(Double(bitPattern: UInt64(littleEndian: bits)))
        }
        return out
    }

    static func cosine(_ a: [Double], _ b: [Double]) -> Double? {
        guard a.count == b.count, !a.isEmpty else { return nil }
        let dot = zip(a, b).reduce(0.0) { $0 + $1.0 * $1.1 }
        let magA = a.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
        let magB = b.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
        guard magA > 0, magB > 0 else { return nil }
        return dot / (magA * magB)
    }

    /// Jaccard-ish token overlap, lowercased, on word boundaries. Cheap
    /// fallback when embeddings are unavailable.
    static func tokenOverlap(_ a: String, _ b: String) -> Double {
        let ta = tokens(a)
        let tb = tokens(b)
        guard !ta.isEmpty, !tb.isEmpty else { return 0 }
        let inter = ta.intersection(tb).count
        let union = ta.union(tb).count
        return union == 0 ? 0 : Double(inter) / Double(union)
    }

    private static func tokens(_ s: String) -> Set<String> {
        Set(
            s.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { $0.count > 2 }
        )
    }

    // MARK: - Row readers

    private func iso(_ date: Date) -> String { ISO8601DateFormatter.recall.string(from: date) }

    private func queryEpisodes(sql: String, params: [SQLValue]) throws -> [MemoryEpisode] {
        try withStatement(sql: sql, params: params) { stmt in
            var rows: [MemoryEpisode] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                rows.append(
                    MemoryEpisode(
                        id: text(stmt, 0),
                        startedAt: date(stmt, 1),
                        endedAt: date(stmt, 2),
                        appBundle: optText(stmt, 3),
                        text: text(stmt, 4),
                        captureCount: Int(sqlite3_column_int64(stmt, 5)),
                        processedAt: optDate(stmt, 6)
                    )
                )
            }
            return rows
        }
    }

    private func queryMemories(sql: String, params: [SQLValue]) throws -> [MemoryRecord] {
        try withStatement(sql: sql, params: params) { stmt in
            var rows: [MemoryRecord] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                let embedding: [Double]?
                if sqlite3_column_type(stmt, 3) != SQLITE_NULL,
                    let bytes = sqlite3_column_blob(stmt, 3) {
                    let len = Int(sqlite3_column_bytes(stmt, 3))
                    embedding = Self.decode(Data(bytes: bytes, count: len))
                } else {
                    embedding = nil
                }
                let sources = optText(stmt, 8)?
                    .split(separator: ",").map(String.init) ?? []
                rows.append(
                    MemoryRecord(
                        id: text(stmt, 0),
                        text: text(stmt, 1),
                        category: MemoryCategory(lenient: optText(stmt, 2)),
                        embedding: embedding,
                        createdAt: date(stmt, 4),
                        updatedAt: date(stmt, 5),
                        lastSeenAt: date(stmt, 6),
                        hitCount: Int(sqlite3_column_int64(stmt, 7)),
                        sourceEpisodeIDs: sources
                    )
                )
            }
            return rows
        }
    }

    private func withStatement<T>(
        sql: String,
        params: [SQLValue],
        _ body: (OpaquePointer) throws -> T
    ) throws -> T {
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
        return try body(stmt)
    }

    private func text(_ stmt: OpaquePointer, _ i: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, i) else { return "" }
        return String(cString: c)
    }

    private func optText(_ stmt: OpaquePointer, _ i: Int32) -> String? {
        guard sqlite3_column_type(stmt, i) != SQLITE_NULL,
            let c = sqlite3_column_text(stmt, i) else { return nil }
        return String(cString: c)
    }

    private func date(_ stmt: OpaquePointer, _ i: Int32) -> Date {
        ISO8601DateFormatter.recall.date(from: text(stmt, i)) ?? Date(timeIntervalSince1970: 0)
    }

    private func optDate(_ stmt: OpaquePointer, _ i: Int32) -> Date? {
        guard let raw = optText(stmt, i) else { return nil }
        return ISO8601DateFormatter.recall.date(from: raw)
    }
}
