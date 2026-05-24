// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import CoreGraphics
import Foundation

/// Snapshot of the frontmost app + window at a given moment. Read on the
/// main actor because `NSWorkspace.shared.frontmostApplication` is a
/// MainActor accessor in recent SDKs.
public struct FrontmostWindowInfo: Sendable {
    public let bundleID: String?
    public let windowTitle: String?

    public init(bundleID: String? = nil, windowTitle: String? = nil) {
        self.bundleID = bundleID
        self.windowTitle = windowTitle
    }
}

@MainActor
public enum FrontmostWindow {
    /// Read the frontmost app's bundle id (via NSWorkspace) and active
    /// window title (via `CGWindowListCopyWindowInfo`). On macOS 14+ this
    /// path requires Screen Recording, which we already hold; no
    /// Accessibility access is needed.
    public static func snapshot() -> FrontmostWindowInfo {
        guard let app = NSWorkspace.shared.frontmostApplication else {
            return FrontmostWindowInfo()
        }
        return FrontmostWindowInfo(
            bundleID: app.bundleIdentifier,
            windowTitle: windowTitle(forPID: app.processIdentifier)
        )
    }

    private static func windowTitle(forPID pid: pid_t) -> String? {
        let options: CGWindowListOption = [.optionOnScreenOnly]
        guard
            let info = CGWindowListCopyWindowInfo(options, kCGNullWindowID)
                as? [[String: Any]]
        else {
            return nil
        }
        for window in info {
            guard
                let ownerPID = window[kCGWindowOwnerPID as String] as? pid_t,
                ownerPID == pid,
                let layer = window[kCGWindowLayer as String] as? Int,
                layer == 0
            else { continue }
            if let name = window[kCGWindowName as String] as? String, !name.isEmpty {
                return name
            }
        }
        return nil
    }
}
