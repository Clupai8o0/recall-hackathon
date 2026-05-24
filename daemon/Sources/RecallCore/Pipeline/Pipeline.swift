// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import CoreImage
import Foundation
import Logging

/// Phase-2 capture pipeline: dedupe (perceptual hash) → OCR → extract →
/// atomic write → index. Pixel buffers stay in RAM throughout and are
/// released when this method returns. Phase 5 inserts an LLM-extractor
/// branch before write, gated by `instructions.yaml` rules.
public actor Pipeline {
    private let vault: MarkdownVault
    private let indexer: Indexer
    private let database: Database?
    private let ocr: OCRService
    private var extractor: Extractor
    private let rules: RulesEngine?
    private let log: Logger
    private var ringBuffers: [CGDirectDisplayID: PerceptualHashRingBuffer] = [:]
    private let imageContext = CIContext()
    private var onProposal: (@Sendable (String, String) -> Void)?
    /// (title, date) pairs used to suppress duplicate proposals within a 10-min window.
    private var recentProposals: [(title: String, date: Date)] = []

    public init(
        vault: MarkdownVault,
        indexer: Indexer,
        rules: RulesEngine? = nil,
        extractor: Extractor = HeuristicExtractor(),
        ocr: OCRService = OCRService(),
        database: Database? = nil,
        log: Logger = Logger(label: "dev.recall.pipeline")
    ) {
        self.vault = vault
        self.indexer = indexer
        self.database = database
        self.rules = rules
        self.extractor = extractor
        self.ocr = ocr
        self.log = log
    }

    /// Fetch the titles of the last N notes for continuity context (LM6).
    private func recentTitles(limit: Int = 5) -> [String] {
        guard let db = database else { return [] }
        return
            (try? db.queryColumn(
                "SELECT title FROM notes WHERE title IS NOT NULL ORDER BY ts DESC LIMIT ?",
                [.integer(Int64(limit))]
            )) ?? []
    }

    /// The user profile from the memory layer, cached for 10 minutes so we
    /// don't hit the DB every frame. Capped so it never dominates the prompt.
    private var cachedProfile: (text: String?, at: Date)?

    private func currentProfile(limit: Int = 700) -> String? {
        if let cached = cachedProfile, Date().timeIntervalSince(cached.at) < 600 {
            return cached.text
        }
        guard let db = database else { return nil }
        let raw = try? db.queryFirstText(
            "SELECT value FROM memory_meta WHERE key = ?",
            [.text(MemoryStore.metaProfile)]
        )
        let text = raw.map { String($0.prefix(limit)) }
        cachedProfile = (text, Date())
        return text
    }

    public func process(frame: CapturedFrame) async {
        // Stage 0: hard exclusions (rules engine). Drop before any work.
        if let rules,
            !rules.shouldCapture(
                bundleID: frame.frontmostBundleID,
                windowTitle: frame.windowTitle
            )
        {
            return
        }

        // Stage 1: dedupe. Before OCR so we don't pay Vision cost on
        // near-duplicates of frames we just wrote.
        if let hash = PerceptualHash.dHash(
            pixelBuffer: frame.pixelBuffer,
            context: imageContext
        ) {
            let buffer = ringBuffer(for: frame.displayID)
            guard buffer.observeIfNovel(hash) else { return }
        }

        // Stage 2: significance + retention.
        let score =
            rules?.score(
                bundleID: frame.frontmostBundleID,
                windowTitle: frame.windowTitle
            ) ?? 1.0
        let action = rules?.config.retention.decide(score: score) ?? .noteOnly
        guard action != .discard else { return }

        do {
            // Stage 3: OCR. Empty result → skip (no signal).
            let text = try await ocr.recognize(pixelBuffer: frame.pixelBuffer)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }

            // Stage 4: extract. Populate recentTitles for LM6 continuity.
            let extractorContext = ExtractorContext(
                appBundle: frame.frontmostBundleID,
                windowTitle: frame.windowTitle,
                recentTitles: recentTitles(),
                userProfile: currentProfile()
            )
            let extracted = try await extractor.extract(
                input: ExtractorInput(
                    ocrText: text,
                    timestamp: frame.timestamp,
                    context: extractorContext
                )
            )

            // Stage 5: assemble + write + index.
            let note = RenderedNote(
                id: NoteIdentifier.make(prefix: "f", now: frame.timestamp),
                timestamp: frame.timestamp,
                kind: .screen,
                title: extracted.title,
                body: extracted.body,
                appBundle: frame.frontmostBundleID,
                windowTitle: frame.windowTitle,
                displayID: frame.displayID,
                significance: score,
                extractor: extractor.name
            )
            let url = try vault.write(note)
            try indexer.upsert(note: note, relativePath: vault.relativePath(of: url))

            if let handler = onProposal {
                let title = extracted.title
                    ?? frame.windowTitle
                    ?? frame.frontmostBundleID
                    ?? "Screen capture"
                let now = Date()
                let isDuplicate = recentProposals.contains {
                    $0.title == title && now.timeIntervalSince($0.date) < 600
                }
                if !isDuplicate {
                    recentProposals.removeAll { $0.title == title }
                    recentProposals.append((title: title, date: now))
                    let appLine = [frame.frontmostBundleID, frame.windowTitle]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " — ")
                    let details = appLine.isEmpty ? extracted.body : "**\(appLine)**\n\n\(extracted.body)"
                    handler(title, details)
                }
            }
        } catch {
            log.error(
                "pipeline failure",
                metadata: [
                    "display": "\(frame.displayID)",
                    "error": "\(error)",
                ]
            )
        }
    }

    public func setProposalHandler(_ handler: @Sendable @escaping (String, String) -> Void) {
        onProposal = handler
    }

    public func setExtractor(_ extractor: Extractor) {
        self.extractor = extractor
    }

    private func ringBuffer(for displayID: CGDirectDisplayID) -> PerceptualHashRingBuffer {
        if let existing = ringBuffers[displayID] { return existing }
        let new = PerceptualHashRingBuffer()
        ringBuffers[displayID] = new
        return new
    }
}
