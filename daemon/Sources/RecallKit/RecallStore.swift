// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

/// Owns the SwiftData `ModelContainer` and holds the mutation logic that is
/// worth testing without a UI: status moves and contiguous-`sortIndex`
/// reordering. Views read with `@Query` and call these helpers to mutate;
/// the App layer injects the live instance via SwiftUI environment so this
/// type stays UI-framework-agnostic and testable in isolation.
@MainActor
public final class RecallStore {
    /// Hard cap on how many tasks can be focused at once.
    public static let maxFocusedTasks = 3

    public let container: ModelContainer

    public init(inMemory: Bool = false) throws {
        let schema = Schema([
            Project.self, TaskItem.self, Label.self, ChecklistItem.self, Note.self,
        ])
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            configuration = ModelConfiguration(schema: schema, url: Self.storeURL)
        }
        container = try ModelContainer(for: schema, configurations: [configuration])
    }

    /// On-disk store location: `~/Library/Application Support/Recall/tracker.store`.
    public static var storeURL: URL {
        let support =
            FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        let dir = support.appendingPathComponent("Recall", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("tracker.store", isDirectory: false)
    }

    // MARK: - Queries

    /// Active tasks in a project's status column, ordered by `sortIndex`.
    public func orderedTasks(in project: Project, status: TaskStatus) -> [TaskItem] {
        project.tasks
            .filter { $0.status == status && $0.reviewState == .active }
            .sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Currently focused tasks, oldest pick first, capped at `maxFocusedTasks`.
    public func focusedTasks() -> [TaskItem] {
        let context = container.mainContext
        let all = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        return all
            .filter { $0.focusedAt != nil }
            .sorted { ($0.focusedAt ?? .distantPast) < ($1.focusedAt ?? .distantPast) }
    }

    // MARK: - Mutations

    /// Set a task's focus flag. Focusing is refused (returns `false`) when
    /// `maxFocusedTasks` are already focused; unfocusing always succeeds.
    /// Re-focusing an already-focused task is a no-op that succeeds.
    @discardableResult
    public func setFocus(_ task: TaskItem, focused: Bool) -> Bool {
        if focused {
            guard task.focusedAt == nil else { return true }
            guard focusedTasks().count < Self.maxFocusedTasks else { return false }
            task.focusedAt = .now
        } else {
            task.focusedAt = nil
        }
        task.updatedAt = .now
        return true
    }

    /// Toggle a task's focus flag, honoring the `maxFocusedTasks` cap.
    @discardableResult
    public func toggleFocus(_ task: TaskItem) -> Bool {
        setFocus(task, focused: task.focusedAt == nil)
    }

    /// Move `task` to `status`, inserting it at `index` within that column.
    /// Renumbers the affected column(s) to contiguous 0..n `sortIndex` values
    /// and maintains `completedAt`.
    public func move(_ task: TaskItem, toStatus status: TaskStatus, atIndex index: Int) {
        guard let project = task.project else { return }
        let oldStatus = task.status

        var destination = orderedTasks(in: project, status: status)
            .filter { $0.id != task.id }
        task.status = status
        let clamped = max(0, min(index, destination.count))
        destination.insert(task, at: clamped)
        renumber(destination)

        if oldStatus != status {
            renumber(orderedTasks(in: project, status: oldStatus).filter { $0.id != task.id })
        }

        if status == .done {
            if task.completedAt == nil { task.completedAt = .now }
        } else {
            task.completedAt = nil
        }
        task.updatedAt = .now
    }

    /// Move `project` to `index` within `siblings` and renumber contiguously.
    public func reorderProjects(moving project: Project, toIndex index: Int, within siblings: [Project]) {
        var ordered =
            siblings
            .sorted { $0.sortIndex < $1.sortIndex }
            .filter { $0.id != project.id }
        let clamped = max(0, min(index, ordered.count))
        ordered.insert(project, at: clamped)
        for (i, p) in ordered.enumerated() { p.sortIndex = i }
    }

    /// Move a checklist item to `index` within its task and renumber.
    public func reorderChecklist(moving item: ChecklistItem, toIndex index: Int) {
        guard let task = item.task else { return }
        var ordered = task.checklist
            .sorted { $0.sortIndex < $1.sortIndex }
            .filter { $0.id != item.id }
        let clamped = max(0, min(index, ordered.count))
        ordered.insert(item, at: clamped)
        for (i, c) in ordered.enumerated() { c.sortIndex = i }
    }

    /// Append `task` to the end of its status column (used when creating tasks).
    public func appendToColumn(_ task: TaskItem) {
        guard let project = task.project else { return }
        let count = orderedTasks(in: project, status: task.status)
            .filter { $0.id != task.id }
            .count
        task.sortIndex = count
    }

    /// Move `task` to a different (or nil) project, maintaining sortIndex contiguity.
    public func assignTask(_ task: TaskItem, to newProject: Project?) {
        if let old = task.project {
            let remaining = orderedTasks(in: old, status: task.status).filter { $0.id != task.id }
            renumber(remaining)
        }
        task.project = newProject
        if let newProject {
            let count = orderedTasks(in: newProject, status: task.status)
                .filter { $0.id != task.id }
                .count
            task.sortIndex = count
        }
        task.updatedAt = .now
    }

    /// Insert a screen-captured draft into the inbox for user review.
    /// Skips silently if an existing proposed or active task already covers the
    /// same idea (Jaccard word overlap > 0.8) — keeps the inbox quiet when the
    /// pipeline fires repeatedly on the same screen content.
    public func proposeTask(title: String, details: String, project: Project? = nil) {
        let context = container.mainContext
        let existing = (try? context.fetch(FetchDescriptor<TaskItem>())) ?? []
        let incomingTokens = Self.tokens(title)
        for other in existing
        where other.reviewState == .active || other.reviewState == .proposed {
            if Self.jaccard(incomingTokens, Self.tokens(other.title)) >= 0.8 {
                return
            }
        }
        let task = TaskItem(
            title: title,
            details: details,
            source: .recallSuggested,
            reviewState: .proposed
        )
        task.project = project
        context.insert(task)
    }

    /// Flag a task as "Recall sees you working on this" so the board/list can
    /// surface a one-tap "move to In Progress" suggestion without polluting
    /// the inbox with a duplicate proposed task.
    public func suggestProgress(on task: TaskItem) {
        task.progressHint = "Recall sees you working on this"
        task.progressHintAt = .now
        task.updatedAt = .now
    }

    /// Clear an active progress hint (user dismissed the banner or moved the
    /// task in response to it).
    public func clearProgressHint(_ task: TaskItem) {
        task.progressHint = nil
        task.progressHintAt = nil
        task.updatedAt = .now
    }

    // MARK: - Text overlap helpers (shared with ProgressMatcher)

    private static let stopwords: Set<String> = [
        "a", "an", "the", "and", "or", "but", "if", "then", "of", "to", "in",
        "on", "for", "with", "is", "are", "was", "were", "be", "been", "by",
        "at", "as", "it", "this", "that", "from", "into", "about", "your",
        "you", "my", "we", "our",
    ]

    public static func tokens(_ text: String) -> Set<String> {
        let lowered = text.lowercased()
        let scalars = lowered.unicodeScalars.map { scalar -> Character in
            CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : " "
        }
        let cleaned = String(scalars)
        return Set(
            cleaned
                .split(separator: " ", omittingEmptySubsequences: true)
                .map(String.init)
                .filter { $0.count > 1 && !stopwords.contains($0) }
        )
    }

    public static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        if a.isEmpty && b.isEmpty { return 0 }
        let intersection = a.intersection(b).count
        let union = a.union(b).count
        guard union > 0 else { return 0 }
        return Double(intersection) / Double(union)
    }

    /// Clone a task into the same project and status column, appended at the end.
    /// Copies labels (by reference) and checklist items (deep), but not the
    /// `notes` working log — duplicates are intended as templates, not exact
    /// mirrors of in-progress work.
    @discardableResult
    public func duplicate(_ task: TaskItem) -> TaskItem {
        let copy = TaskItem(
            title: task.title + " (copy)",
            details: task.details,
            notes: "",
            status: task.status,
            priority: task.priority,
            dueDate: task.dueDate,
            sortIndex: 0,
            source: .manual,
            reviewState: .active
        )
        copy.project = task.project
        for label in task.labels {
            copy.labels.append(label)
        }
        container.mainContext.insert(copy)
        for (i, item) in task.checklist.sorted(by: { $0.sortIndex < $1.sortIndex }).enumerated() {
            let clone = ChecklistItem(text: item.text, isDone: false, sortIndex: i)
            clone.task = copy
            container.mainContext.insert(clone)
        }
        appendToColumn(copy)
        return copy
    }

    /// Apply a bulk status change to many tasks at once.
    public func bulkMove(_ tasks: [TaskItem], toStatus status: TaskStatus) {
        for task in tasks {
            move(task, toStatus: status, atIndex: 0)
        }
    }

    /// Soft-archive: tasks with reviewState `.dismissed` disappear from the
    /// board but persist for audit. Used by the inbox and bulk dismiss.
    public func dismiss(_ task: TaskItem) {
        task.reviewState = .dismissed
        task.updatedAt = .now
    }

    private func renumber(_ tasks: [TaskItem]) {
        for (i, t) in tasks.enumerated() { t.sortIndex = i }
    }
}
