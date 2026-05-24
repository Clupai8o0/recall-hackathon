// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Logging

/// Orchestrates the long-term memory pipeline end to end:
///
///   1. ingest — bucket recent screen notes into time/app-bounded episodes,
///   2. process — extract durable facts per episode and consolidate them
///      (ADD/UPDATE/DELETE/NONE) into the `memories` table,
///   3. profile — roll the consolidated memories (plus the user's own context)
///      into `USER_PROFILE.md`.
///
/// Stateful and not `Sendable` (it owns a non-Sendable embedder); callers run
/// it inside a detached task off the main actor.
public final class MemoryEngine {
    public struct RunResult: Sendable, Equatable {
        public var episodesCreated: Int = 0
        public var episodesProcessed: Int = 0
        public var factsExtracted: Int = 0
        public var memoryCount: Int = 0
        public var profileUpdated: Bool = false
    }

    private let database: Database
    private let locator: VaultLocator
    private let model: String
    private let log: Logger

    public let store: MemoryStore
    private let embedder: MemoryEmbedder
    private let extractor: MemoryExtractor
    private let consolidator: MemoryConsolidator
    private let composer: ProfileComposer
    private let notes: NoteQueryService

    /// Gap that ends an episode, and the longest a single episode may run.
    private let maxGap: TimeInterval = 8 * 60
    private let maxDuration: TimeInterval = 30 * 60

    public init(
        database: Database,
        locator: VaultLocator = VaultLocator(),
        backend: any LLMBackend,
        embedder: MemoryEmbedder = MemoryEmbedder(),
        log: Logger = Logger(label: "dev.recall.memory")
    ) {
        self.database = database
        self.locator = locator
        self.model = backend.displayName
        self.log = log
        self.embedder = embedder
        self.store = MemoryStore(database: database)
        self.extractor = MemoryExtractor(backend: backend)
        self.consolidator = MemoryConsolidator(store: store, embedder: embedder, backend: backend)
        self.composer = ProfileComposer(backend: backend)
        self.notes = NoteQueryService(database: database)
    }

    /// Open the default index database, run migrations, and build an engine.
    public static func makeDefault(backend: any LLMBackend) throws -> MemoryEngine {
        let locator = VaultLocator()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        return MemoryEngine(database: database, locator: locator, backend: backend)
    }

    // MARK: - Top-level run

    /// Ingest the last `window` seconds of activity, process any pending
    /// episodes, and regenerate the profile if memories changed.
    @discardableResult
    public func run(window: TimeInterval = 24 * 3600) async throws -> RunResult {
        var result = RunResult()
        result.episodesCreated = try ingestRecentNotes(window: window)
        let processed = try await processPending()
        result.episodesProcessed = processed.episodes
        result.factsExtracted = processed.facts
        result.memoryCount = try store.memoryCount()
        let hasProfile = try store.meta(MemoryStore.metaProfile) != nil
        if result.episodesProcessed > 0 || !hasProfile {
            try await regenerateProfile()
            result.profileUpdated = true
        }
        return result
    }

    // MARK: - 1. Ingest

    /// Bucket recent screen notes into episodes. Only ingests notes newer than
    /// the last episode we already created, so repeated runs are cheap.
    @discardableResult
    public func ingestRecentNotes(window: TimeInterval) throws -> Int {
        let windowStart = Date().addingTimeInterval(-window)
        let since = try max(store.latestEpisodeEnd() ?? windowStart, windowStart)
        let summaries = try notes.list(since: since, kind: "screen", limit: 500)
        guard summaries.count >= 2 else { return 0 }

        // NoteQueryService returns DESC; we want chronological for bucketing.
        let rows: [Row] = summaries.reversed().map { note in
            Row(
                timestamp: ISO8601DateFormatter.recall.date(from: note.ts) ?? Date(),
                appBundle: note.appBundle,
                title: note.title,
                excerpt: bodyExcerpt(path: note.path)
            )
        }

        var created = 0
        for bucket in bucketize(rows) {
            guard bucket.count >= 2 else { continue }
            let start = bucket.first!.timestamp
            if try store.episodeExists(startedAt: start) { continue }
            let episode = makeEpisode(from: bucket)
            guard episode.text.count >= 24 else { continue }
            try store.insertEpisode(episode)
            created += 1
        }
        return created
    }

