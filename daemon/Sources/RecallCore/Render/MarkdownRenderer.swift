// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Renders a `RenderedNote` into a complete `.md` document. The frontmatter
/// schema is fixed and validated; the body is freeform but written verbatim.
///
/// This is the **only** place markdown is produced. Tests assert byte-equal
/// output for fixed inputs (Phase 2 EX3) — keep behaviour deterministic.
public struct MarkdownRenderer: Sendable {
    public init() {}

    public func render(_ note: RenderedNote) -> String {
        var lines: [String] = []
        lines.append("---")
        lines.append("id: \(note.id)")
        lines.append("ts: \(ISO8601DateFormatter.recall.string(from: note.timestamp))")
        lines.append("kind: \(note.kind.rawValue)")
        if let title = note.title { lines.append("title: \(yamlScalar(title))") }
        if let app = note.appBundle { lines.append("app: \(yamlScalar(app))") }
        if let wt = note.windowTitle { lines.append("window: \(yamlScalar(wt))") }
        if let display = note.displayID { lines.append("display: \(display)") }
        if let dur = note.durationMs { lines.append("duration_ms: \(dur)") }
        if let sig = note.significance {
            lines.append("significance: \(formatScore(sig))")
        }
        if let extr = note.extractor { lines.append("extractor: \(extr)") }
        if let wm = note.whisperModel { lines.append("whisper_model: \(wm)") }
        if let ts = note.transcriptStatus { lines.append("transcript_status: \(ts)") }
        lines.append("---")
        lines.append("")
        lines.append(note.body.hasSuffix("\n") ? String(note.body.dropLast()) : note.body)
        // Trailing newline so editors that auto-add one don't change diffs.
        return lines.joined(separator: "\n") + "\n"
    }

    /// Slug used in the filename portion. Lowercase, kebab-cased, ≤ 40 chars.
    public func slug(for note: RenderedNote, fallback: String) -> String {
        let source = note.title ?? note.windowTitle ?? fallback
        return Self.kebabSlug(from: source, maxLength: 40)
    }

    static func kebabSlug(from source: String, maxLength: Int) -> String {
        let lower = source.lowercased()
        var chars: [Character] = []
        var prevDash = false
        for ch in lower {
            if ch.isLetter || ch.isNumber {
                chars.append(ch)
                prevDash = false
            } else if ch.isWhitespace || ch == "-" || ch == "_" {
                if !prevDash, !chars.isEmpty {
                    chars.append("-")
                    prevDash = true
                }
            }
            // Drop everything else.
        }
        // Trim trailing dash.
        while chars.last == "-" { chars.removeLast() }
        var slug = String(chars)
        if slug.isEmpty { slug = "untitled" }
        if slug.count > maxLength {
            slug = String(slug.prefix(maxLength))
            while slug.last == "-" { slug.removeLast() }
        }
        return slug
    }

    private func formatScore(_ value: Double) -> String {
        // Clamp + 3 decimals — readable in a YAML diff, no scientific notation.
        let clamped = min(max(value, 0), 1)
        return String(format: "%.3f", clamped)
    }

    private func yamlScalar(_ value: String) -> String {
        // Quote if the value contains characters that would change YAML meaning.
        let needsQuoting =
            value.contains(":")
            || value.contains("\n")
            || value.contains("#")
            || value.contains("'")
            || value.contains("\"")
            || value.first == " "
            || value.last == " "
        if !needsQuoting { return value }
        let escaped =
            value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
