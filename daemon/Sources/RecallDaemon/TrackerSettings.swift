// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import RecallCore
import RecallKit

@MainActor
final class TrackerSettings: ObservableObject {
    static let shared = TrackerSettings()

    @Published var defaultStatus: TaskStatus {
        didSet { Self.defaults.set(defaultStatus.rawValue, forKey: Self.keyStatus) }
    }

    @Published var defaultPriority: TaskPriority {
        didSet { Self.defaults.set(defaultPriority.rawValue, forKey: Self.keyPriority) }
    }

    @Published var showCompletedInCounts: Bool {
        didSet { Self.defaults.set(showCompletedInCounts, forKey: Self.keyShowCompleted) }
    }

    @Published var confirmTaskDeletion: Bool {
        didSet { Self.defaults.set(confirmTaskDeletion, forKey: Self.keyConfirmDelete) }
    }

    @Published var cloudModel: String {
        didSet { Self.defaults.set(cloudModel, forKey: Self.keyCloudModel) }
    }

    @Published private(set) var cloudKeyPresent: Bool

    private static let defaults = UserDefaults.standard
    private static let keyStatus = "tracker.defaultStatus"
    private static let keyPriority = "tracker.defaultPriority"
    private static let keyShowCompleted = "tracker.showCompletedInCounts"
    private static let keyConfirmDelete = "tracker.confirmTaskDeletion"
    private static let keyCloudModel = "tracker.cloudModel"

    static let cloudKeyStore = TokenStore(service: "com.recall.cloud", account: "gemini")

    private init() {
        let storedStatus = Self.defaults.string(forKey: Self.keyStatus)
        self.defaultStatus = storedStatus.flatMap(TaskStatus.init(rawValue:)) ?? .todo
        let storedPriority = Self.defaults.object(forKey: Self.keyPriority) as? Int
        self.defaultPriority = storedPriority.flatMap(TaskPriority.init(rawValue:)) ?? .none
        self.showCompletedInCounts = Self.defaults.object(forKey: Self.keyShowCompleted) as? Bool ?? true
        self.confirmTaskDeletion = Self.defaults.object(forKey: Self.keyConfirmDelete) as? Bool ?? false
        self.cloudModel = Self.defaults.string(forKey: Self.keyCloudModel) ?? "gemini-2.5-flash-lite"
        self.cloudKeyPresent = Self.hasCloudKey()
    }

    func cloudKey() -> String? {
        resolveCloudKey()
    }

    func setCloudKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        try? Self.cloudKeyStore.set(trimmed)
        cloudKeyPresent = true
    }

    func clearCloudKey() {
        try? Self.cloudKeyStore.delete()
        cloudKeyPresent = false
    }

    func makeLLMBackend() -> any LLMBackend {
        if let key = cloudKey() {
            return GeminiBackend(model: cloudModel, apiKey: key)
        }
        return HeuristicBackend()
    }

    private func resolveCloudKey() -> String? {
        Self.hasCloudKeyValue()
    }

    private static func hasCloudKey() -> Bool {
        hasCloudKeyValue() != nil
    }

    private static func hasCloudKeyValue() -> String? {
        if let key = try? cloudKeyStore.get(), !key.isEmpty { return key }
        if let env = ProcessInfo.processInfo.environment["GEMINI_API_KEY"], !env.isEmpty { return env }
        if let env = ProcessInfo.processInfo.environment["GOOGLE_API_KEY"], !env.isEmpty { return env }
        return nil
    }
}

/// Fallback when no Gemini key is configured — returns empty text for memory ops.
struct HeuristicBackend: LLMBackend {
    let displayName = "heuristic"

    func generate(prompt: String, json: Bool, temperature: Double) async throws -> String { "" }
}
