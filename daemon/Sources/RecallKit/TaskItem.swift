// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

@Model
public final class TaskItem {
    public var id: UUID
    public var title: String
    /// Markdown — the task definition ("what").
    public var details: String
    /// Markdown — an ongoing working log.
    public var notes: String
    /// Order within the task's status column.
    public var sortIndex: Int
    public var dueDate: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    /// Set when the user marks this task as a current focus (max 3 at a time).
    /// Ordering in the Focus view is by this timestamp; nil means not focused.
    @Attribute public var focusedAt: Date?

    // Enums stored raw + exposed via computed accessors.
    public var statusRaw: String
    public var priorityRaw: Int
    public var sourceRaw: String
    public var reviewStateRaw: String

    /// Set by the pipeline when an OCR'd frame matches an existing open task —
    /// the board/list surface this as a non-modal "move to In Progress?" banner.
    @Attribute public var progressHint: String?
    @Attribute public var progressHintAt: Date?

    public var project: Project?

    @Relationship(deleteRule: .cascade, inverse: \ChecklistItem.task)
    public var checklist: [ChecklistItem] = []

    @Relationship(inverse: \Label.tasks)
    public var labels: [Label] = []

    public var status: TaskStatus {
        get { TaskStatus(rawValue: statusRaw) ?? .backlog }
        set { statusRaw = newValue.rawValue }
    }
    public var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .none }
        set { priorityRaw = newValue.rawValue }
    }
    public var source: TaskSource {
        get { TaskSource(rawValue: sourceRaw) ?? .manual }
        set { sourceRaw = newValue.rawValue }
    }
    public var reviewState: TaskReviewState {
        get { TaskReviewState(rawValue: reviewStateRaw) ?? .active }
        set { reviewStateRaw = newValue.rawValue }
    }

    public init(
        id: UUID = UUID(),
        title: String,
        details: String = "",
        notes: String = "",
        status: TaskStatus = .todo,
        priority: TaskPriority = .none,
        dueDate: Date? = nil,
        sortIndex: Int = 0,
        source: TaskSource = .manual,
        reviewState: TaskReviewState = .active,
        createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.notes = notes
        self.sortIndex = sortIndex
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.completedAt = nil
        self.statusRaw = status.rawValue
        self.priorityRaw = priority.rawValue
        self.sourceRaw = source.rawValue
        self.reviewStateRaw = reviewState.rawValue
    }
}
