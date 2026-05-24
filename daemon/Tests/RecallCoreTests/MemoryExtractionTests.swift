// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallCore

final class MemoryExtractionTests: XCTestCase {
    // MARK: - Fact extraction parsing

    func testParsesFactsWithCategories() {
        let json = """
            {"facts": [
              {"text": "Builds the Recall macOS app in Swift", "category": "project"},
              {"text": "Uses Xcode as primary editor", "category": "tool"}
            ]}
            """
        let facts = MemoryExtractor.parse(json)
        XCTAssertEqual(facts.count, 2)
        XCTAssertEqual(facts[0].category, .project)
        XCTAssertEqual(facts[1].category, .tool)
        XCTAssertEqual(facts[0].text, "Builds the Recall macOS app in Swift")
    }

    func testUnknownCategoryFallsBackToMisc() {
        let facts = MemoryExtractor.parse(#"{"facts":[{"text":"x","category":"banana"}]}"#)
        XCTAssertEqual(facts.first?.category, .misc)
    }

    func testEmptyAndMalformedYieldNoFacts() {
        XCTAssertTrue(MemoryExtractor.parse(#"{"facts":[]}"#).isEmpty)
        XCTAssertTrue(MemoryExtractor.parse("not json at all").isEmpty)
        XCTAssertTrue(MemoryExtractor.parse(#"{"facts":[{"category":"tool"}]}"#).isEmpty)
    }

    func testParsesFactsWrappedInProse() {
        let messy = "Here you go:\n```json\n{\"facts\":[{\"text\":\"Reviews PRs in the morning\",\"category\":\"habit\"}]}\n```"
        let facts = MemoryExtractor.parse(messy)
        XCTAssertEqual(facts.first?.category, .habit)
    }

    func testPromptGroundsTemporallyAndKeepsApp() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let episode = MemoryEpisode(
            id: "e1", startedAt: start, endedAt: start.addingTimeInterval(600),
            appBundle: "com.apple.dt.Xcode", text: "Pipeline.swift edits", captureCount: 3
        )
        let prompt = MemoryExtractor.buildPrompt(episode: episode)
        XCTAssertTrue(prompt.contains("com.apple.dt.Xcode"))
        XCTAssertTrue(prompt.contains("Pipeline.swift edits"))
        XCTAssertFalse(prompt.contains("{{date}}"))
        XCTAssertFalse(prompt.contains("{{body}}"))
    }

    // MARK: - Consolidation decision parsing

    func testParsesConsolidationOps() {
        XCTAssertEqual(
            MemoryConsolidator.parse(#"{"event":"ADD","id":null,"text":"new fact"}"#),
            .init(event: .add, id: nil, text: "new fact")
        )
        XCTAssertEqual(
            MemoryConsolidator.parse(#"{"event":"UPDATE","id":"m1","text":"merged"}"#),
            .init(event: .update, id: "m1", text: "merged")
        )
        XCTAssertEqual(
            MemoryConsolidator.parse(#"{"event":"DELETE","id":"m2","text":null}"#),
            .init(event: .delete, id: "m2", text: nil)
        )
        XCTAssertEqual(
            MemoryConsolidator.parse(#"{"event":"NONE","id":"m3"}"#).event, .none
        )
    }

    func testConsolidationDefaultsToNoneOnGarbage() {
        XCTAssertEqual(MemoryConsolidator.parse("garbage").event, .none)
    }

    func testConsolidationPromptListsCandidateIDs() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let candidate = MemoryRecord(
            id: "m1", text: "Builds Recall", category: .project, embedding: nil,
            createdAt: now, updatedAt: now, lastSeenAt: now, hitCount: 1, sourceEpisodeIDs: []
        )
        let prompt = MemoryConsolidator.buildPrompt(
            fact: ExtractedFact(text: "Builds the Recall macOS app", category: .project),
            candidates: [candidate]
        )
        XCTAssertTrue(prompt.contains("id=m1"))
        XCTAssertTrue(prompt.contains("Builds the Recall macOS app"))
    }

    // MARK: - Profile composition

    func testProfilePromptGroupsByCategoryAndRanksByHits() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        func mem(_ id: String, _ text: String, _ cat: MemoryCategory, hits: Int) -> MemoryRecord {
            MemoryRecord(
                id: id, text: text, category: cat, embedding: nil,
                createdAt: now, updatedAt: now, lastSeenAt: now, hitCount: hits, sourceEpisodeIDs: []
            )
        }
        let memories = [
            mem("a", "rare fact", .misc, hits: 1),
            mem("b", "core project Recall", .project, hits: 9),
        ]
        let ranked = ProfileComposer.rank(memories)
        XCTAssertEqual(ranked.first?.id, "b", "highest hit count should rank first")

        let prompt = ProfileComposer.buildPrompt(memories: memories, customContext: "I am a developer")
        XCTAssertTrue(prompt.contains("[project]"))
        XCTAssertTrue(prompt.contains("authoritative"))
        XCTAssertTrue(prompt.contains("I am a developer"))
    }

    func testProfileCleanStripsFenceAndThink() {
        XCTAssertEqual(ProfileComposer.clean("```markdown\n## Hi\nbody\n```"), "## Hi\nbody")
        XCTAssertEqual(ProfileComposer.clean("<think>reasoning</think>\n## Hi"), "## Hi")
    }
}
