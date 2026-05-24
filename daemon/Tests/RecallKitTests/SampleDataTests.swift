import SwiftData
// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallKit

@MainActor
final class SampleDataShapeTests: XCTestCase {
    /// The store can be built in-memory and round-trips a seeded project graph.
    func testStoreRoundTripsAProjectGraph() throws {
        let store = try RecallStore(inMemory: true)
        let context = store.container.mainContext

        let project = Project(name: "Recall v2", sortIndex: 0)
        context.insert(project)
        let task = TaskItem(title: "Build the tracker UI", status: .inProgress, sortIndex: 0)
        task.project = project
        context.insert(task)
        let note = Note(title: "Kickoff notes", sortIndex: 0)
        note.project = project
        context.insert(note)
        try context.save()

        let projects = try context.fetch(FetchDescriptor<Project>())
        XCTAssertEqual(projects.count, 1)
        XCTAssertEqual(projects.first?.tasks.count, 1)
        XCTAssertEqual(projects.first?.notes.count, 1)
        XCTAssertEqual(store.orderedTasks(in: projects[0], status: .inProgress).count, 1)
    }
}
