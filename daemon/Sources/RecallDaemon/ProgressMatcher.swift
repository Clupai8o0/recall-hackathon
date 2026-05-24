// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import NaturalLanguage
import RecallKit
import SwiftData

/// Matches OCR'd screen content against the user's open tasks. When the score
/// exceeds the threshold, the pipeline upgrades the existing task with a
/// progress hint instead of creating a new proposed task. This is what closes
/// the loop between ambient capture and the tracker.
@MainActor
final class ProgressMatcher {
    static let shared = ProgressMatcher()

    /// Composite score above which we treat the OCR text as referring to an
    /// existing open task. Tuned against fixtures where the screen mentions
    /// the task's title or related domain terms.
    static let threshold = 0.45

    private init() {}

    func findMatchingTask(
        title: String,
        details: String,
        appBundle: String?,
        in context: ModelContext
    ) -> TaskItem? {
        let descriptor = FetchDescriptor<TaskItem>()
        guard let candidates = try? context.fetch(descriptor) else { return nil }
        let open = candidates.filter {
            $0.reviewState == .active && ($0.status == .backlog || $0.status == .todo)
        }
        guard !open.isEmpty else { return nil }

        let incomingText = [title, details, appBundle ?? ""]
            .joined(separator: " ")
        let incomingTokens = RecallStore.tokens(incomingText)

        var bestScore = Self.threshold
        var bestTask: TaskItem? = nil
        for task in open {
            let taskTokens = RecallStore.tokens(task.title + " " + task.details)
            let overlap = RecallStore.jaccard(incomingTokens, taskTokens)
            let semantic = projectSemanticScore(
                queryText: incomingText,
                project: task.project
            )
            // Weight overlap heavier than the per-project context match: an
            // exact title hit should win even when the project context is
            // generic. Semantic acts as a tiebreaker / boost.
            let combined = overlap * 0.7 + semantic * 0.3
            if combined > bestScore {
                bestScore = combined
                bestTask = task
            }
        }
        return bestTask
    }

    private func projectSemanticScore(queryText: String, project: Project?) -> Double {
        guard let project, let context = project.context, !context.isEmpty else {
            return 0
        }
        guard let model = NLEmbedding.sentenceEmbedding(for: .english) else { return 0 }
        guard let q = model.vector(for: queryText), let c = model.vector(for: context) else {
            return 0
        }
        return cosine(q, c)
    }

    private func cosine(_ a: [Double], _ b: [Double]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        let dot = zip(a, b).reduce(0.0) { $0 + $1.0 * $1.1 }
        let magA = a.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
        let magB = b.reduce(0.0) { $0 + $1 * $1 }.squareRoot()
        guard magA > 0, magB > 0 else { return 0 }
        return dot / (magA * magB)
    }
}
