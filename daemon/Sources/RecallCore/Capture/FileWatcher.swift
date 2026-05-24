// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Watches a single file for content changes using `DispatchSource`. Fires
/// `handler` on any write event. The caller is responsible for re-reading the
/// file; this type only delivers the notification.
public final class FileWatcher: @unchecked Sendable {
    private var source: DispatchSourceFileSystemObject?
    private var fd: Int32 = -1
    private let url: URL
    private let queue: DispatchQueue
    private let handler: @Sendable () -> Void

    public init(
        url: URL,
        queue: DispatchQueue = .global(qos: .utility),
        handler: @escaping @Sendable () -> Void
    ) {
        self.url = url
        self.queue = queue
        self.handler = handler
    }

    public func start() {
        guard source == nil else { return }
        let opened = open(url.path, O_EVTONLY)
        guard opened >= 0 else { return }
        fd = opened
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: .write,
            queue: queue
        )
        src.setEventHandler { [weak self] in self?.handler() }
        src.setCancelHandler { [weak self] in
            guard let self, self.fd >= 0 else { return }
            close(self.fd)
            self.fd = -1
        }
        src.resume()
        source = src
    }

    public func stop() {
        source?.cancel()
        source = nil
    }

    deinit { stop() }
}
