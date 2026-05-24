// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

/// A standalone markdown note belonging to a project. (Per-task notes are the
/// `TaskItem.notes` field, not `Note` rows.)
@Model
public final class Note {
    public var id: UUID
    public var title: String
    public var body: String
    /// Order in the project's note list.
    public var sortIndex: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var project: Project?

    public init(
        id: UUID = UUID(),
        title: String,
        body: String = "",
        sortIndex: Int = 0,
        createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.sortIndex = sortIndex
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}
