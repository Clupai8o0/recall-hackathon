// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

// MARK: - DTOs

public struct MemoryProfileDTO: Content, Sendable {
    public let markdown: String
    public let generatedAt: String?
    public let factCount: Int

    public init(markdown: String, generatedAt: String?, factCount: Int) {
        self.markdown = markdown
        self.generatedAt = generatedAt
        self.factCount = factCount
    }
}

public struct MemoryFactDTO: Content, Sendable {
    public let id: String
    public let text: String
    public let category: String
    public let hitCount: Int
    public let lastSeenAt: String

    public init(id: String, text: String, category: String, hitCount: Int, lastSeenAt: String) {
        self.id = id
        self.text = text
        self.category = category
        self.hitCount = hitCount
        self.lastSeenAt = lastSeenAt
    }
}

public struct MemoryContextDTO: Content, Sendable {
    public let text: String
    public init(text: String) { self.text = text }
}

public struct MemoryRebuildResultDTO: Content, Sendable {
    public let episodesCreated: Int
    public let episodesProcessed: Int
    public let factsExtracted: Int
    public let memoryCount: Int
    public let profileUpdated: Bool

    public init(episodesCreated: Int, episodesProcessed: Int, factsExtracted: Int, memoryCount: Int, profileUpdated: Bool) {
        self.episodesCreated = episodesCreated
        self.episodesProcessed = episodesProcessed
        self.factsExtracted = factsExtracted
        self.memoryCount = memoryCount
        self.profileUpdated = profileUpdated
    }
}

// MARK: - Protocol

public protocol MemoryService: Sendable {
    func getProfile() throws -> MemoryProfileDTO
    func getFacts() throws -> [MemoryFactDTO]
    func getContext() throws -> MemoryContextDTO
    func setContext(_ text: String) throws
    func rebuild() async throws -> MemoryRebuildResultDTO
}

// MARK: - Implementation

/// Default implementation backed by the vault index database.
/// The caller supplies `backendProvider` as a closure so the daemon can
/// inject `TrackerSettings.shared.makeLLMBackend()` without RecallCore
/// needing to know about TrackerSettings.
public final class MemoryServiceImpl: MemoryService {
    private let database: Database
    private let locator: VaultLocator
    private let backendProvider: @Sendable () async -> any LLMBackend

    public init(
        database: Database,
        locator: VaultLocator,
        backendProvider: @escaping @Sendable () async -> any LLMBackend
    ) {
        self.database = database
        self.locator = locator
        self.backendProvider = backendProvider
    }

    public func getProfile() throws -> MemoryProfileDTO {
        let store = MemoryStore(database: database)
        let markdown = (try? store.meta(MemoryStore.metaProfile)) ?? nil ?? ""
        let generatedAt = (try? store.meta(MemoryStore.metaProfileGeneratedAt)) ?? nil
        let facts = (try? store.allMemories()) ?? []
        return MemoryProfileDTO(markdown: markdown, generatedAt: generatedAt, factCount: facts.count)
    }

    public func getFacts() throws -> [MemoryFactDTO] {
        let store = MemoryStore(database: database)
        let memories = (try? store.allMemories()) ?? []
        let fmt = ISO8601DateFormatter.recall
        return memories
            .sorted { $0.hitCount != $1.hitCount ? $0.hitCount > $1.hitCount : $0.lastSeenAt > $1.lastSeenAt }
            .map { m in
                MemoryFactDTO(
                    id: m.id,
                    text: m.text,
                    category: m.category.rawValue,
                    hitCount: m.hitCount,
                    lastSeenAt: fmt.string(from: m.lastSeenAt)
                )
            }
    }

    public func getContext() throws -> MemoryContextDTO {
        let store = MemoryStore(database: database)
        let text = (try? store.meta(MemoryStore.metaCustomContext)) ?? nil ?? ""
        return MemoryContextDTO(text: text)
    }

    public func setContext(_ text: String) throws {
        let store = MemoryStore(database: database)
        try store.setMeta(MemoryStore.metaCustomContext, text)
    }

    public func rebuild() async throws -> MemoryRebuildResultDTO {
        let backend = await backendProvider()
        let engine = try MemoryEngine.makeDefault(backend: backend)
        let result = try await engine.run(window: 3 * 24 * 3600)
        return MemoryRebuildResultDTO(
            episodesCreated: result.episodesCreated,
            episodesProcessed: result.episodesProcessed,
            factsExtracted: result.factsExtracted,
            memoryCount: result.memoryCount,
            profileUpdated: result.profileUpdated
        )
    }
}
