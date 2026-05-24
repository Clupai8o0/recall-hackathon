// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// One screenshot-polling session bound to a single `SCDisplay`. Fires
/// `SCScreenshotManager.captureSampleBuffer` on a fixed interval and pushes
/// each result into `frames`. Replaces the continuous `SCStream` approach.
public final class DisplayCaptureSession {
    public let displayID: CGDirectDisplayID
    public let frames: AsyncStream<CapturedFrame>

    private let continuation: AsyncStream<CapturedFrame>.Continuation
    private let display: SCDisplay
    private let intervalNanoseconds: UInt64
    private var captureTask: Task<Void, Never>?

    public init(display: SCDisplay, intervalSeconds: Double = 10) {
        self.display = display
        self.displayID = display.displayID
        self.intervalNanoseconds = UInt64(max(1.0, intervalSeconds) * 1_000_000_000)

        var capturedCont: AsyncStream<CapturedFrame>.Continuation!
        self.frames = AsyncStream<CapturedFrame> { cont in
            capturedCont = cont
        }
        self.continuation = capturedCont
    }

    /// Begin capture. Idempotent; calling twice is a no-op.
    public func start() {
        guard captureTask == nil else { return }
        captureTask = Task { [weak self] in
            await self?.captureLoop()
        }
    }

    /// Stop capture and close the frame stream.
    public func stop() async {
        captureTask?.cancel()
        captureTask = nil
        continuation.finish()
    }

    // MARK: - Private

    private func captureLoop() async {
        let filter = SCContentFilter(
            display: display,
            excludingApplications: [],
            exceptingWindows: []
        )
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false

        while !Task.isCancelled {
            do {
                let sampleBuffer = try await SCScreenshotManager.captureSampleBuffer(
                    contentFilter: filter,
                    configuration: config
                )
                if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                    continuation.yield(
                        CapturedFrame(
                            timestamp: Date(),
                            displayID: displayID,
                            pixelBuffer: pixelBuffer
                        )
                    )
                }
            } catch {
                // Swallow individual failures (transient permission state,
                // display disconnection mid-loop). CaptureCoordinator handles
                // teardown when the display is fully gone.
            }
            try? await Task.sleep(nanoseconds: intervalNanoseconds)
        }
    }
}
