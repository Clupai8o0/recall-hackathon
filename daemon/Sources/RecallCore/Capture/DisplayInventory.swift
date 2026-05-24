// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import Foundation
import ScreenCaptureKit

/// Enumerates currently-shareable displays via `SCShareableContent` and
/// fires `onChange` when monitors are plugged, unplugged, or otherwise
/// reconfigured. The inventory does not retain any `SCStream`s itself —
/// that is `DisplayCaptureSession`'s job (CK2).
public final class DisplayInventory {
    /// Posted on the main queue every time the screen parameters change.
    public var onChange: (() -> Void)?

    private var observer: NSObjectProtocol?

    public init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onChange?()
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// Returns the currently shareable displays. Throws if Screen Recording
    /// permission is missing — callers should preflight via
    /// `PermissionsCheck.screenCapture()` and bail before reaching here.
    public func current() async throws -> [SCDisplay] {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false,
            onScreenWindowsOnly: true
        )
        return content.displays
    }
}
