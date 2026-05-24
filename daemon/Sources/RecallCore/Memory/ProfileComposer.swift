// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Rolls the consolidated `memories` table (plus any profile context the user
/// hand-wrote about themselves) into a short, always-current narrative — the
/// `USER_PROFILE.md` "who is this user" block. Regenerated on a cadence rather
/// than per fact, so it stays cheap and coherent.
public struct ProfileComposer: Sendable {
    public let backend: any LLMBackend

    public init(backend: any LLMBackend) {
        self.backend = backend
    }

    /// How many memories (most recurrent first) to feed the roll-up.
    public static let maxMemories = 60

    public func compose(memories: [MemoryRecord], customContext: String?) async throws -> String {
        let prompt = Self.buildPrompt(memories: memories, customContext: customContext)
        let text = try await backend.generate(prompt: prompt, json: false, temperature: 0.2)
        return Self.clean(text)
    }

    static func rank(_ memories: [MemoryRecord]) -> [MemoryRecord] {
        memories
            .sorted {
                $0.hitCount != $1.hitCount
                    ? $0.hitCount > $1.hitCount
                    : $0.lastSeenAt > $1.lastSeenAt
            }
            .prefix(maxMemories)
            .map { $0 }
    }

    static func buildPrompt(memories: [MemoryRecord], customContext: String?) -> String {
        var grouped: [MemoryCategory: [String]] = [:]
        for memory in rank(memories) {
            grouped[memory.category, default: []].append(memory.text)
        }
        var facts = ""
        for category in MemoryCategory.allCases {
            guard let items = grouped[category], !items.isEmpty else { continue }
            facts += "\n[\(category.rawValue)]\n"
            for item in items { facts += "- \(item)\n" }
        }

        let custom = (customContext?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap {
            $0.isEmpty ? nil : $0
        }
        let customBlock = custom.map {
            """

            The user also told us about themselves (treat this as authoritative — \
            prefer it over inferred facts when they conflict):
            \($0)
            """
        } ?? ""

        return """
            You are writing a concise profile of ONE user, for an assistant that will help them \
            with their work. Below are facts inferred from their screen activity, grouped by category, \
            plus anything they told us directly.

            Synthesise — find the narrative across the facts, resolve contradictions in favour of the \
            most recent / most frequent, and cut noise. Do NOT just relist the facts.

            Write GitHub-flavored markdown with these sections (omit a section if you have nothing real \
            for it — never pad):
            ## Who they are
            ## What they're working on
            ## Tools & stack
            ## Habits & working style

            Keep it tight (under ~250 words total). Use plain, specific language. No preamble, no \
            "Based on the data"; start directly with the first heading.
            \(customBlock)

            Inferred facts:
            \(facts.isEmpty ? "(none yet)" : facts)
            """
    }

    /// Strip a stray ```markdown fence or a leaked <think> block.
    static func clean(_ text: String) -> String {
        var out = text
        if let range = out.range(of: "</think>") {
            out = String(out[range.upperBound...])
        }
        out = out.trimmingCharacters(in: .whitespacesAndNewlines)
        if out.hasPrefix("```") {
            let lines = out.components(separatedBy: "\n")
            out = lines.dropFirst().joined(separator: "\n")
            if out.hasSuffix("```") {
                out = String(out.dropLast(3))
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
