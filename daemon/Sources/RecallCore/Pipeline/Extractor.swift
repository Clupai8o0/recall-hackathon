// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Read-only context the extractor sees. Mirrors the architecture's
/// "app bundle + window title + last-N note titles" — Phase 2 wires the
/// first two; LLM-extractor (Phase 5, LM6) consumes `recentTitles` for
/// narrative continuity.
public struct ExtractorContext: Sendable {
    public let appBundle: String?
    public let windowTitle: String?
    public let recentTitles: [String]
    /// Short standing summary of who the user is and what they work on,
    /// sourced from the memory layer's `USER_PROFILE.md`. Lets the extractor
    /// disambiguate tasks against the user's known projects.
    public let userProfile: String?

    public init(
        appBundle: String? = nil,
        windowTitle: String? = nil,
        recentTitles: [String] = [],
        userProfile: String? = nil
    ) {
        self.appBundle = appBundle
        self.windowTitle = windowTitle
        self.recentTitles = recentTitles
        self.userProfile = userProfile
    }
}

/// Input given to an extractor: the OCR text + context. The pixel buffer
/// itself is intentionally absent — by the time we reach extraction, OCR
/// has already produced a string and Phase 5 LLM extractors do not get
/// pixels (privacy).
public struct ExtractorInput: Sendable {
    public let ocrText: String
    public let timestamp: Date
    public let context: ExtractorContext

    public init(ocrText: String, timestamp: Date, context: ExtractorContext) {
        self.ocrText = ocrText
        self.timestamp = timestamp
        self.context = context
    }
}

/// Structured output the extractor produces. The renderer turns this into
/// markdown body content; the pipeline injects id/timestamp/metadata.
public struct ExtractedNote: Sendable, Equatable {
    public var title: String?
    /// Markdown body, no frontmatter, no leading `#` heading.
    public var body: String

    public init(title: String? = nil, body: String) {
        self.title = title
        self.body = body
    }
}

/// All extractors share this tiny surface. EX1 (`HeuristicExtractor`),
/// LM3 (`LLMExtractor`), and the Phase-1 `TrivialExtractor` all conform.
public protocol Extractor: Sendable {
    /// Recorded as `extractor:` in the note's frontmatter so users (and
    /// audit tooling) can see which path produced a given note.
    var name: String { get }
    func extract(input: ExtractorInput) async throws -> ExtractedNote
}

/// In-memory lookup used by the pipeline to pick an extractor by name —
/// rules-engine matches yield a name; the registry resolves it. Falls
/// back to a designated fallback if the name is unknown.
public final class ExtractorRegistry {
    public let fallback: Extractor
    private var byName: [String: Extractor] = [:]

    public init(fallback: Extractor) {
        self.fallback = fallback
        register(fallback)
    }

    public func register(_ extractor: Extractor) {
        byName[extractor.name] = extractor
    }

    public func extractor(named name: String) -> Extractor {
        byName[name] ?? fallback
    }
}
