// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Material representation of a note ready to be rendered to markdown and
/// indexed. The pipeline produces this; `MarkdownRenderer` and `Indexer`
/// consume it. Renderer is a pure function of this struct, so the
/// fixture-driven tests (Phase 2 EX3) can assert byte-equal markdown.
public struct RenderedNote: Sendable, Equatable {
    public enum Kind: String, Sendable {
        case screen
        case voice
    }

    public var id: String
    public var timestamp: Date
    public var kind: Kind
    public var title: String?
    /// Markdown body — does not include frontmatter.
    public var body: String
    public var appBundle: String?
    public var windowTitle: String?
    public var displayID: UInt32?
    public var durationMs: Int?
    /// Score in [0, 1] from the rules engine; nil until Phase 2.
    public var significance: Double?
    /// `'heuristic' | 'llm' | 'heuristic-fallback'`; nil if not set.
    public var extractor: String?
    /// Whisper model used for transcription (voice kind only).
    public var whisperModel: String?
    /// `'pending' | 'completed' | 'failed'` (voice kind only).
    public var transcriptStatus: String?

    public init(
        id: String,
        timestamp: Date,
        kind: Kind,
        title: String? = nil,
        body: String,
        appBundle: String? = nil,
        windowTitle: String? = nil,
        displayID: UInt32? = nil,
        durationMs: Int? = nil,
        significance: Double? = nil,
        extractor: String? = nil,
        whisperModel: String? = nil,
        transcriptStatus: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.kind = kind
        self.title = title
        self.body = body
        self.appBundle = appBundle
        self.windowTitle = windowTitle
        self.displayID = displayID
        self.durationMs = durationMs
        self.significance = significance
        self.extractor = extractor
        self.whisperModel = whisperModel
        self.transcriptStatus = transcriptStatus
    }
}
