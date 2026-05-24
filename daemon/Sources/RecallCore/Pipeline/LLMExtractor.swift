// SPDX-License-Identifier: AGPL-3.0-or-later
import Collections
import Foundation
import Logging

/// HTTP client for a local Ollama instance. The extractor sends a prompt
/// and parses the model's JSON response into an `ExtractedNote`. On any
/// failure (Ollama down, timeout, malformed JSON) the call falls back to
/// `HeuristicExtractor`; the daemon never waits forever for a model.
public actor LLMExtractor: Extractor {
    public nonisolated let name = "llm"

    public struct Config: Sendable {
        public let endpoint: URL
        public let model: String
        public let timeout: TimeInterval
        public let promptTemplate: String

        public static let defaultPromptTemplate = """
            You are a task-tracking assistant watching a developer's screen.
            Identify the specific TASK the user is currently working on — not a summary of what is on screen.

            Reply ONLY with strict JSON, no markdown, no explanation:
            {"title": "<concise task, 3-8 words, verb-first>", "body": "<1-2 sentences: what they are doing and relevant context>"}

            Rules:
            - title must be specific and actionable, e.g. "Fix auth token expiry logic" or "Write unit tests for Pipeline"
            - body must be plain text, no markdown
            - If you cannot identify a clear task, return {"title": null, "body": ""}

            About this user (use to disambiguate against their known projects):
            {{profile}}
            App: {{app}}
            Window: {{window}}
            Recent tasks: {{recent}}
            Screen text:
            {{ocr}}
            """

        public init(
            endpoint: URL = URL(string: "http://127.0.0.1:11434/api/generate")!,
            model: String = "llama3.1:8b-instruct-q4_K_M",
            timeout: TimeInterval = 15.0,
            promptTemplate: String = Config.defaultPromptTemplate
        ) {
            self.endpoint = endpoint
            self.model = model
            self.timeout = timeout
            self.promptTemplate = promptTemplate
        }
    }

    private let config: Config
    private let fallback: Extractor
    private let session: URLSession
    private let log: Logger
    private var cache: OrderedDictionary<String, ExtractedNote> = [:]
    private let cacheCapacity = 1024

    public init(
        config: Config = Config(),
        fallback: Extractor = HeuristicExtractor(),
        session: URLSession = URLSession(configuration: .ephemeral),
        log: Logger = Logger(label: "dev.recall.llm")
    ) {
        self.config = config
        self.fallback = fallback
        self.session = session
        self.log = log
    }

    public func extract(input: ExtractorInput) async throws -> ExtractedNote {
        let cacheKey = Self.cacheKey(promptTemplate: config.promptTemplate, input: input)
        if let cached = cache[cacheKey] {
            // Move to end (most-recently-used).
            cache.removeValue(forKey: cacheKey)
            cache[cacheKey] = cached
            return cached
        }

        do {
            let extracted = try await callOllama(input: input)
            insertCache(key: cacheKey, value: extracted)
            return extracted
        } catch {
            log.info("LLM extractor falling back to heuristic", metadata: ["error": "\(error)"])
            return try await fallback.extract(input: input)
        }
    }

    private func callOllama(input: ExtractorInput) async throws -> ExtractedNote {
        let recentContext =
            input.context.recentTitles.isEmpty
            ? "none"
            : input.context.recentTitles.joined(separator: "; ")
        let profile = input.context.userProfile.flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        } ?? "none"
        let prompt = config.promptTemplate
            .replacingOccurrences(of: "{{profile}}", with: profile)
            .replacingOccurrences(of: "{{app}}", with: input.context.appBundle ?? "")
            .replacingOccurrences(of: "{{window}}", with: input.context.windowTitle ?? "")
            .replacingOccurrences(of: "{{recent}}", with: recentContext)
            .replacingOccurrences(of: "{{ocr}}", with: input.ocrText)

        var payload: [String: Any] = [
            "model": config.model,
            "prompt": prompt,
            "format": "json",
            "stream": false,
        ]
        // Reasoning models (qwen3 etc.) otherwise emit a think phase that
        // collides with format:json and yields an empty `{}`.
        if OllamaClient.isReasoningModel(config.model) {
            payload["think"] = false
        }
        let data = try JSONSerialization.data(withJSONObject: payload)

        var request = URLRequest(url: config.endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = config.timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = data

        let (responseData, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        // Ollama wraps the model output in a `response` field.
        let envelope = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] ?? [:]
        guard let body = envelope["response"] as? String,
            let parsed = body.data(using: .utf8),
            let note = try JSONSerialization.jsonObject(with: parsed) as? [String: Any]
        else {
            throw URLError(.cannotParseResponse)
        }

        return ExtractedNote(
            title: note["title"] as? String,
            body: (note["body"] as? String) ?? input.ocrText
        )
    }

    private func insertCache(key: String, value: ExtractedNote) {
        cache[key] = value
        if cache.count > cacheCapacity {
            // Evict the oldest (front of OrderedDictionary).
            cache.removeFirst()
        }
    }

    private static func cacheKey(promptTemplate: String, input: ExtractorInput) -> String {
        var hasher = Hasher()
        hasher.combine(promptTemplate)
        hasher.combine(input.ocrText)
        hasher.combine(input.context.appBundle ?? "")
        hasher.combine(input.context.windowTitle ?? "")
        hasher.combine(input.context.recentTitles.joined())
        hasher.combine(input.context.userProfile ?? "")
        return String(hasher.finalize())
    }
}
