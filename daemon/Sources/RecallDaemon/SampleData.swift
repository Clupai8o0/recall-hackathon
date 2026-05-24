// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import RecallKit
import SwiftData

enum SampleData {
    /// Inserts one example project with tasks and a note, only if the store
    /// is empty. Idempotent.
    @MainActor
    static func seedIfEmpty(_ container: ModelContainer) {
        let context = container.mainContext
        let existing = (try? context.fetch(FetchDescriptor<Project>())) ?? []
        guard existing.isEmpty else { return }

        let project = Project(name: "Recall v2", summary: "Ship the tracker", sortIndex: 0)
        context.insert(project)

        let specs: [(String, TaskStatus, TaskPriority)] = [
            ("Spec the API", .backlog, .low),
            ("Wire up OCR", .todo, .medium),
            ("Build the tracker UI", .inProgress, .high),
            ("Define the schema", .done, .none),
        ]
        for (i, spec) in specs.enumerated() {
            let task = TaskItem(title: spec.0, status: spec.1, priority: spec.2, sortIndex: i)
            task.project = project
            context.insert(task)
        }

        let note = Note(title: "Kickoff notes", body: "## Goals\n- Linear-styled UI\n- Drag and drop", sortIndex: 0)
        note.project = project
        context.insert(note)

        try? context.save()
    }
}
