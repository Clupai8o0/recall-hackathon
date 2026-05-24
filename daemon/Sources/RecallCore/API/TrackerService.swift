// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

// MARK: - DTOs

/// Wire-level shape for a project. SwiftData @Model instances are mapped to
/// this DTO before they cross the actor / event-loop boundary.
public struct ProjectDTO: Content, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var summary: String?
    public var colorHex: String?
    public var context: String?
    public var sortIndex: Int
    public var createdAt: Date
    public var archivedAt: Date?

    public init(
        id: UUID,
        name: String,
        summary: String?,
        colorHex: String?,
        context: String?,
        sortIndex: Int,
        createdAt: Date,
        archivedAt: Date?
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.colorHex = colorHex
        self.context = context
        self.sortIndex = sortIndex
        self.createdAt = createdAt
        self.archivedAt = archivedAt
    }
}

public struct LabelDTO: Content, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var colorHex: String

    public init(id: UUID, name: String, colorHex: String) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }
}

public struct ChecklistItemDTO: Content, Sendable, Equatable {
    public var id: UUID
    public var text: String
    public var isDone: Bool
    public var sortIndex: Int

    public init(id: UUID, text: String, isDone: Bool, sortIndex: Int) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.sortIndex = sortIndex
    }
}

public struct TaskDTO: Content, Sendable, Equatable {
    public var id: UUID
    public var title: String
    public var details: String
    public var notes: String
    public var status: String
    public var priority: Int
    public var source: String
    public var reviewState: String
    public var sortIndex: Int
    public var dueDate: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var projectID: UUID?
    public var labelIDs: [UUID]
    public var checklist: [ChecklistItemDTO]
    public var progressHint: String?
    public var progressHintAt: Date?
    public var focusedAt: Date?

    public init(
        id: UUID,
        title: String,
        details: String,
        notes: String,
        status: String,
        priority: Int,
        source: String,
        reviewState: String,
        sortIndex: Int,
        dueDate: Date?,
        createdAt: Date,
        updatedAt: Date,
        completedAt: Date?,
        projectID: UUID?,
        labelIDs: [UUID],
        checklist: [ChecklistItemDTO],
        progressHint: String? = nil,
        progressHintAt: Date? = nil,
        focusedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.details = details
        self.notes = notes
        self.status = status
        self.priority = priority
        self.source = source
        self.reviewState = reviewState
        self.sortIndex = sortIndex
        self.dueDate = dueDate
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.completedAt = completedAt
        self.projectID = projectID
        self.labelIDs = labelIDs
        self.checklist = checklist
        self.progressHint = progressHint
        self.progressHintAt = progressHintAt
        self.focusedAt = focusedAt
    }
}

public struct NoteEntryDTO: Content, Sendable, Equatable {
    public var id: UUID
    public var title: String
    public var body: String
    public var sortIndex: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var projectID: UUID?

    public init(
        id: UUID,
        title: String,
        body: String,
        sortIndex: Int,
        createdAt: Date,
        updatedAt: Date,
        projectID: UUID?
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.sortIndex = sortIndex
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.projectID = projectID
    }
}

// MARK: - Requests

public struct CreateProjectRequest: Content, Sendable {
    public var name: String
    public var summary: String?
    public var colorHex: String?
    public var context: String?
}

public struct UpdateProjectRequest: Content, Sendable {
    public var name: String?
    public var summary: String?
    public var colorHex: String?
    public var context: String?
    public var archived: Bool?
}

public struct CreateTaskRequest: Content, Sendable {
    public var title: String
    public var details: String?
    public var notes: String?
    public var status: String?
    public var priority: Int?
    public var dueDate: Date?
    public var projectID: UUID?
    public var labelIDs: [UUID]?
}

public struct UpdateTaskRequest: Content, Sendable {
    public var title: String?
    public var details: String?
    public var notes: String?
    public var priority: Int?
    public var dueDate: Date?
    public var projectID: UUID?
    public var labelIDs: [UUID]?
}

public struct MoveTaskRequest: Content, Sendable {
    public var status: String
    public var index: Int
}

public struct SetFocusRequest: Content, Sendable {
    public var focused: Bool
}

public struct CreateLabelRequest: Content, Sendable {
    public var name: String
    public var colorHex: String
}

public struct CreateChecklistItemRequest: Content, Sendable {
    public var text: String
}

public struct UpdateChecklistItemRequest: Content, Sendable {
    public var text: String?
    public var isDone: Bool?
    public var sortIndex: Int?
}

public struct MoveProjectRequest: Content, Sendable {
    public var index: Int
}

public struct UpdateLabelRequest: Content, Sendable {
    public var name: String?
    public var colorHex: String?
}

public struct ApproveTaskRequest: Content, Sendable {
    public var projectID: UUID?
    public var status: String?
}

public struct BulkTaskRequest: Content, Sendable {
    public var taskIDs: [UUID]
    public var projectID: UUID?
    public var status: String?
}

public struct LabelUsageDTO: Content, Sendable, Equatable {
    public var labelID: UUID
    public var taskCount: Int