    private struct Row {
        let timestamp: Date
        let appBundle: String?
        let title: String?
        let excerpt: String?
    }

    private func bucketize(_ rows: [Row]) -> [[Row]] {
        var buckets: [[Row]] = []
        var current: [Row] = []
        for row in rows {
            guard let last = current.last else {
                current = [row]
                continue
            }
            let gap = row.timestamp.timeIntervalSince(last.timestamp)
            let span = row.timestamp.timeIntervalSince(current.first!.timestamp)
            let sameApp = row.appBundle == current.first!.appBundle
            if gap <= maxGap, span <= maxDuration, sameApp {
                current.append(row)
            } else {
                buckets.append(current)
                current = [row]
            }
        }
        if !current.isEmpty { buckets.append(current) }
        return buckets
    }

    private func makeEpisode(from bucket: [Row]) -> MemoryEpisode {
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"
        var seen = Set<String>()
        var lines: [String] = []
        for row in bucket {
            let parts = [row.title, row.excerpt].compactMap { $0 }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let text = parts.joined(separator: " — ")
            guard !text.isEmpty, seen.insert(text).inserted else { continue }
            lines.append("[\(timeFmt.string(from: row.timestamp))] \(text)")
        }
        let start = bucket.first!.timestamp
        return MemoryEpisode(
            id: NoteIdentifier.make(prefix: "e", now: start),
            startedAt: start,
            endedAt: bucket.last!.timestamp,
            appBundle: bucket.first!.appBundle,
            text: lines.joined(separator: "\n"),
            captureCount: bucket.count
        )
    }

    private func bodyExcerpt(path: String) -> String? {
        let url = locator.root.appendingPathComponent(path)
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        var lines = raw.components(separatedBy: "\n")
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") {
            lines = Array(lines[(end + 1)...])
        }
        let body = lines
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .joined(separator: " ")
        return body.isEmpty ? nil : String(body.prefix(240))
    }

    // MARK: - 2. Process

    @discardableResult
    public func processPending(maxEpisodes: Int = 24) async throws -> (episodes: Int, facts: Int) {
        let pending = try store.pendingEpisodes(limit: maxEpisodes)
        var episodeCount = 0
        var factCount = 0
        for episode in pending {
            do {
                let facts = try await extractor.extract(episode: episode)
                if !facts.isEmpty {
                    try await consolidator.consolidate(facts: facts, episodeID: episode.id)
                    factCount += facts.count
                }
                try store.markEpisodeProcessed(episode.id)
                episodeCount += 1
            } catch {
                log.info("memory: skipping episode after error", metadata: ["error": "\(error)"])
                // Leave it pending; a later run retries.
            }
        }
        return (episodeCount, factCount)
    }

    // MARK: - 3. Profile

    public func regenerateProfile() async throws {
        let memories = try store.allMemories()
        let custom = try store.meta(MemoryStore.metaCustomContext)
        let markdown = try await composer.compose(memories: memories, customContext: custom)
        guard !markdown.isEmpty else { return }
        try store.setMeta(MemoryStore.metaProfile, markdown)
        try store.setMeta(
            MemoryStore.metaProfileGeneratedAt,
            ISO8601DateFormatter.recall.string(from: Date())
        )
        writeProfileFile(markdown)
    }

    private func writeProfileFile(_ markdown: String) {
        let header = """
            <!-- Generated by Recall. Edits here are overwritten on the next \
            rebuild; set your own context in the Memory view instead. -->

            # User profile

            """
        let url = locator.userProfileURL
        try? (header + markdown + "\n").write(to: url, atomically: true, encoding: .utf8)
    }

    // MARK: - Custom context passthrough

    public func customContext() throws -> String {
        try store.meta(MemoryStore.metaCustomContext) ?? ""
    }

    public func setCustomContext(_ text: String) throws {
        try store.setMeta(MemoryStore.metaCustomContext, text)
    }

    public func profileMarkdown() throws -> String? {
        try store.meta(MemoryStore.metaProfile)
    }
}
