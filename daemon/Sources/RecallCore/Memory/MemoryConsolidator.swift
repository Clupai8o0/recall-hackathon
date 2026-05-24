// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Phase 2 of the memory pipeline (mem0's "update memory" step). For each newly
/// extracted fact we find the closest existing memories and let the model decide
/// whether to ADD it, UPDATE an existing one (merge into the richer wording),
/// DELETE a contradicted one, or do NONE (the fact is already known — we just
/// bump its recurrence counters so real projects/habits rise to the top).
public final class MemoryConsolidator {
    public enum Event: String, Sendable {
        case add, update, delete, none
    }

    private let store: MemoryStore
    private let embedder: MemoryEmbedder
    private let backend: any LLMBackend

    public init(store: MemoryStore, embedder: MemoryEmbedder, backend: any LLMBackend) {
        self.store = store
        self.embedder = embedder
        self.backend = backend
    }

    /// Consolidate all facts from one episode in sequence (each can see the
    /// effects of the previous, since `candidates` re-reads the table).
    @discardableResult
    public func consolidate(facts: [ExtractedFact], episodeID: String) async throws -> [Event] {
        var events: [Event] = []
        for fact in facts {
            events.append(try await consolidate(fact: fact, episodeID: episodeID))
        }
        return events
    }

    @discardableResult
    public func consolidate(fact: ExtractedFact, episodeID: String) async throws -> Event {
        let vector = embedder.vector(for: fact.text)
        let candidates = try store.candidates(forVector: vector, text: fact.text, limit: 6)

        // Empty memory (or no meaningful neighbours): nothing to merge against.
        if candidates.isEmpty {
            try addNew(fact: fact, vector: vector, episodeID: episodeID)
            return .add
        }

        let prompt = Self.buildPrompt(fact: fact, candidates: candidates.map(\.memory))
        let text = try await backend.generate(prompt: prompt, json: true)
        let decision = Self.parse(text)

        switch decision.event {
        case .add:
            try addNew(fact: fact, vector: vector, episodeID: episodeID)
        case .update:
            guard let target = candidates.first(where: { $0.memory.id == decision.id })?.memory
                ?? candidates.first?.memory
            else {
                try addNew(fact: fact, vector: vector, episodeID: episodeID)
                return .add
            }
            try update(target, with: decision.text ?? fact.text, fact: fact, episodeID: episodeID)
        case .delete:
            if let id = decision.id, candidates.contains(where: { $0.memory.id == id }) {
                try store.deleteMemory(id: id)
            }
        case .none:
            // Already known: bump recurrence on the closest match.
            if let target = candidates.first?.memory {
                try touch(target, episodeID: episodeID)
            }
        }
        return decision.event
    }

    // MARK: - Mutations

    private func addNew(fact: ExtractedFact, vector: [Double]?, episodeID: String) throws {
        let now = Date()
        try store.insertMemory(
            MemoryRecord(
                id: NoteIdentifier.make(prefix: "m", now: now),
                text: fact.text,
                category: fact.category,
                embedding: vector,
                createdAt: now,
                updatedAt: now,
                lastSeenAt: now,
                hitCount: 1,
                sourceEpisodeIDs: [episodeID]
            )
        )
    }

    private func update(
        _ memory: MemoryRecord,
        with newText: String,
        fact: ExtractedFact,
        episodeID: String
    ) throws {
        var updated = memory
        updated.text = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.embedding = embedder.vector(for: updated.text) ?? memory.embedding
        updated.updatedAt = Date()
        updated.lastSeenAt = Date()
        updated.hitCount = memory.hitCount + 1
        if updated.category == .misc { updated.category = fact.category }
        if !updated.sourceEpisodeIDs.contains(episodeID) {
            updated.sourceEpisodeIDs = Array((updated.sourceEpisodeIDs + [episodeID]).suffix(20))
        }
        try store.insertMemory(updated)
    }

    private func touch(_ memory: MemoryRecord, episodeID: String) throws {
        var updated = memory
        updated.lastSeenAt = Date()
        updated.hitCount = memory.hitCount + 1
        if !updated.sourceEpisodeIDs.contains(episodeID) {
            updated.sourceEpisodeIDs = Array((updated.sourceEpisodeIDs + [episodeID]).suffix(20))
        }
        try store.insertMemory(updated)
    }

    // MARK: - Prompt

    struct Decision: Equatable {
        let event: Event
        let id: String?
        let text: String?
    }

    static func buildPrompt(fact: ExtractedFact, candidates: [MemoryRecord]) -> String {
        var existing = ""
        for memory in candidates {
            existing += "- id=\(memory.id) [\(memory.category.rawValue)] \(memory.text)\n"
        }
        return """
            You are the memory manager for a personal long-term memory system. Decide how a NEW \
            fact relates to the user's EXISTING memories, then return exactly one operation.

            Operations:
            - ADD: the new fact is genuinely new information not covered by any existing memory.
            - UPDATE: the new fact refines, extends, or is a richer version of an existing memory — \
              merge them; return the id of that memory and the merged text (keep all specifics from both).
            - DELETE: the new fact directly contradicts an existing memory (a change of state) — \
              return the id of the now-false memory.
            - NONE: the new fact is already fully captured by an existing memory; nothing to change.

            Reply ONLY with strict JSON, no markdown:
            {"event": "ADD|UPDATE|DELETE|NONE", "id": "<existing memory id, or null>", "text": "<final memory text for ADD/UPDATE, else null>"}

            NEW fact [\(fact.category.rawValue)]: \(fact.text)

            EXISTING memories:
            \(existing.isEmpty ? "(none)" : existing)
            """
    }

    static func parse(_ text: String) -> Decision {
        let object = jsonObject(from: text)
        let eventRaw = (object?["event"] as? String)?.lowercased() ?? "none"
        let event = Event(rawValue: eventRaw) ?? .none
        var id = object?["id"] as? String
        if let unwrapped = id, unwrapped.isEmpty || unwrapped.lowercased() == "null" { id = nil }
        var memText = object?["text"] as? String
        if let unwrapped = memText, unwrapped.isEmpty || unwrapped.lowercased() == "null" { memText = nil }
        return Decision(event: event, id: id, text: memText)
    }

    private static func jsonObject(from text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close
        else { return nil }
        let slice = String(text[open...close])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
