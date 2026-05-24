// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// The fixed board statuses, shared by every project.
public enum TaskStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case backlog, todo, inProgress, done, canceled

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .backlog: "Backlog"
        case .todo: "Todo"
        case .inProgress: "In Progress"
        case .done: "Done"
        case .canceled: "Canceled"
        }
    }

    /// Left-to-right column order on the board.
    public static let boardOrder: [TaskStatus] = [.backlog, .todo, .inProgress, .done, .canceled]
}

public enum TaskPriority: Int, Codable, CaseIterable, Sendable, Identifiable {
    case none = 0
    case low, medium, high, urgent

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .none: "No priority"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .urgent: "Urgent"
        }
    }
}

/// Where a task came from. The future capture→proposals integration sets
/// `.recallSuggested`; everything the user types is `.manual`.
public enum TaskSource: String, Codable, Sendable {
    case manual, recallSuggested
}

/// Lifecycle for the proposals flow. The board only shows `.active` tasks;
/// `.proposed` (draft) and `.dismissed` are surfaced by sub-project #3.
public enum TaskReviewState: String, Codable, Sendable {
    case active, proposed, dismissed
}
