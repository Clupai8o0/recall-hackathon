// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Yams

public enum MarkdownDocumentError: Error, CustomStringConvertible {
    case missingFrontmatter
    case unterminatedFrontmatter
    case yamlParse(Error)

    public var description: String {
        switch self {
        case .missingFrontmatter:
            return "markdown document is missing the leading '---' frontmatter delimiter"
        case .unterminatedFrontmatter:
            return "markdown document has '---' frontmatter that is never closed"
        case .yamlParse(let error):
            return "yaml parsing failure inside frontmatter: \(error)"
        }
    }
}

/// Parsed view of a `.md` file we wrote ourselves. Used by the reindexer to
/// rebuild `notes` + `notes_fts` from disk and by `recallctl notes show`.
public struct MarkdownDocument: Sendable {
    public let frontmatter: [String: Any]
    public let body: String

    public static func parse(_ content: String) throws -> MarkdownDocument {
        guard content.hasPrefix("---\n") else {
            throw MarkdownDocumentError.missingFrontmatter
        }
        let afterFirstFence = content.dropFirst("---\n".count)
        guard let endRange = afterFirstFence.range(of: "\n---\n") else {
            throw MarkdownDocumentError.unterminatedFrontmatter
        }
        let yamlString = String(afterFirstFence[..<endRange.lowerBound])
        let body = String(afterFirstFence[endRange.upperBound...])
        do {
            let parsed = try Yams.load(yaml: yamlString) as? [String: Any] ?? [:]
            return MarkdownDocument(frontmatter: parsed, body: body)
        } catch {
            throw MarkdownDocumentError.yamlParse(error)
        }
    }

    /// Rebuild a `RenderedNote` from a parsed document. Returns nil if the
    /// frontmatter is missing the load-bearing fields (`id`, `ts`).
    public func asRenderedNote() -> RenderedNote? {
        guard let id = frontmatter["id"] as? String else { return nil }
        let timestamp: Date
        if let date = frontmatter["ts"] as? Date {
            timestamp = date
        } else if let tsString = frontmatter["ts"] as? String,
            let parsed = ISO8601DateFormatter.recall.date(from: tsString)
                ?? ISO8601DateFormatter().date(from: tsString)
        {
            timestamp = parsed
        } else {
            return nil
        }
        let kindString = (frontmatter["kind"] as? String) ?? "screen"
        let kind = RenderedNote.Kind(rawValue: kindString) ?? .screen
        let displayID: UInt32?
        if let intValue = frontmatter["display"] as? Int {
            displayID = UInt32(exactly: intValue)
        } else {
            displayID = nil
        }
        let significance: Double?
        if let d = frontmatter["significance"] as? Double {
            significance = d
        } else if let i = frontmatter["significance"] as? Int {
            significance = Double(i)
        } else {
            significance = nil
        }
        return RenderedNote(
            id: id,
            timestamp: timestamp,
            kind: kind,
            title: frontmatter["title"] as? String,
            body: body,
            appBundle: frontmatter["app"] as? String,
            windowTitle: frontmatter["window"] as? String,
            displayID: displayID,
            durationMs: frontmatter["duration_ms"] as? Int,
            significance: significance,
            extractor: frontmatter["extractor"] as? String
        )
    }
}
