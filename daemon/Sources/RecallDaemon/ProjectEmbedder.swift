// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import NaturalLanguage
import RecallKit

/// Computes and caches NLEmbedding sentence vectors for project contexts.
/// Enables semantic routing: given a task's text, find the most relevant project.
@MainActor
final class ProjectEmbedder: ObservableObject {
    static let shared = ProjectEmbedder()

    private var model: NLEmbedding?
    private var vectors: [UUID: [Double]] = [:]

    private init() {}

    // MARK: - Cache management

    func warmUp(projects: [Project]) {
        loadModel()
        for project in projects {
            if let ctx = project.context, !ctx.isEmpty {
                vectors[project.id] = model?.vector(for: ctx)
            }
        }
    }

    func refreshContext(for project: Project) {
        loadModel()
        guard let ctx = project.context, !ctx.isEmpty else {
            vectors.removeValue(forKey: project.id)
            return
        }
        vectors[project.id] = model?.vector(for: ctx)
    }

    // MARK: - Lookup

    /// Returns the best-matching project for the given text, or nil if no project
    /// has a context vector or the top score is below the threshold (0.55).
    func suggest(for text: String, in projects: [Project]) -> Project? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        loadModel()
        guard let queryVec = model?.vector(for: trimmed) else { return nil }

        var bestScore = 0.55
        var bestProject: Project? = nil
        for project in projects {
            guard let vec = vectors[project.id] else { continue }
            let score = cosine(queryVec, vec)
            if score > bestScore {
                bestScore = score
                bestProject = project
            }
        }
        return bestProject
    }

    // MARK: - Private

    private func loadModel() {
        guard model == nil else { return }
        model = NLEmbedding.sentenceEmbedding(for: .english)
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
