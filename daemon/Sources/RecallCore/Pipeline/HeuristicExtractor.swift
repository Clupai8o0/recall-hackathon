// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Pure-function extractor: same OCR text in → same markdown out. The
/// fixture-driven tests (EX3) assert byte-equal output, so any change to
/// behaviour here must update the fixtures alongside it.
///
/// Pipeline stages, in order:
/// 1. Clean OCR lines (trim, drop very short / pure-symbol noise).
/// 2. Detect URLs, emails, file paths, todos via regex.
/// 3. Derive a title (longest prose-ish line; fall back to window title).
/// 4. Assemble Context / Captured / Links / Files / Todos sections.
public struct HeuristicExtractor: Extractor {
    public let name = "heuristic"

    public init() {}

    public func extract(input: ExtractorInput) async throws -> ExtractedNote {
        let cleaned = Self.cleanLines(from: input.ocrText)
        let urls = Self.findAll(pattern: Self.urlPattern, in: cleaned)
        let emails = Self.findAll(pattern: Self.emailPattern, in: cleaned)
        let paths = Self.findAll(pattern: Self.pathPattern, in: cleaned)
        let todos = Self.findAll(pattern: Self.todoPattern, in: cleaned)

        let title = Self.deriveTitle(cleaned: cleaned, context: input.context)
        let body = Self.assemble(
            context: input.context,
            cleaned: cleaned,
            urls: urls,
            emails: emails,
            paths: paths,
            todos: todos
        )
        return ExtractedNote(title: title, body: body)
    }

    // MARK: - Stages (internal so EX3 fixture tests can target them)

    static func cleanLines(from text: String) -> [String] {
        text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && $0.count > 2 }
    }

    static func deriveTitle(cleaned: [String], context: ExtractorContext) -> String? {
        // Prefer prose-ish lines: length 8..80, no UI separators / paths.
        let candidates =
            cleaned
            .filter { $0.count >= 8 && $0.count <= 80 }
            .filter { !$0.contains("/") && !$0.contains("=") && !$0.contains("|") }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs < rhs  // tie-break alphabetically for determinism
            }
        if let first = candidates.first { return first }
        if let wt = context.windowTitle, !wt.isEmpty { return wt }
        return nil
    }

    static func assemble(
        context: ExtractorContext,
        cleaned: [String],
        urls: [String],
        emails: [String],
        paths: [String],
        todos: [String]
    ) -> String {
        var sections: [(String, String)] = []

        var contextLines: [String] = []
        if let app = context.appBundle { contextLines.append("- app: `\(app)`") }
        if let wt = context.windowTitle, !wt.isEmpty {
            contextLines.append("- window: \(wt)")
        }
        if !contextLines.isEmpty {
            sections.append(("Context", contextLines.joined(separator: "\n")))
        }

        let captured = cleaned.joined(separator: "\n")
        if !captured.isEmpty {
            sections.append(("Captured", captured))
        }

        let links = urls + emails
        if !links.isEmpty {
            sections.append(("Links", links.map { "- \($0)" }.joined(separator: "\n")))
        }

        if !paths.isEmpty {
            sections.append(("Files", paths.map { "- `\($0)`" }.joined(separator: "\n")))
        }

        if !todos.isEmpty {
            sections.append(("Todos", todos.map { "- \($0)" }.joined(separator: "\n")))
        }

        return
            sections
            .map { "## \($0.0)\n\n\($0.1)\n" }
            .joined(separator: "\n")
    }

    // MARK: - Regexes

    static let urlPattern = makeRegex(#"https?://[^\s]+"#)
    static let emailPattern = makeRegex(#"[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}"#)
    static let pathPattern = makeRegex(#"(?:/[\w.-]+){2,}\.\w{1,8}"#)
    static let todoPattern = makeRegex(#"(?i)\bTODO\b[:\s].*"#)

    private static func makeRegex(_ pattern: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: pattern)
    }

    static func findAll(pattern: NSRegularExpression?, in lines: [String]) -> [String] {
        guard let pattern else { return [] }
        var results: [String] = []
        var seen = Set<String>()
        for line in lines {
            let range = NSRange(line.startIndex..., in: line)
            for match in pattern.matches(in: line, range: range) {
                guard let r = Range(match.range, in: line) else { continue }
                let value = String(line[r])
                if seen.insert(value).inserted {
                    results.append(value)
                }
            }
        }
        return results
    }
}
