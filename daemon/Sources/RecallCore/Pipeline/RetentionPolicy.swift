// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// What the pipeline does with a frame after scoring it.
public enum RetentionPolicy: String, Sendable, CaseIterable {
    /// No note written; row may be logged to events for debugging.
    case discard
    /// Markdown-only — the default for kept content. Pixel buffer is
    /// released as soon as the renderer finishes.
    case noteOnly = "note_only"
    /// Markdown + co-located raw HEIC/m4a in the same day folder.
    /// Opt-in per rule via `instructions.yaml`.
    case noteWithRaw = "note_with_raw"
}

/// One ladder rung in a retention policy: if `score >= threshold`, the
/// listed `action` applies. The first matching rung wins; if none match,
/// the evaluator's `fallback` is used.
public struct RetentionRule: Sendable, Equatable {
    public let scoreThreshold: Double
    public let action: RetentionPolicy

    public init(scoreThreshold: Double, action: RetentionPolicy) {
        self.scoreThreshold = scoreThreshold
        self.action = action
    }
}

public struct RetentionEvaluator: Sendable {
    public let rules: [RetentionRule]
    public let fallback: RetentionPolicy
    /// Maximum age before `note_with_raw` co-located captures are pruned by
    /// `recallctl gc`. Markdown notes are never pruned by retention. 7d
    /// matches the default in `instructions.yaml`.
    public let rawMaxAge: TimeInterval

    public static let defaultRawMaxAge: TimeInterval = 7 * 24 * 3600

    public init(
        rules: [RetentionRule],
        fallback: RetentionPolicy = .discard,
        rawMaxAge: TimeInterval = RetentionEvaluator.defaultRawMaxAge
    ) {
        // Higher thresholds first so `decide` finds the most permissive
        // matching action; iteration order is then a single linear scan.
        self.rules = rules.sorted { $0.scoreThreshold > $1.scoreThreshold }
        self.fallback = fallback
        self.rawMaxAge = rawMaxAge
    }

    public func decide(score: Double) -> RetentionPolicy {
        for rule in rules where score >= rule.scoreThreshold {
            return rule.action
        }
        return fallback
    }

    /// Default Phase-2 ladder, mirroring the default `instructions.yaml`:
    /// score ≥ 0.3 → `note_only`, otherwise `discard`.
    public static let `default` = RetentionEvaluator(
        rules: [RetentionRule(scoreThreshold: 0.3, action: .noteOnly)]
    )
}
