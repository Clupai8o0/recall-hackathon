// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

@Model
public final class Project {
    public var id: UUID
    public var name: String
    public var summary: String?
    public var colorHex: String?
    /// Free-text semantic context used to compute the project's embedding vector.
    /// Describe the project's scope, technologies, and goals so the embedder can
    /// route tasks and captures to it automatically.
    public var context: String?
    /// Order in the sidebar.
    public var sortIndex: Int
    public var createdAt: Date
    /// Non-nil = archived; archived projects are hidden from the sidebar.
    public var archivedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \TaskItem.project)
    public var tasks: [TaskItem] = []

    @Relationship(deleteRule: .cascade, inverse: \Note.project)
    public var notes: [Note] = []

    public init(
        id: UUID = UUID(),
        name: String,
        summary: String? = nil,
        colorHex: String? = nil,
        context: String? = nil,
        sortIndex: Int = 0,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.summary = summary
        self.colorHex = colorHex
        self.context = context
        self.sortIndex = sortIndex
        self.createdAt = createdAt
        self.archivedAt = nil
    }
}
