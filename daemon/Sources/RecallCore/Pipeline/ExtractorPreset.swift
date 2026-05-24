// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Performance tier for the background screen-capture extractor. Lives in
/// RecallCore so the daemon (which swaps the live `LLMExtractor`), the app's
/// Settings UI, and `recallctl bench` all agree on which Ollama model backs
/// each tier — one source of truth, no drift.
public enum ExtractorPreset: String, CaseIterable, Identifiable, Sendable {
    case efficient
    case balanced
    case quality

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .efficient: return "Efficient"
        case .balanced: return "Balanced"
        case .quality: return "Quality"
        }
    }

    /// Ollama model tag for this preset.
    public var modelName: String {
        switch self {
        case .efficient: return "qwen2.5-coder:7b"
        case .balanced: return "qwen3:14b"
        case .quality: return "qwen3:32b"
        }
    }

    public var caption: String {
        switch self {
        case .efficient: return "~2–4 s per frame · lower power draw · good general tracking"
        case .balanced: return "~5–8 s per frame · understands dev context and code well"
        case .quality: return "strong reasoning · best for inbox digestion · needs ≥32 GB RAM (swaps on less)"
        }
    }

    public var pullCommand: String { "ollama pull \(modelName)" }
}
