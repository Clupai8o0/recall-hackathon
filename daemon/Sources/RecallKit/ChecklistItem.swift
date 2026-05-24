// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

@Model
public final class ChecklistItem {
    public var id: UUID
    public var text: String
    public var isDone: Bool
    /// Order within the parent task's checklist.
    public var sortIndex: Int
    public var task: TaskItem?

    public init(
        id: UUID = UUID(),
        text: String,
        isDone: Bool = false,
        sortIndex: Int = 0
    ) {
        self.id = id
        self.text = text
        self.isDone = isDone
        self.sortIndex = sortIndex
    }
}
