// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import CoreVideo
import Foundation

/// In-memory record of a single screen frame. The pixel buffer reference
/// stays valid only while the frame is being processed by the pipeline; the
/// pipeline is contractually obliged to release the reference before the
/// note is written to disk (see ARCHITECTURE.md §5.1).
public struct CapturedFrame: @unchecked Sendable {
    /// Wall-clock time the frame arrived from `SCStream`.
    public let timestamp: Date
    /// CoreGraphics display id for joins against display metadata.
    public let displayID: CGDirectDisplayID
    /// Raw pixel buffer. Held by reference; do not persist past pipeline exit.
    public let pixelBuffer: CVPixelBuffer
    /// Frontmost app's bundle identifier at capture time. EN1 (Phase 2) wires
    /// this in; CK2/CK3 currently leave it `nil`.
    public let frontmostBundleID: String?
    /// Active window title, EN1.
    public let windowTitle: String?

    public init(
        timestamp: Date,
        displayID: CGDirectDisplayID,
        pixelBuffer: CVPixelBuffer,
        frontmostBundleID: String? = nil,
        windowTitle: String? = nil
    ) {
        self.timestamp = timestamp
        self.displayID = displayID
        self.pixelBuffer = pixelBuffer
        self.frontmostBundleID = frontmostBundleID
        self.windowTitle = windowTitle
    }
}
