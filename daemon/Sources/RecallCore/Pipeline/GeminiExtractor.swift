// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Cloud extractor backed by Google's Gemini API (OCR text only — no image).
/// Conforms to the same `Extractor` protocol as `LLMExtractor`, so the pipeline
/// can use it interchangeably. Scrubs secrets at the network boundary via
/// `SecretRedactor` as a last line of defence, even if a caller already
/// redacted. Prefer wrapping it in `RedactingCloudExtractor`, which also keeps
/// secret-bearing frames fully on-device.
public struct GeminiExtractor: Extractor {
    public nonisolated let name = "gemini"

    public let model: String
    public let apiKey: String
    public let promptTemplate: String
    public let timeout: TimeInterval
    private let redactor = SecretRedactor()

    public init(
        model: String = "gemini-2.5-flash-lite",
        apiKey: String,
        promptTemplate: String = LLMExtractor.Config.defaultPromptTemplate,
        timeout: TimeInterval = 30
    ) {
        self.model = model
        self.apiKey = apiKey
        self.promptTemplate = promptTemplate
        self.timeout = timeout
    }

    public func extract(input: ExtractorInput) async throws -> ExtractedNote {
        let recent =
            input.context.recentTitles.isEmpty
            ? "none" : input.context.recentTitles.joined(separator: "; ")
        let profile = input.context.userProfile.flatMap {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0
        } ?? "none"
        let safeOCR = redactor.redact(input.ocrText).clean
        let prompt = promptTemplate
            .replacingOccurrences(of: "{{profile}}", with: profile)
            .replacingOccurrences(of: "{{app}}", with: input.context.appBundle ?? "")
            .replacingOccurrences(of: "{{window}}", with: input.context.windowTitle ?? "")
            .replacingOccurrences(of: "{{recent}}", with: recent)
            .replacingOccurrences(of: "{{ocr}}", with: safeOCR)

        let url = URL(
            string:
                "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent"
        )!
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]],
            "generationConfig": [
                "responseMimeType": "application/json",
                "temperature": 0,
            ],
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
        let note = Self.jsonObject(from: text)
        return ExtractedNote(
            title: note?["title"] as? String,
            body: (note?["body"] as? String) ?? ""
        )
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

    private static func jsonObject(from text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close
        else { return nil }
        guard let data = String(text[open...close]).data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }
}