    public init(labelID: UUID, taskCount: Int) {
        self.labelID = labelID
        self.taskCount = taskCount
    }
}

public struct CreateNoteRequest: Content, Sendable {
    public var title: String
    public var body: String?
    public var projectID: UUID?
}

public struct UpdateNoteRequest: Content, Sendable {
    public var title: String?
    public var body: String?
}

// MARK: - Errors

public enum TrackerError: Error, Sendable {
    case notFound(String)
    case invalid(String)
    case storeUnavailable
}

extension TrackerError: AbortError {
    public var status: HTTPResponseStatus {
        switch self {
        case .notFound: return .notFound
        case .invalid: return .badRequest
        case .storeUnavailable: return .serviceUnavailable
        }
    }
    public var reason: String {
        switch self {
        case .notFound(let s): return s
        case .invalid(let s): return s
        case .storeUnavailable: return "tracker store unavailable"
        }
    }
}

// MARK: - Service protocol

/// Protocol implemented in `RecallApp` to bridge HTTP handlers to the
/// SwiftData `RecallStore`. All calls are async so the implementation can
/// hop to `@MainActor` for SwiftData access.
public struct DaemonSettingsDTO: Content, Sendable {
    public let extractorPreset: String
    public let extractorModelName: String
    public let chatModel: String
    public let cloudCaptureEnabled: Bool
    public let cloudModel: String
    /// Whether an API key is stored (the key itself is never returned).
    public let cloudKeyPresent: Bool

    public init(
        extractorPreset: String,
        extractorModelName: String,
        chatModel: String,
        cloudCaptureEnabled: Bool = false,
        cloudModel: String = "gemini-2.5-flash-lite",
        cloudKeyPresent: Bool = false
    ) {
        self.extractorPreset = extractorPreset
        self.extractorModelName = extractorModelName
        self.chatModel = chatModel
        self.cloudCaptureEnabled = cloudCaptureEnabled
        self.cloudModel = cloudModel
        self.cloudKeyPresent = cloudKeyPresent
    }
}

public struct UpdateDaemonSettingsRequest: Content, Sendable {
    public let extractorPreset: String?
    public let chatModel: String?
    public let cloudCaptureEnabled: Bool?
    public let cloudModel: String?
    /// Write-only. A non-empty value stores the key; an empty string clears it.
    public let cloudApiKey: String?
}

public protocol TrackerService: Sendable {
    // Settings
    func getSettings() async throws -> DaemonSettingsDTO
    func updateSettings(_ req: UpdateDaemonSettingsRequest) async throws -> DaemonSettingsDTO

    // Projects
    func listProjects() async throws -> [ProjectDTO]
    func createProject(_ req: CreateProjectRequest) async throws -> ProjectDTO
    func updateProject(id: UUID, _ req: UpdateProjectRequest) async throws -> ProjectDTO
    func deleteProject(id: UUID) async throws
    func moveProject(id: UUID, _ req: MoveProjectRequest) async throws -> [ProjectDTO]

    // Tasks
    func listTasks(projectID: UUID?, includeNonActive: Bool) async throws -> [TaskDTO]
    func getTask(id: UUID) async throws -> TaskDTO
    func createTask(_ req: CreateTaskRequest) async throws -> TaskDTO
    func updateTask(id: UUID, _ req: UpdateTaskRequest) async throws -> TaskDTO
    func moveTask(id: UUID, _ req: MoveTaskRequest) async throws -> TaskDTO
    func setTaskFocus(id: UUID, _ req: SetFocusRequest) async throws -> TaskDTO
    func deleteTask(id: UUID) async throws
    func duplicateTask(id: UUID) async throws -> TaskDTO
    func clearProgressHint(id: UUID) async throws -> TaskDTO
    func approveTask(id: UUID, _ req: ApproveTaskRequest) async throws -> TaskDTO
    func dismissTask(id: UUID) async throws -> TaskDTO
    func bulkApproveTasks(_ req: BulkTaskRequest) async throws -> [TaskDTO]
    func bulkDismissTasks(_ req: BulkTaskRequest) async throws

    // Labels
    func listLabels() async throws -> [LabelDTO]
    func createLabel(_ req: CreateLabelRequest) async throws -> LabelDTO
    func updateLabel(id: UUID, _ req: UpdateLabelRequest) async throws -> LabelDTO
    func deleteLabel(id: UUID) async throws
    func labelUsage(id: UUID) async throws -> LabelUsageDTO

    // Checklist
    func addChecklistItem(taskID: UUID, _ req: CreateChecklistItemRequest) async throws -> ChecklistItemDTO
    func updateChecklistItem(id: UUID, _ req: UpdateChecklistItemRequest) async throws -> ChecklistItemDTO
    func deleteChecklistItem(id: UUID) async throws

    // Notes
    func listNotes(projectID: UUID?) async throws -> [NoteEntryDTO]
    func createNote(_ req: CreateNoteRequest) async throws -> NoteEntryDTO
    func updateNote(id: UUID, _ req: UpdateNoteRequest) async throws -> NoteEntryDTO
    func deleteNote(id: UUID) async throws
}
