import SwiftData
// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

@testable import RecallKit

@MainActor
final class RecallStoreTests: XCTestCase {
    private func makeStore() throws -> RecallStore {
        try RecallStore(inMemory: true)
    }

    private func seededProject(in store: RecallStore) -> Project {
        let context = store.container.mainContext
        let project = Project(name: "Test", sortIndex: 0)
        context.insert(project)
        for i in 0..<3 {
            let task = TaskItem(title: "T\(i)", status: .todo, sortIndex: i)
            task.project = project
            context.insert(task)
        }
        return project
    }

    func testMoveAcrossStatusRenumbersBothColumns() throws {
        let store = try makeStore()
        let project = seededProject(in: store)
        let todo = store.orderedTasks(in: project, status: .todo)
        XCTAssertEqual(todo.map(\.title), ["T0", "T1", "T2"])

        store.move(todo[1], toStatus: .inProgress, atIndex: 0)

        XCTAssertEqual(store.orderedTasks(in: project, status: .todo).map(\.title), ["T0", "T2"])
        XCTAssertEqual(store.orderedTasks(in: project, status: .todo).map(\.sortIndex), [0, 1])
        let inProgress = store.orderedTasks(in: project, status: .inProgress)
        XCTAssertEqual(inProgress.map(\.title), ["T1"])
        XCTAssertEqual(inProgress[0].sortIndex, 0)
        XCTAssertEqual(inProgress[0].status, .inProgress)
    }

    func testMoveWithinColumnReorders() throws {
        let store = try makeStore()
        let project = seededProject(in: store)
        let todo = store.orderedTasks(in: project, status: .todo)

        store.move(todo[0], toStatus: .todo, atIndex: 2)

        XCTAssertEqual(store.orderedTasks(in: project, status: .todo).map(\.title), ["T1", "T2", "T0"])
        XCTAssertEqual(store.orderedTasks(in: project, status: .todo).map(\.sortIndex), [0, 1, 2])
    }

    func testMoveToDoneSetsCompletedAtAndBackClearsIt() throws {
        let store = try makeStore()
        let project = seededProject(in: store)
        let task = store.orderedTasks(in: project, status: .todo)[0]

        store.move(task, toStatus: .done, atIndex: 0)
        XCTAssertNotNil(task.completedAt)

        store.move(task, toStatus: .todo, atIndex: 0)
        XCTAssertNil(task.completedAt)
    }

    func testReorderProjectsRenumbersContiguously() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let projects = (0..<3).map { Project(name: "P\($0)", sortIndex: $0) }
        projects.forEach { context.insert($0) }

        store.reorderProjects(moving: projects[2], toIndex: 0, within: projects)

