// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import RecallCore
import RecallKit
import SwiftData

/// Concrete `TrackerService` backed by the SwiftData-owned `RecallStore`.
/// Vapor handlers live on the event loop, so every method hops to `@MainActor`
/// (where the model container lives) and returns Sendable DTOs.
final class RecallStoreTrackerService: TrackerService {
    private let store: RecallStore

    init(store: RecallStore) {
        self.store = store
    }

    // MARK: - Projects

    func listProjects() async throws -> [ProjectDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            var fd = FetchDescriptor<Project>()
            fd.sortBy = [SortDescriptor(\.sortIndex, order: .forward)]
            return try ctx.fetch(fd).map(Self.dto(_:))
        }
    }

    func createProject(_ req: CreateProjectRequest) async throws -> ProjectDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let existing = (try? ctx.fetch(FetchDescriptor<Project>())) ?? []
            let nextIndex = (existing.map(\.sortIndex).max() ?? -1) + 1
            let project = Project(
                name: req.name,
                summary: req.summary,
                colorHex: req.colorHex,
                context: req.context,
                sortIndex: nextIndex
            )
            ctx.insert(project)
            try ctx.save()
            return Self.dto(project)
        }
    }

    func updateProject(id: UUID, _ req: UpdateProjectRequest) async throws -> ProjectDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let project = try Self.fetchProject(id: id, ctx: ctx)
            if let v = req.name { project.name = v }
            if let v = req.summary { project.summary = v }
            if let v = req.colorHex { project.colorHex = v }
            if let v = req.context { project.context = v }
            if let archived = req.archived {
                project.archivedAt = archived ? .now : nil
            }
            try ctx.save()
            return Self.dto(project)
        }
    }

    func deleteProject(id: UUID) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let project = try Self.fetchProject(id: id, ctx: ctx)
            // Explicit child deletion works around a SwiftData cascade-delete
            // bug where nested relationships (Task → ChecklistItem) can cause
            // the save to silently no-op.
            for task in project.tasks { ctx.delete(task) }
            for note in project.notes { ctx.delete(note) }
            ctx.delete(project)
            try ctx.save()
        }
    }

    func moveProject(id: UUID, _ req: MoveProjectRequest) async throws -> [ProjectDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let project = try Self.fetchProject(id: id, ctx: ctx)
            var fd = FetchDescriptor<Project>()
            fd.sortBy = [SortDescriptor(\.sortIndex, order: .forward)]
            let siblings = try ctx.fetch(fd).filter { $0.archivedAt == nil }
            store.reorderProjects(moving: project, toIndex: req.index, within: siblings)
            try ctx.save()
            return siblings
                .sorted { $0.sortIndex < $1.sortIndex }
                .map(Self.dto(_:))
        }
    }

    // MARK: - Tasks

    func listTasks(projectID: UUID?, includeNonActive: Bool) async throws -> [TaskDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            var fd = FetchDescriptor<TaskItem>()
            fd.sortBy = [
                SortDescriptor(\.statusRaw),
                SortDescriptor(\.sortIndex, order: .forward),
            ]
            let all = try ctx.fetch(fd)
            return
                all
                .filter { task in
                    if let projectID, task.project?.id != projectID { return false }
                    if !includeNonActive, task.reviewState != .active { return false }
                    return true
                }
                .map(Self.dto(_:))
        }
    }

    func getTask(id: UUID) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            return Self.dto(task)
        }
    }

    func createTask(_ req: CreateTaskRequest) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let status = TaskStatus(rawValue: req.status ?? "") ?? .todo
            let priority = TaskPriority(rawValue: req.priority ?? 0) ?? .none
            let task = TaskItem(
                title: req.title,
                details: req.details ?? "",
                notes: req.notes ?? "",
                status: status,
                priority: priority,
                dueDate: req.dueDate
            )
            ctx.insert(task)
            if let pid = req.projectID {
                let project = try Self.fetchProject(id: pid, ctx: ctx)
                task.project = project
            }
            store.appendToColumn(task)
            if let labelIDs = req.labelIDs, !labelIDs.isEmpty {
                let labels = try Self.fetchLabels(ids: labelIDs, ctx: ctx)
                task.labels = labels
            }
            try ctx.save()
            return Self.dto(task)
        }
    }

    func updateTask(id: UUID, _ req: UpdateTaskRequest) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            if let v = req.title { task.title = v }
            if let v = req.details { task.details = v }
            if let v = req.notes { task.notes = v }
            if let v = req.priority, let p = TaskPriority(rawValue: v) { task.priority = p }
            if let v = req.dueDate { task.dueDate = v }
            if let pid = req.projectID {
                let project = try Self.fetchProject(id: pid, ctx: ctx)
                store.assignTask(task, to: project)
            }
            if let labelIDs = req.labelIDs {
                task.labels = try Self.fetchLabels(ids: labelIDs, ctx: ctx)
            }
            task.updatedAt = .now
            try ctx.save()
            return Self.dto(task)
        }
    }

    func moveTask(id: UUID, _ req: MoveTaskRequest) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            guard let status = TaskStatus(rawValue: req.status) else {
                throw TrackerError.invalid("unknown status \(req.status)")
            }
            if task.project != nil {
                store.move(task, toStatus: status, atIndex: req.index)
            } else {
                // Orphan task: store.move requires a project to renumber, so
                // we apply the status + completedAt bookkeeping inline.
                task.status = status
                task.sortIndex = req.index
                if status == .done {
                    if task.completedAt == nil { task.completedAt = .now }
                } else {
                    task.completedAt = nil
                }
                task.updatedAt = .now
            }
            try ctx.save()
            return Self.dto(task)
        }
    }

    func setTaskFocus(id: UUID, _ req: SetFocusRequest) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            guard store.setFocus(task, focused: req.focused) else {
                throw TrackerError.invalid("at most \(RecallStore.maxFocusedTasks) tasks can be focused")
            }
            try ctx.save()
            return Self.dto(task)
        }
    }

    func deleteTask(id: UUID) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            ctx.delete(task)
            try ctx.save()
        }
    }

    func duplicateTask(id: UUID) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            let copy = store.duplicate(task)
            try ctx.save()
            return Self.dto(copy)
        }
    }

    func clearProgressHint(id: UUID) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            store.clearProgressHint(task)
            try ctx.save()
            return Self.dto(task)
        }
    }

    func approveTask(id: UUID, _ req: ApproveTaskRequest) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            task.reviewState = .active
            task.status = TaskStatus(rawValue: req.status ?? "") ?? .backlog
            if let pid = req.projectID {
                let project = try Self.fetchProject(id: pid, ctx: ctx)
                store.assignTask(task, to: project)
            } else {
                store.appendToColumn(task)
            }
            task.updatedAt = .now
            try ctx.save()
            return Self.dto(task)
        }
    }

    func dismissTask(id: UUID) async throws -> TaskDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: id, ctx: ctx)
            store.dismiss(task)
            try ctx.save()
            return Self.dto(task)
        }
    }

    func bulkApproveTasks(_ req: BulkTaskRequest) async throws -> [TaskDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let tasks = try Self.fetchTasks(ids: req.taskIDs, ctx: ctx)
            let project: Project? = try req.projectID.map { try Self.fetchProject(id: $0, ctx: ctx) }
            let status = TaskStatus(rawValue: req.status ?? "") ?? .backlog
            for task in tasks {
                task.reviewState = .active
                task.status = status
                if let project { store.assignTask(task, to: project) } else { store.appendToColumn(task) }
                task.updatedAt = .now
            }
            try ctx.save()
            return tasks.map(Self.dto(_:))
        }
    }

    func bulkDismissTasks(_ req: BulkTaskRequest) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let tasks = try Self.fetchTasks(ids: req.taskIDs, ctx: ctx)
            for task in tasks { store.dismiss(task) }
            try ctx.save()
        }
    }

    // MARK: - Labels

    func listLabels() async throws -> [LabelDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let labels = try ctx.fetch(FetchDescriptor<Label>())
            return labels.map { LabelDTO(id: $0.id, name: $0.name, colorHex: $0.colorHex) }
        }
    }

    func createLabel(_ req: CreateLabelRequest) async throws -> LabelDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let label = Label(name: req.name, colorHex: req.colorHex)
            ctx.insert(label)
            try ctx.save()
            return LabelDTO(id: label.id, name: label.name, colorHex: label.colorHex)
        }
    }

    func updateLabel(id: UUID, _ req: UpdateLabelRequest) async throws -> LabelDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let label = try Self.fetchLabel(id: id, ctx: ctx)
            if let v = req.name { label.name = v }
            if let v = req.colorHex { label.colorHex = v }
            try ctx.save()
            return LabelDTO(id: label.id, name: label.name, colorHex: label.colorHex)
        }
    }

    func deleteLabel(id: UUID) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let label = try Self.fetchLabel(id: id, ctx: ctx)
            ctx.delete(label)
            try ctx.save()
        }
    }

    func labelUsage(id: UUID) async throws -> LabelUsageDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let label = try Self.fetchLabel(id: id, ctx: ctx)
            return LabelUsageDTO(labelID: label.id, taskCount: label.tasks.count)
        }
    }

    // MARK: - Checklist

    func addChecklistItem(taskID: UUID, _ req: CreateChecklistItemRequest) async throws -> ChecklistItemDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let task = try Self.fetchTask(id: taskID, ctx: ctx)
            let nextIndex = task.checklist.map(\.sortIndex).max().map { $0 + 1 } ?? 0
            let item = ChecklistItem(text: req.text, isDone: false, sortIndex: nextIndex)
            item.task = task
            ctx.insert(item)
            try ctx.save()
            return ChecklistItemDTO(
                id: item.id,
                text: item.text,
                isDone: item.isDone,
                sortIndex: item.sortIndex
            )
        }
    }

    func updateChecklistItem(id: UUID, _ req: UpdateChecklistItemRequest) async throws -> ChecklistItemDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let item = try Self.fetchChecklist(id: id, ctx: ctx)
            if let v = req.text { item.text = v }
            if let v = req.isDone { item.isDone = v }
            if let v = req.sortIndex { store.reorderChecklist(moving: item, toIndex: v) }
            try ctx.save()
            return ChecklistItemDTO(
                id: item.id,
                text: item.text,
                isDone: item.isDone,
                sortIndex: item.sortIndex
            )
        }
    }

    func deleteChecklistItem(id: UUID) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let item = try Self.fetchChecklist(id: id, ctx: ctx)
            ctx.delete(item)
            try ctx.save()
        }
    }

    // MARK: - Notes

    func listNotes(projectID: UUID?) async throws -> [NoteEntryDTO] {
        try await MainActor.run {
            let ctx = store.container.mainContext
            var fd = FetchDescriptor<Note>()
            fd.sortBy = [SortDescriptor(\.sortIndex, order: .forward)]
            let notes = try ctx.fetch(fd)
            return
                notes
                .filter { projectID == nil || $0.project?.id == projectID }
                .map(Self.dto(_:))
        }
    }

    func createNote(_ req: CreateNoteRequest) async throws -> NoteEntryDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let note = Note(title: req.title, body: req.body ?? "", sortIndex: 0)
            ctx.insert(note)
            if let pid = req.projectID {
                let project = try Self.fetchProject(id: pid, ctx: ctx)
                note.project = project
                let count =
                    project.notes
                    .filter { $0.id != note.id }
                    .count
                note.sortIndex = count
            }
            try ctx.save()
            return Self.dto(note)
        }
    }

    func updateNote(id: UUID, _ req: UpdateNoteRequest) async throws -> NoteEntryDTO {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let note = try Self.fetchNote(id: id, ctx: ctx)
            if let v = req.title { note.title = v }
            if let v = req.body { note.body = v }
            note.updatedAt = .now
            try ctx.save()
            return Self.dto(note)
        }
    }

    func deleteNote(id: UUID) async throws {
        try await MainActor.run {
            let ctx = store.container.mainContext
            let note = try Self.fetchNote(id: id, ctx: ctx)
            ctx.delete(note)
            try ctx.save()
        }
    }

    // MARK: - Mapping helpers

    @MainActor
    private static func dto(_ project: Project) -> ProjectDTO {
        ProjectDTO(
            id: project.id,
            name: project.name,
            summary: project.summary,
            colorHex: project.colorHex,
            context: project.context,
            sortIndex: project.sortIndex,
            createdAt: project.createdAt,
            archivedAt: project.archivedAt
        )
    }

    @MainActor
    private static func dto(_ task: TaskItem) -> TaskDTO {
        let checklist =
            task.checklist
            .sorted { $0.sortIndex < $1.sortIndex }
            .map {
                ChecklistItemDTO(
                    id: $0.id,
                    text: $0.text,
                    isDone: $0.isDone,
                    sortIndex: $0.sortIndex
                )
            }
        return TaskDTO(
            id: task.id,
            title: task.title,
            details: task.details,
            notes: task.notes,
            status: task.status.rawValue,
            priority: task.priority.rawValue,
            source: task.source.rawValue,
            reviewState: task.reviewState.rawValue,
            sortIndex: task.sortIndex,
            dueDate: task.dueDate,
            createdAt: task.createdAt,
            updatedAt: task.updatedAt,
            completedAt: task.completedAt,
            projectID: task.project?.id,
            labelIDs: task.labels.map(\.id),
            checklist: checklist,
            progressHint: task.progressHint,
            progressHintAt: task.progressHintAt,
            focusedAt: task.focusedAt
        )
    }

    @MainActor
    private static func dto(_ note: Note) -> NoteEntryDTO {
        NoteEntryDTO(
            id: note.id,
            title: note.title,
            body: note.body,
            sortIndex: note.sortIndex,
            createdAt: note.createdAt,
            updatedAt: note.updatedAt,
            projectID: note.project?.id
        )
    }

    // MARK: - Fetch helpers (predicate by UUID)

    @MainActor
    private static func fetchProject(id: UUID, ctx: ModelContext) throws -> Project {
        var fd = FetchDescriptor<Project>(predicate: #Predicate { $0.id == id })
        fd.fetchLimit = 1
        guard let row = try ctx.fetch(fd).first else {
            throw TrackerError.notFound("project \(id) not found")
        }
        return row
    }

    @MainActor
    private static func fetchTask(id: UUID, ctx: ModelContext) throws -> TaskItem {
        var fd = FetchDescriptor<TaskItem>(predicate: #Predicate { $0.id == id })
        fd.fetchLimit = 1
        guard let row = try ctx.fetch(fd).first else {
            throw TrackerError.notFound("task \(id) not found")
        }
        return row
    }

    @MainActor
    private static func fetchLabel(id: UUID, ctx: ModelContext) throws -> Label {
        var fd = FetchDescriptor<Label>(predicate: #Predicate { $0.id == id })
        fd.fetchLimit = 1
        guard let row = try ctx.fetch(fd).first else {
            throw TrackerError.notFound("label \(id) not found")
        }
        return row
    }

    @MainActor
    private static func fetchTasks(ids: [UUID], ctx: ModelContext) throws -> [TaskItem] {
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        let fd = FetchDescriptor<TaskItem>(predicate: #Predicate { idSet.contains($0.id) })
        return try ctx.fetch(fd)
    }

    @MainActor
    private static func fetchLabels(ids: [UUID], ctx: ModelContext) throws -> [Label] {
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        let fd = FetchDescriptor<Label>(predicate: #Predicate { idSet.contains($0.id) })
        return try ctx.fetch(fd)
    }

    @MainActor
    private static func fetchChecklist(id: UUID, ctx: ModelContext) throws -> ChecklistItem {
        var fd = FetchDescriptor<ChecklistItem>(predicate: #Predicate { $0.id == id })
        fd.fetchLimit = 1
        guard let row = try ctx.fetch(fd).first else {
            throw TrackerError.notFound("checklist item \(id) not found")
        }
        return row
    }

    @MainActor
    private static func fetchNote(id: UUID, ctx: ModelContext) throws -> Note {
        var fd = FetchDescriptor<Note>(predicate: #Predicate { $0.id == id })
        fd.fetchLimit = 1
        guard let row = try ctx.fetch(fd).first else {
            throw TrackerError.notFound("note \(id) not found")
        }
        return row
    }

    // MARK: - Daemon settings

    func getSettings() async throws -> DaemonSettingsDTO {
        await MainActor.run {
            let s = TrackerSettings.shared
            return DaemonSettingsDTO(
                extractorPreset: s.extractorPreset.rawValue,
                extractorModelName: s.extractorPreset.modelName,
                chatModel: s.chatModel,
                cloudCaptureEnabled: s.cloudCaptureEnabled,
                cloudModel: s.cloudModel,
                cloudKeyPresent: s.cloudKeyPresent
            )
        }
    }

    func updateSettings(_ req: UpdateDaemonSettingsRequest) async throws -> DaemonSettingsDTO {
        await MainActor.run {
            let s = TrackerSettings.shared
            if let raw = req.extractorPreset, let preset = ExtractorPreset(rawValue: raw) {
                s.extractorPreset = preset
            }
            if let model = req.chatModel {
                s.chatModel = model
            }
            if let enabled = req.cloudCaptureEnabled {
                s.cloudCaptureEnabled = enabled
            }
            if let cloudModel = req.cloudModel {
                s.cloudModel = cloudModel
            }
            // Write-only key: non-empty stores, empty clears.
            if let key = req.cloudApiKey {
                if key.trimmingCharacters(in: .whitespaces).isEmpty {
                    s.clearCloudKey()
                } else {
                    s.setCloudKey(key)
                }
            }
            return DaemonSettingsDTO(
                extractorPreset: s.extractorPreset.rawValue,
                extractorModelName: s.extractorPreset.modelName,
                chatModel: s.chatModel,
                cloudCaptureEnabled: s.cloudCaptureEnabled,
                cloudModel: s.cloudModel,
                cloudKeyPresent: s.cloudKeyPresent
            )
        }
    }
}
