// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import NaturalLanguage

/// Wraps Apple's on-device `NLEmbedding` sentence model so the memory layer
/// can vector-search facts without pulling a separate embedding model into
/// Ollama. Returns `nil` when the OS model is unavailable (older locales,
/// CI) — callers fall back to lexical overlap, so this is best-effort.
public final class MemoryEmbedder {
    private var model: NLEmbedding?
    private var loaded = false

    public init() {}

    public func vector(for text: String) -> [Double]? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !loaded {
            model = NLEmbedding.sentenceEmbedding(for: .english)
            loaded = true
        }
        return model?.vector(for: trimmed)
    }
}
