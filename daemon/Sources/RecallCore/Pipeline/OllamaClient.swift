// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// A thin, honest client over Ollama's `/api/generate`. Unlike `LLMExtractor`
/// it does **not** fall back to a heuristic and does **not** cache — it surfaces
/// the model's raw output plus Ollama's own timing counters so callers (the
/// hourly digester and the benchmark) can report tokens/sec and model-side
/// latency without the extractor's masking behaviour.
public struct OllamaClient: Sendable {
    /// Ollama reports every duration in nanoseconds. Counts are token counts.
    public struct Timings: Sendable, Equatable {
        public var totalDurationNs: UInt64?
        public var loadDurationNs: UInt64?
        public var promptEvalCount: Int?
        public var promptEvalDurationNs: UInt64?
        public var evalCount: Int?
        public var evalDurationNs: UInt64?

        public init(
            totalDurationNs: UInt64? = nil,
            loadDurationNs: UInt64? = nil,
            promptEvalCount: Int? = nil,
            promptEvalDurationNs: UInt64? = nil,
            evalCount: Int? = nil,
            evalDurationNs: UInt64? = nil
        ) {
            self.totalDurationNs = totalDurationNs
            self.loadDurationNs = loadDurationNs
            self.promptEvalCount = promptEvalCount
            self.promptEvalDurationNs = promptEvalDurationNs
            self.evalCount = evalCount
            self.evalDurationNs = evalDurationNs
        }

        /// Generation throughput: output tokens ÷ output-eval time.
        public var tokensPerSecond: Double? {
            guard let evalCount, let evalDurationNs, evalDurationNs > 0 else { return nil }
            return Double(evalCount) / (Double(evalDurationNs) / 1_000_000_000)
        }

        /// Model-side wall time Ollama itself measured, in seconds.
        public var totalSeconds: Double? {
            totalDurationNs.map { Double($0) / 1_000_000_000 }
        }

        /// Time spent loading the model into memory (cold-start cost), seconds.
        public var loadSeconds: Double? {
            loadDurationNs.map { Double($0) / 1_000_000_000 }
        }
    }

    public struct Response: Sendable {
        public let text: String
        public let timings: Timings
    }

    public enum Failure: Error, CustomStringConvertible {
        case http(status: Int)
        case emptyResponse
        case transport(String)

        public var description: String {
            switch self {
            case .http(let status): return "ollama returned HTTP \(status)"
            case .emptyResponse: return "ollama returned no `response` field"
            case .transport(let message): return "ollama transport error: \(message)"
            }
        }
    }

    public let endpoint: URL
    private let timeout: TimeInterval

    public init(
        endpoint: URL = URL(string: "http://127.0.0.1:11434/api/generate")!,
        timeout: TimeInterval = 120
    ) {
        self.endpoint = endpoint
        self.timeout = timeout
    }

    /// True for "reasoning" models that emit a `<think>` phase by default
    /// (qwen3, deepseek-r1, qwq, magistral). Their thinking conflicts with
    /// `format: json` — Ollama then returns an empty `{}` — so callers must pass
    /// `think: false` when they need structured output from these models.
    public static func isReasoningModel(_ model: String) -> Bool {
        let m = model.lowercased()
        return m.contains("qwen3") || m.contains("deepseek-r1") || m.contains("qwq")
            || m.contains("magistral") || m.contains(":r1") || m.hasPrefix("r1")
    }

    /// One non-streamed completion. `json` switches Ollama into strict-JSON
    /// mode; `think` toggles a reasoning model's think phase (pass `false`
    /// alongside `json` for qwen3 etc.); `keepAlive` (seconds; `0` unloads after
    /// the call) controls model residency; `options` is passed straight through
    /// (e.g. `temperature`, `seed`).
    public func generate(
        model: String,
        prompt: String,
        json: Bool = false,
        think: Bool? = nil,
        keepAlive: Int? = nil,
        options: [String: Any] = [:]
    ) async throws -> Response {
        var payload: [String: Any] = [
            "model": model,
            "prompt": prompt,
            "stream": false,
        ]
        if json { payload["format"] = "json" }
        if let think { payload["think"] = think }
        if let keepAlive { payload["keep_alive"] = keepAlive }
        if !options.isEmpty { payload["options"] = options }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let session = URLSession(configuration: .ephemeral)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw Failure.transport(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw Failure.transport("non-HTTP response")
        }
        guard http.statusCode == 200 else {
            throw Failure.http(status: http.statusCode)
        }

        let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard let text = envelope["response"] as? String else {
            throw Failure.emptyResponse
        }
        return Response(text: text, timings: Self.timings(from: envelope))
    }

    private static func timings(from envelope: [String: Any]) -> Timings {
        func uint(_ key: String) -> UInt64? { (envelope[key] as? NSNumber)?.uint64Value }
        func int(_ key: String) -> Int? { (envelope[key] as? NSNumber)?.intValue }
        return Timings(
            totalDurationNs: uint("total_duration"),
            loadDurationNs: uint("load_duration"),
            promptEvalCount: int("prompt_eval_count"),
            promptEvalDurationNs: uint("prompt_eval_duration"),
            evalCount: int("eval_count"),
            evalDurationNs: uint("eval_duration")
        )
    }
}
