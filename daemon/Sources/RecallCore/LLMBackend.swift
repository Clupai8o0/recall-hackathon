// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Minimal abstraction over any text-generation backend (local Ollama or cloud
/// Gemini). Callers pass a prompt and get back raw model text; JSON mode and
/// temperature are the only knobs exposed.
public protocol LLMBackend: Sendable {
    var displayName: String { get }
    func generate(prompt: String, json: Bool, temperature: Double) async throws -> String
}

extension LLMBackend {
    func generate(prompt: String, json: Bool) async throws -> String {
        try await generate(prompt: prompt, json: json, temperature: 0)
    }
}

// MARK: - OllamaBackend

public struct OllamaBackend: LLMBackend {
    public let displayName: String
    private let client: OllamaClient
    private let model: String

    public init(client: OllamaClient = OllamaClient(), model: String) {
        self.client = client
        self.model = model
        self.displayName = model
    }

    public func generate(prompt: String, json: Bool, temperature: Double) async throws -> String {
        let response = try await client.generate(
            model: model,
            prompt: prompt,
            json: json,
            think: OllamaClient.isReasoningModel(model) ? false : nil,
            options: ["temperature": temperature, "seed": 7]
        )
        return response.text
    }
}

// MARK: - GeminiBackend

/// General-purpose text generation via the Gemini REST API. Covers memory
/// extraction, profile composition, and activity digests.
public struct GeminiBackend: LLMBackend {
    public let displayName: String
    private let model: String
    private let apiKey: String
    private let timeout: TimeInterval

    public init(model: String = "gemini-2.5-flash-lite", apiKey: String, timeout: TimeInterval = 60) {
        self.model = model
        self.apiKey = apiKey
        self.displayName = model
        self.timeout = timeout
    }

    public func generate(prompt: String, json: Bool, temperature: Double) async throws -> String {
        let url = URL(
            string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
        )!
        var genConfig: [String: Any] = ["temperature": temperature]
        if json { genConfig["responseMimeType"] = "application/json" }
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": genConfig,
        ]
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let session = URLSession(configuration: .ephemeral)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw Failure.transport("non-HTTP response")
        }
        guard http.statusCode == 200 else {
            let msg = String(data: data, encoding: .utf8) ?? "(no body)"
            throw Failure.http(status: http.statusCode, body: String(msg.prefix(300)))
        }

        let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard
            let candidates = envelope?["candidates"] as? [[String: Any]],
            let content = candidates.first?["content"] as? [String: Any],
            let parts = content["parts"] as? [[String: Any]],
            let text = parts.first?["text"] as? String
        else {
            throw Failure.parse
        }
        return text
    }

    public enum Failure: Error, CustomStringConvertible {
        case transport(String)
        case http(status: Int, body: String)
        case parse

        public var description: String {
            switch self {
            case .transport(let m): return "gemini transport error: \(m)"
            case .http(let status, let body): return "gemini HTTP \(status): \(body)"
            case .parse: return "could not parse gemini response"
            }
        }
    }
}
