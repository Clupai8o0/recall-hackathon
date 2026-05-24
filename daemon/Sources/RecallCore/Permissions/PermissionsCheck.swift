// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import Foundation

/// Wrapper around the `CGPreflight…` family for Screen Recording. We avoid
/// touching `SCStream` here because instantiating one is itself a side effect
/// that influences TCC state.
public enum ScreenCapturePermission {
    /// The user has authorised Screen Recording for this binary's bundle id.
    case granted
    /// The user has explicitly denied, or has never been asked. CoreGraphics
    /// does not distinguish; TCC treats both the same way.
    case denied
}

public enum PermissionsCheck {
    /// Returns the current Screen Recording permission state. Cheap; can be
    /// called on every `applicationDidBecomeActive`.
    public static func screenCapture() -> ScreenCapturePermission {
        CGPreflightScreenCaptureAccess() ? .granted : .denied
    }

    /// Pops the system permission prompt (or surfaces the System Settings
    /// path if the user has previously denied). The return value reflects
    /// whether access is granted *immediately after the call returns* — for
    /// a never-asked binary the prompt is asynchronous, so a `false` return
    /// here is normal on a first launch.
    @discardableResult
    public static func requestScreenCapture() -> Bool {
        CGRequestScreenCaptureAccess()
    }

    /// Deep-link URL into System Settings → Privacy & Security → Screen
    /// Recording. The `NSWorkspace.shared.open(_:)` caller in RecallApp
    /// handles the actual launch.
    public static let screenCaptureSettingsURL = URL(
        // swiftlint:disable:next force_unwrapping
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    )!
}
