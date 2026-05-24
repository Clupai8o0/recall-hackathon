// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Vapor

/// Mounts the tracker CRUD endpoints on the supplied authed routes builder.
/// Each handler delegates to a `TrackerService` so the route layer stays
/// transport-only and the SwiftData specifics live in `RecallApp`.
enum TrackerRoutes {
    static func register(on authed: any RoutesBuilder, service: any TrackerService) {
        let tracker = authed.grouped("tracker")

        // MARK: Settings
        tracker.get("settings") { _ in
            try await service.getSettings()
        }
        tracker.patch("settings") { req -> DaemonSettingsDTO in
            let payload = try req.content.decode(UpdateDaemonSettingsRequest.self)
            return try await service.updateSettings(payload)
        }

        // MARK: Projects
        tracker.get("projects") { _ in
            try await service.listProjects()
        }
        tracker.post("projects") { req -> ProjectDTO in
            let payload = try req.content.decode(CreateProjectRequest.self)
            return try await service.createProject(payload)
        }
        tracker.patch("projects", ":id") { req -> ProjectDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(UpdateProjectRequest.self)
            return try await service.updateProject(id: id, payload)
        }
        tracker.delete("projects", ":id") { req -> HTTPStatus in
            let id = try Self.uuidParam(req, "id")
            try await service.deleteProject(id: id)
            return .noContent
        }
        tracker.post("projects", ":id", "move") { req -> [ProjectDTO] in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(MoveProjectRequest.self)
            return try await service.moveProject(id: id, payload)
        }

        // MARK: Tasks
        tracker.get("tasks") { req -> [TaskDTO] in
            let project = req.query[String.self, at: "projectID"].flatMap(UUID.init(uuidString:))
            let includeNonActive =
                (req.query[String.self, at: "includeNonActive"].map { $0 == "1" || $0 == "true" }) ?? false
            return try await service.listTasks(projectID: project, includeNonActive: includeNonActive)
        }
        tracker.get("tasks", ":id") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            return try await service.getTask(id: id)
        }
        tracker.post("tasks") { req -> TaskDTO in
            let payload = try req.content.decode(CreateTaskRequest.self)
            return try await service.createTask(payload)
        }
        tracker.patch("tasks", ":id") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(UpdateTaskRequest.self)
            return try await service.updateTask(id: id, payload)
        }
        tracker.post("tasks", ":id", "move") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(MoveTaskRequest.self)
            return try await service.moveTask(id: id, payload)
        }
        tracker.post("tasks", ":id", "duplicate") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            return try await service.duplicateTask(id: id)
        }
        tracker.post("tasks", ":id", "focus") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(SetFocusRequest.self)
            return try await service.setTaskFocus(id: id, payload)
        }
        tracker.post("tasks", ":id", "clear-hint") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            return try await service.clearProgressHint(id: id)
        }
        tracker.delete("tasks", ":id") { req -> HTTPStatus in
            let id = try Self.uuidParam(req, "id")
            try await service.deleteTask(id: id)
            return .noContent
        }
        tracker.post("tasks", ":id", "approve") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            // Body is optional — default to no project, status=backlog.
            let payload: ApproveTaskRequest
            if let bodyBytes = req.body.data, bodyBytes.readableBytes > 0 {
                payload = try req.content.decode(ApproveTaskRequest.self)
            } else {
                payload = ApproveTaskRequest(projectID: nil, status: nil)
            }
            return try await service.approveTask(id: id, payload)
        }
        tracker.post("tasks", ":id", "dismiss") { req -> TaskDTO in
            let id = try Self.uuidParam(req, "id")
            return try await service.dismissTask(id: id)
        }
        tracker.post("tasks", "bulk-approve") { req -> [TaskDTO] in
            let payload = try req.content.decode(BulkTaskRequest.self)
            return try await service.bulkApproveTasks(payload)
        }
        tracker.post("tasks", "bulk-dismiss") { req -> HTTPStatus in
            let payload = try req.content.decode(BulkTaskRequest.self)
            try await service.bulkDismissTasks(payload)
            return .noContent
        }

        // MARK: Labels
        tracker.get("labels") { _ in try await service.listLabels() }
        tracker.post("labels") { req -> LabelDTO in
            let payload = try req.content.decode(CreateLabelRequest.self)
            return try await service.createLabel(payload)
        }
        tracker.patch("labels", ":id") { req -> LabelDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(UpdateLabelRequest.self)
            return try await service.updateLabel(id: id, payload)
        }
        tracker.delete("labels", ":id") { req -> HTTPStatus in
            let id = try Self.uuidParam(req, "id")
            try await service.deleteLabel(id: id)
            return .noContent
        }
        tracker.get("labels", ":id", "usage") { req -> LabelUsageDTO in
            let id = try Self.uuidParam(req, "id")
            return try await service.labelUsage(id: id)
        }

        // MARK: Checklist
        tracker.post("tasks", ":id", "checklist") { req -> ChecklistItemDTO in
            let taskID = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(CreateChecklistItemRequest.self)
            return try await service.addChecklistItem(taskID: taskID, payload)
        }
        tracker.patch("checklist", ":id") { req -> ChecklistItemDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(UpdateChecklistItemRequest.self)
            return try await service.updateChecklistItem(id: id, payload)
        }
        tracker.delete("checklist", ":id") { req -> HTTPStatus in
            let id = try Self.uuidParam(req, "id")
            try await service.deleteChecklistItem(id: id)
            return .noContent
        }

        // MARK: Notes
        tracker.get("notes") { req -> [NoteEntryDTO] in
            let project = req.query[String.self, at: "projectID"].flatMap(UUID.init(uuidString:))
            return try await service.listNotes(projectID: project)
        }
        tracker.post("notes") { req -> NoteEntryDTO in
            let payload = try req.content.decode(CreateNoteRequest.self)
            return try await service.createNote(payload)
        }
        tracker.patch("notes", ":id") { req -> NoteEntryDTO in
            let id = try Self.uuidParam(req, "id")
            let payload = try req.content.decode(UpdateNoteRequest.self)
            return try await service.updateNote(id: id, payload)
        }
        tracker.delete("notes", ":id") { req -> HTTPStatus in
            let id = try Self.uuidParam(req, "id")
            try await service.deleteNote(id: id)
            return .noContent
        }
    }

    private static func uuidParam(_ req: Request, _ key: String) throws -> UUID {
        guard let raw = req.parameters.get(key), let id = UUID(uuidString: raw) else {
            throw Abort(.badRequest, reason: "expected UUID for \(key)")
        }
        return id
    }
}
