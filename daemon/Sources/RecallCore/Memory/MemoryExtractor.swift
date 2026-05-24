// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// A single durable fact pulled out of an episode, before consolidation.
public struct ExtractedFact: Sendable, Equatable {
    public let text: String
    public let category: MemoryCategory

    public init(text: String, category: MemoryCategory) {
        self.text = text
        self.category = category
    }
}

/// Phase 1 of the two-phase memory pipeline (mem0-style): read one episode and
/// extract durable, contextually-rich facts about the *user* — not a summary of
/// what was on screen. The consolidation pass (`MemoryConsolidator`) then merges
/// these against existing memories.
public struct MemoryExtractor: Sendable {
    public let backend: any LLMBackend

    public init(backend: any LLMBackend) {
        self.backend = backend
    }

    /// Cap how much of an episode we send so even a long window fits a small
    /// model's context.
    public static let maxChars = 2000

    public func extract(episode: MemoryEpisode) async throws -> [ExtractedFact] {
        let prompt = Self.buildPrompt(episode: episode)
        let text = try await backend.generate(prompt: prompt, json: true)
        return Self.parse(text)
    }

    // MARK: - Prompt

    public static let promptHeader = """
        You are a personal-context analyst building a long-term memory of ONE user from \
        their screen activity. From the episode below, extract durable FACTS about the user, \
        their work, projects, tools, habits, and collaborators — NOT a description of what is \
        on screen right now.

        Reply ONLY with strict JSON, no markdown, no commentary:
        {"facts": [{"text": "<a single durable fact, contextually rich>", "category": "<one of: professional, project, tool, habit, preference, person, misc>"}]}

        What to capture:
        - professional: role, responsibilities, work habits, goals.
        - project: a specific codebase / product / initiative the user works on (use its real name).
        - tool: languages, frameworks, apps, services the user actually uses.
        - habit: recurring patterns (e.g. "reviews PRs in the morning").
        - preference: stated working style, likes/dislikes.
        - person: a recurring, NAMED collaborator (qualify them, e.g. "teammate Sam").

        Rules (important — the input is noisy OCR):
        - Be specific and contextually rich. Bad: "uses an editor". Good: "uses Xcode to build the Recall macOS app".
        - Preserve proper nouns exactly (project names, file names, app names). Never generalize "Recall" to "an app".
        - NEVER extract generic nouns alone (work, stuff, things, file, window, tab, page) — qualify them or drop them.
        - Qualify bare relational/object terms with their owner: "the Recall vault", not "the vault".
        - Temporally ground anything time-relative against the episode date: write "was debugging OCR on {{date}}", not "yesterday".
        - Only extract what is genuinely about the USER. If the episode is just UI chrome, ads, or unreadable, return {"facts": []}.
        - Do not invent facts. No duplicates within the response.

        Episode date: {{date}}
        App: {{app}}
        Time window: {{window}}
        On-screen text and note titles:
        {{body}}
        """

    public static func buildPrompt(episode: MemoryEpisode) -> String {
        let dateFmt = DateFormatter()
        dateFmt.dateFormat = "EEEE, MMMM d, yyyy"
        let timeFmt = DateFormatter()
        timeFmt.dateFormat = "HH:mm"

        var body = episode.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.count > maxChars { body = String(body.prefix(maxChars)) + "…" }

        let window = "\(timeFmt.string(from: episode.startedAt))–\(timeFmt.string(from: episode.endedAt))"
        return promptHeader
            .replacingOccurrences(of: "{{date}}", with: dateFmt.string(from: episode.startedAt))
            .replacingOccurrences(of: "{{app}}", with: episode.appBundle ?? "unknown")
            .replacingOccurrences(of: "{{window}}", with: window)
            .replacingOccurrences(of: "{{body}}", with: body)
    }

    // MARK: - Parsing (lenient)

    public static func parse(_ text: String) -> [ExtractedFact] {
        guard let object = jsonObject(from: text),
            let raw = object["facts"] as? [[String: Any]]
        else { return [] }
        var facts: [ExtractedFact] = []
        for entry in raw {
            guard let factText = (entry["text"] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !factText.isEmpty
            else { continue }
            facts.append(
                ExtractedFact(
                    text: factText,
                    category: MemoryCategory(lenient: entry["category"] as? String)
                )
            )
        }
        return facts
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
