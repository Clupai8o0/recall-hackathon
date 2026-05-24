// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class MemoryStoreTests: XCTestCase {
    private func makeStore() throws -> MemoryStore {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("recall-mem-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let db = try Database(url: dir.appendingPathComponent("test.db"))
        try MigrationRunner(database: db).apply(MigrationRunner.bundled())
        return MemoryStore(database: db)
    }

    private func memory(_ id: String, _ text: String, embedding: [Double]? = nil) -> MemoryRecord {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        return MemoryRecord(
            id: id, text: text, category: .project, embedding: embedding,
            createdAt: now, updatedAt: now, lastSeenAt: now, hitCount: 1, sourceEpisodeIDs: ["e1"]
        )
    }

    func testEmbeddingRoundTrips() {
        let vector = [0.0, 1.5, -2.25, 3.125, 1e-9]
        let decoded = MemoryStore.decode(MemoryStore.encode(vector))
        XCTAssertEqual(decoded, vector)
    }

    func testInsertAndReadMemoryWithEmbedding() throws {
        let store = try makeStore()
        try store.insertMemory(memory("m1", "Builds the Recall macOS app", embedding: [0.1, 0.2, 0.3]))
        let all = try store.allMemories()
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.text, "Builds the Recall macOS app")
        XCTAssertEqual(all.first?.embedding, [0.1, 0.2, 0.3])
        XCTAssertEqual(try store.memoryCount(), 1)
    }

    func testCandidatesRankByVectorCosine() throws {
        let store = try makeStore()
        try store.insertMemory(memory("near", "near", embedding: [1, 0, 0]))
        try store.insertMemory(memory("far", "far", embedding: [0, 1, 0]))
        let ranked = try store.candidates(forVector: [0.9, 0.1, 0], text: "q", limit: 2)
        XCTAssertEqual(ranked.first?.memory.id, "near")
        XCTAssertGreaterThan(ranked[0].score, ranked[1].score)
    }

    func testCandidatesFallBackToTokenOverlapWithoutEmbeddings() throws {
        let store = try makeStore()
        try store.insertMemory(memory("a", "fix auth token refresh logic"))
        try store.insertMemory(memory("b", "write documentation for calendar view"))
        let ranked = try store.candidates(forVector: nil, text: "auth token refresh failing", limit: 2)
        XCTAssertEqual(ranked.first?.memory.id, "a")
    }

    func testEpisodeLifecycle() throws {
        let store = try makeStore()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let episode = MemoryEpisode(
            id: "e1", startedAt: start, endedAt: start.addingTimeInterval(600),
            appBundle: "com.apple.dt.Xcode", text: "editing Pipeline.swift", captureCount: 4
        )
        try store.insertEpisode(episode)
        XCTAssertTrue(try store.episodeExists(startedAt: start))
        XCTAssertEqual(try store.pendingEpisodes().count, 1)
        try store.markEpisodeProcessed("e1")
        XCTAssertEqual(try store.pendingEpisodes().count, 0)
    }

    func testMetaRoundTrips() throws {
        let store = try makeStore()
        XCTAssertNil(try store.meta(MemoryStore.metaCustomContext))
        try store.setMeta(MemoryStore.metaCustomContext, "I build developer tools")
        XCTAssertEqual(try store.meta(MemoryStore.metaCustomContext), "I build developer tools")
        try store.setMeta(MemoryStore.metaCustomContext, "updated")
        XCTAssertEqual(try store.meta(MemoryStore.metaCustomContext), "updated")
    }
}