        XCTAssertEqual(projects[2].sortIndex, 0)
        XCTAssertEqual(projects[0].sortIndex, 1)
        XCTAssertEqual(projects[1].sortIndex, 2)
    }

    func testDeletingProjectCascadesToTasksAndNotes() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = seededProject(in: store)
        let note = Note(title: "N", sortIndex: 0)
        note.project = project
        context.insert(note)
        try context.save()

        context.delete(project)
        try context.save()

        let remainingTasks = try context.fetch(FetchDescriptor<TaskItem>())
        let remainingNotes = try context.fetch(FetchDescriptor<Note>())
        XCTAssertTrue(remainingTasks.isEmpty)
        XCTAssertTrue(remainingNotes.isEmpty)
    }

    func testTaskDefaultsAreManualAndActive() throws {
        let task = TaskItem(title: "X")
        XCTAssertEqual(task.source, .manual)
        XCTAssertEqual(task.reviewState, .active)
    }

    func testReorderChecklistRenumbersContiguously() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = Project(name: "P", sortIndex: 0)
        context.insert(project)
        let task = TaskItem(title: "T", status: .todo, sortIndex: 0)
        task.project = project
        context.insert(task)
        let items = (0..<3).map { ChecklistItem(text: "C\($0)", sortIndex: $0) }
        items.forEach {
            $0.task = task
            context.insert($0)
        }

        store.reorderChecklist(moving: items[2], toIndex: 0)

        let ordered = task.checklist.sorted { $0.sortIndex < $1.sortIndex }
        XCTAssertEqual(ordered.map(\.text), ["C2", "C0", "C1"])
        XCTAssertEqual(ordered.map(\.sortIndex), [0, 1, 2])
    }

    // MARK: - Assign across projects

    func testAssignTaskMovesIntoNewProjectAndRenumbersOriginColumn() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let origin = Project(name: "Origin", sortIndex: 0)
        let destination = Project(name: "Destination", sortIndex: 1)
        context.insert(origin)
        context.insert(destination)
        let originTasks = (0..<3).map { TaskItem(title: "OT\($0)", status: .todo, sortIndex: $0) }
        originTasks.forEach {
            $0.project = origin
            context.insert($0)
        }
        let destinationSeed = TaskItem(title: "DT0", status: .todo, sortIndex: 0)
        destinationSeed.project = destination
        context.insert(destinationSeed)

        store.assignTask(originTasks[1], to: destination)

        XCTAssertEqual(
            store.orderedTasks(in: origin, status: .todo).map(\.title),
            ["OT0", "OT2"]
        )
        XCTAssertEqual(
            store.orderedTasks(in: origin, status: .todo).map(\.sortIndex),
            [0, 1]
        )
        XCTAssertEqual(
            store.orderedTasks(in: destination, status: .todo).map(\.title),
            ["DT0", "OT1"]
        )
        XCTAssertEqual(originTasks[1].sortIndex, 1)
    }

    func testAssignTaskToNilDetachesFromProject() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = Project(name: "P", sortIndex: 0)
        context.insert(project)
        let task = TaskItem(title: "T", status: .todo, sortIndex: 0)
        task.project = project
        context.insert(task)

        store.assignTask(task, to: nil)

        XCTAssertNil(task.project)
    }

    // MARK: - Duplicate

    func testDuplicateClonesIntoSameColumnAtEnd() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = Project(name: "P", sortIndex: 0)
        context.insert(project)
        let label = RecallKit.Label(name: "Tag", colorHex: "#5e6ad2")
        context.insert(label)
        let task = TaskItem(
            title: "Original",
            details: "Detail body",
            notes: "Working log",
            status: .inProgress,
            priority: .high,
            sortIndex: 0
        )
        task.project = project
        task.labels.append(label)
        context.insert(task)
        let checklistItem = ChecklistItem(text: "Step 1", isDone: true, sortIndex: 0)
        checklistItem.task = task
        context.insert(checklistItem)

        let duplicate = store.duplicate(task)

        XCTAssertEqual(duplicate.title, "Original (copy)")
        XCTAssertEqual(duplicate.details, "Detail body")
        XCTAssertEqual(duplicate.notes, "", "Working log should not be carried over")
        XCTAssertEqual(duplicate.status, .inProgress)
        XCTAssertEqual(duplicate.priority, .high)
        XCTAssertEqual(duplicate.labels.map(\.name), ["Tag"])
        XCTAssertEqual(duplicate.checklist.map(\.text), ["Step 1"])
        XCTAssertEqual(duplicate.checklist.map(\.isDone), [false],
            "Checklist items should reset to undone on duplicate")
        let column = store.orderedTasks(in: project, status: .inProgress)
        XCTAssertEqual(column.last?.id, duplicate.id)
    }

    // MARK: - Bulk move and dismiss

    func testBulkMoveMovesEveryTaskAndRenumbersColumns() throws {
        let store = try makeStore()
        let project = seededProject(in: store)
        let tasks = store.orderedTasks(in: project, status: .todo)

        store.bulkMove(tasks, toStatus: .done)

        XCTAssertEqual(store.orderedTasks(in: project, status: .todo).count, 0)
        XCTAssertEqual(store.orderedTasks(in: project, status: .done).count, 3)
        XCTAssertEqual(
            store.orderedTasks(in: project, status: .done).map(\.sortIndex),
            [0, 1, 2]
        )
        for task in store.orderedTasks(in: project, status: .done) {
            XCTAssertNotNil(task.completedAt)
        }
    }

    func testDismissChangesReviewState() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let task = TaskItem(title: "Proposed", reviewState: .proposed)
        context.insert(task)

        store.dismiss(task)

        XCTAssertEqual(task.reviewState, .dismissed)
    }

    // MARK: - Propose

    func testProposeTaskInsertsAProposedDraft() throws {
        let store = try makeStore()
        let context = store.container.mainContext

        store.proposeTask(title: "Captured idea", details: "From screen")

        let all = try context.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(all.count, 1)
        XCTAssertEqual(all.first?.reviewState, .proposed)
        XCTAssertEqual(all.first?.source, .recallSuggested)
    }

    func testProposeTaskAttachesToProject() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = Project(name: "Inbox routing", sortIndex: 0)
        context.insert(project)

        store.proposeTask(title: "New thing", details: "details", project: project)

        let all = try context.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(all.first?.project?.id, project.id)
    }

    func testProposeTaskDeduplicatesByTitleOverlap() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let project = Project(name: "Auth", sortIndex: 0)
        context.insert(project)
        let existing = TaskItem(title: "Fix login redirect bug", reviewState: .active)
        existing.project = project
        context.insert(existing)

        store.proposeTask(title: "Fix login redirect bug detail", details: "x")

        let all = try context.fetch(FetchDescriptor<TaskItem>())
        XCTAssertEqual(all.count, 1, "Near-duplicate proposal should be skipped")
    }

    func testSuggestProgressSetsHintFields() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let task = TaskItem(title: "Build profile page", status: .todo)
        context.insert(task)

        store.suggestProgress(on: task)

        XCTAssertNotNil(task.progressHint)
        XCTAssertNotNil(task.progressHintAt)
    }

    func testClearProgressHintWipesBothFields() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let task = TaskItem(title: "Build profile page", status: .todo)
        context.insert(task)
        store.suggestProgress(on: task)

        store.clearProgressHint(task)

        XCTAssertNil(task.progressHint)
        XCTAssertNil(task.progressHintAt)
    }

    func testJaccardAndTokenHelpersExcludeStopwords() {
        let a = RecallStore.tokens("Fix the login redirect bug")
        let b = RecallStore.tokens("Fix LOGIN bug urgently")
        XCTAssertFalse(a.contains("the"))
        let score = RecallStore.jaccard(a, b)
        XCTAssertGreaterThan(score, 0.4)
        XCTAssertLessThan(score, 1.0)
    }

    // MARK: - Focus

    func testToggleFocusCapsAtThreeAndUnfocusFreesASlot() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let tasks = (0..<4).map { TaskItem(title: "F\($0)", status: .todo, sortIndex: $0) }
        tasks.forEach { context.insert($0) }

        XCTAssertTrue(store.toggleFocus(tasks[0]))
        XCTAssertTrue(store.toggleFocus(tasks[1]))
        XCTAssertTrue(store.toggleFocus(tasks[2]))
        // Fourth focus is refused while three are already focused.
        XCTAssertFalse(store.toggleFocus(tasks[3]))
        XCTAssertNil(tasks[3].focusedAt)
        XCTAssertEqual(store.focusedTasks().count, RecallStore.maxFocusedTasks)

        // Unfocusing one frees a slot for the fourth.
        XCTAssertTrue(store.toggleFocus(tasks[0]))
        XCTAssertNil(tasks[0].focusedAt)
        XCTAssertTrue(store.toggleFocus(tasks[3]))
        XCTAssertNotNil(tasks[3].focusedAt)
        XCTAssertEqual(store.focusedTasks().count, RecallStore.maxFocusedTasks)
    }

    func testFocusedTasksOrderedByPickTime() throws {
        let store = try makeStore()
        let context = store.container.mainContext
        let first = TaskItem(title: "First", status: .todo)
        let second = TaskItem(title: "Second", status: .todo)
        context.insert(first)
        context.insert(second)

        first.focusedAt = Date(timeIntervalSince1970: 100)
        second.focusedAt = Date(timeIntervalSince1970: 200)

        XCTAssertEqual(store.focusedTasks().map(\.title), ["First", "Second"])
    }
}
