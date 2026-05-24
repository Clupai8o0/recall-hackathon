// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// One condensed screen capture fed into the hourly digest. The digester only
/// ever sees text (OCR or a note excerpt) — never pixels.
public struct CaptureSummary: Sendable, Equatable {
    public let timestamp: Date
    public let appBundle: String?
    public let windowTitle: String?
    public let text: String

    public init(timestamp: Date, appBundle: String?, windowTitle: String?, text: String) {
        self.timestamp = timestamp
        self.appBundle = appBundle
        self.windowTitle = windowTitle
        self.text = text
    }
}

/// A single work thread the model grouped out of the hour.
public struct ActivityThread: Sendable, Equatable, Codable {
    public let task: String
    public let minutes: Int?
    public let detail: String?

    public init(task: String, minutes: Int?, detail: String?) {
        self.task = task
        self.minutes = minutes
        self.detail = detail
    }
}

/// The model's reasoning over (roughly) the last hour of activity.
public struct HourlyDigest: Sendable, Equatable {
    public let summary: String
    public let threads: [ActivityThread]
    public let focus: String?
    public let nextActions: [String]
    public let model: String
    public let generatedAt: Date
    public let windowStart: Date?
    public let windowEnd: Date?
    public let captureCount: Int

    public init(
        summary: String,
        threads: [ActivityThread],
        focus: String?,
        nextActions: [String],
        model: String,
        generatedAt: Date = .now,
        windowStart: Date?,
        windowEnd: Date?,
        captureCount: Int
    ) {
        self.summary = summary
        self.threads = threads
        self.focus = focus
        self.nextActions = nextActions
        self.model = model
        self.generatedAt = generatedAt
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.captureCount = captureCount
    }
}

/// Reasons over an ordered window of captures and asks a local model to group
/// them into work threads, estimate time, and propose next steps. Reused by
/// the Inbox "last hour" card and by `recallctl bench`.
public struct ActivityDigester: Sendable {
    /// Keep the prompt bounded: cap how many captures and how much text per
    /// capture we send so even a 60-minute, high-significance window fits in a
    /// small model's context.
    public static let maxCaptures = 40
    public static let maxCharsPerCapture = 320

    public let backend: any LLMBackend

    public init(backend: any LLMBackend) {
        self.backend = backend
    }

    public func digest(captures: [CaptureSummary]) async throws -> HourlyDigest {
        let trimmed = Self.sample(captures)
        let prompt = Self.buildPrompt(captures: trimmed)
        let text = try await backend.generate(prompt: prompt, json: true)
        return Self.parse(text, model: backend.displayName, captures: trimmed)
    }

    // MARK: - Prompt (shared with the benchmark)

    public static let promptHeader = """
        You are an activity analyst reviewing a developer's screen-capture log from roughly the past hour. \
        Below are timestamped captures (time, app, window, and extracted on-screen text), in chronological order.

        Reason about continuity: group related captures into work threads, estimate the minutes spent on each, \
        and note context switches. Do NOT simply restate each capture — synthesise what the person was actually doing.

        Reply ONLY with strict JSON, no markdown, no commentary:
        {"summary": "<2-3 sentence narrative of the hour>", \
        "threads": [{"task": "<short task name>", "minutes": <integer>, "detail": "<progress made / what they did>"}], \
        "focus": "<the single dominant thread, or 'fragmented' if attention was split>", \
        "next_actions": ["<concrete next step>"]}

        Captures:
        """

    /// Down-sample to `maxCaptures` evenly across the window (keeping first and
    /// last) so a long hour still reads chronologically without blowing context.
    public static func sample(_ captures: [CaptureSummary]) -> [CaptureSummary] {
        guard captures.count > maxCaptures else { return captures }
        let stride = Double(captures.count - 1) / Double(maxCaptures - 1)
        var picked: [CaptureSummary] = []
        for i in 0..<maxCaptures {
            picked.append(captures[Int((Double(i) * stride).rounded())])
        }
        return picked
    }

    public static func buildPrompt(captures: [CaptureSummary]) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        var lines = promptHeader + "\n"
        for capture in captures {
            let app = capture.appBundle ?? "?"
            let window = capture.windowTitle.map { " — \($0)" } ?? ""
            var text = capture.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.count > maxCharsPerCapture {
                text = String(text.prefix(maxCharsPerCapture)) + "…"
            }
            text = text.replacingOccurrences(of: "\n", with: " ")
            lines += "[\(formatter.string(from: capture.timestamp))] \(app)\(window)\n\(text)\n\n"
        }
        return lines
    }

    // MARK: - Parsing (lenient; shared with the benchmark)

    public static func parse(_ text: String, model: String, captures: [CaptureSummary]) -> HourlyDigest {
        let window = (captures.first?.timestamp, captures.last?.timestamp)
        let object = jsonObject(from: text)

        let summary =
            (object?["summary"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? text.trimmingCharacters(in: .whitespacesAndNewlines)

        var threads: [ActivityThread] = []
        if let rawThreads = object?["threads"] as? [[String: Any]] {
            for raw in rawThreads {
                guard let task = (raw["task"] as? String), !task.isEmpty else { continue }
                threads.append(
                    ActivityThread(
                        task: task,
                        minutes: intValue(raw["minutes"]),
                        detail: (raw["detail"] as? String)
                    )
                )
            }
        }

        let focus = (object?["focus"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let nextActions = (object?["next_actions"] as? [String])?
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []

        return HourlyDigest(
            summary: summary,
            threads: threads,
            focus: focus?.isEmpty == false ? focus : nil,
            nextActions: nextActions,
            model: model,
            windowStart: window.0,
            windowEnd: window.1,
            captureCount: captures.count
        )
    }

    /// Tolerate a leading code fence or stray prose around the JSON body.
    private static func jsonObject(from text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            return object
        }
        guard let open = text.firstIndex(of: "{"), let close = text.lastIndex(of: "}"), open < close
        else { return nil }
        let slice = String(text[open...close])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func intValue(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { return n.intValue }
        if let s = any as? String { return Int(s.filter(\.isNumber)) }
        return nil
    }
}
