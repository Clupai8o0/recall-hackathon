// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import SwiftData

/// Workspace-level label, reusable across all projects.
@Model
public final class Label {
    public var id: UUID
    public var name: String
    public var colorHex: String
    public var tasks: [TaskItem] = []

    public init(id: UUID = UUID(), name: String, colorHex: String) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
    }
}
