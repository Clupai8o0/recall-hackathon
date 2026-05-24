// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Owns the screen-capture lifecycle: builds one `DisplayCaptureSession` per
/// connected display, hot-reloads the set when monitors change, multiplexes
/// every session's frame stream into the `onFrame` callback, and exposes
/// `start/pause/resume/stop` to the menu and Phase 1 acceptance scripts.
///
/// State transitions are *eager* (the public methods mutate `state`
/// synchronously and fire `onStateChange` immediately) so the UI doesn't
/// lag while `SCStream.startCapture()` is awaited. If the underlying async
/// work fails, the state collapses to `.error` and `onStateChange` fires
/// again.
@MainActor
public final class CaptureCoordinator {
    public enum State: Equatable {
        case stopped
        case capturing
        case paused
        case error(String)
    }

    public private(set) var state: State = .stopped

    /// Fires on every state mutation. Always called on the main actor.
    public var onStateChange: ((State) -> Void)?

    /// Pipeline hook. Phase 1 wires this to the trivial OCR-→-markdown
    /// pipeline; Phase 2 inserts the dedupe + extractor stages between
    /// here and the vault.
    public var onFrame: ((CapturedFrame) -> Void)?

    /// Seconds between screenshots. Reads from `instructions.yaml`
    /// `capture.interval_seconds`; defaults to 10.
    public var captureIntervalSeconds: Double = 10

    private let inventory: DisplayInventory
    private var sessions: [CGDirectDisplayID: DisplayCaptureSession] = [:]
    private var consumerTasks: [CGDirectDisplayID: Task<Void, Never>] = [:]

    public init(inventory: DisplayInventory = DisplayInventory()) {
        self.inventory = inventory
        self.inventory.onChange = { [weak self] in
            guard let self else { return }
            Task { @MainActor in
                if self.state == .capturing {
                    await self.reconcileSessions()
                }
            }
        }
    }

    public func start() {
        guard state != .capturing else { return }
        transition(to: .capturing)
        Task { @MainActor [weak self] in
            await self?.reconcileSessions()
        }
    }

    public func pause() {
        guard state == .capturing else { return }
        transition(to: .paused)
        Task { @MainActor [weak self] in
            await self?.teardownSessions()
        }
    }

    public func resume() {
        guard state == .paused else { return }
        transition(to: .capturing)
        Task { @MainActor [weak self] in
            await self?.reconcileSessions()
        }
    }

    public func stop() {
        guard state != .stopped else { return }
        transition(to: .stopped)
        Task { @MainActor [weak self] in
            await self?.teardownSessions()
        }
    }

    // MARK: - Private

    private func transition(to newState: State) {
        state = newState
        onStateChange?(newState)
    }

    private func reconcileSessions() async {
        do {
            let displays = try await inventory.current()
            let attached = Set(displays.map(\.displayID))
            let known = Set(sessions.keys)

            for id in known.subtracting(attached) {
                if let session = sessions.removeValue(forKey: id) {
                    consumerTasks.removeValue(forKey: id)?.cancel()
                    await session.stop()
                }
            }

            for display in displays where sessions[display.displayID] == nil {
                let session = DisplayCaptureSession(
                    display: display,
                    intervalSeconds: captureIntervalSeconds
                )
                sessions[display.displayID] = session
                session.start()
                spawnFrameConsumer(for: session)
            }
        } catch {
            transition(to: .error(error.localizedDescription))
        }
    }

    private func spawnFrameConsumer(for session: DisplayCaptureSession) {
        let task = Task { @MainActor [weak self] in
            for await frame in session.frames {
                guard let self else { return }
                let enriched = Self.enrich(frame: frame)
                self.onFrame?(enriched)
            }
        }
        consumerTasks[session.displayID] = task
    }

    /// Attach frontmost-app + window-title metadata to the frame. Reads
    /// `NSWorkspace.shared.frontmostApplication` and
    /// `CGWindowListCopyWindowInfo`, both of which require the main actor.
    private static func enrich(frame: CapturedFrame) -> CapturedFrame {
        let info = FrontmostWindow.snapshot()
        return CapturedFrame(
            timestamp: frame.timestamp,
            displayID: frame.displayID,
            pixelBuffer: frame.pixelBuffer,
            frontmostBundleID: info.bundleID,
            windowTitle: info.windowTitle
        )
    }

    private func teardownSessions() async {
        for task in consumerTasks.values { task.cancel() }
        consumerTasks.removeAll()
        for session in sessions.values { await session.stop() }
        sessions.removeAll()
    }
}
