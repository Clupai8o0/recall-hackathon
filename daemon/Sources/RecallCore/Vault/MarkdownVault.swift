// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

public enum MarkdownVaultError: Error, CustomStringConvertible {
    case writeFailed(URL, Error)
    case renameFailed(from: URL, to: URL, Error)

    public var description: String {
        switch self {
        case .writeFailed(let url, let error):
            return "writing \(url.path) failed: \(error)"
        case .renameFailed(let from, let to, let error):
            return "rename \(from.path) → \(to.path) failed: \(error)"
        }
    }
}

/// Atomic-writer for the markdown tree. The renderer produces a string; we
/// write it to `<final>.md.tmp` and then `rename(2)` over the final name.
/// `recallctl gc` (Phase 2) sweeps orphaned `.tmp` files left by crashes
/// — the explicit suffix is what makes that sweep reliable.
public final class MarkdownVault {
    public let locator: VaultLocator

    private let renderer: MarkdownRenderer
    private let calendar: Calendar

    public init(
        locator: VaultLocator,
        renderer: MarkdownRenderer = MarkdownRenderer(),
        calendar: Calendar = .current
    ) {
        self.locator = locator
        self.renderer = renderer
        self.calendar = calendar
    }

    /// Render and atomically write `note`. Returns the final URL.
    @discardableResult
    public func write(_ note: RenderedNote) throws -> URL {
        let dayDir = locator.notesDirectory(for: note.timestamp, calendar: calendar)
        try FileManager.default.createDirectory(at: dayDir, withIntermediateDirectories: true)

        let timePrefix = filenameTimePrefix(for: note.timestamp)
        let slug = renderer.slug(for: note, fallback: "untitled")
        let baseName = "\(timePrefix)--\(slug)--\(note.id).md"
        let finalURL = dayDir.appendingPathComponent(baseName)
        let tempURL = dayDir.appendingPathComponent(baseName + ".tmp")

        let markdown = renderer.render(note)
        do {
            try markdown.write(to: tempURL, atomically: false, encoding: .utf8)
        } catch {
            throw MarkdownVaultError.writeFailed(tempURL, error)
        }

        do {
            // If a previous attempt left the final present (e.g. crash before
            // rename finished), prefer to overwrite the tmp into place.
            if FileManager.default.fileExists(atPath: finalURL.path) {
                try FileManager.default.removeItem(at: finalURL)
            }
            try FileManager.default.moveItem(at: tempURL, to: finalURL)
        } catch {
            try? FileManager.default.removeItem(at: tempURL)
            throw MarkdownVaultError.renameFailed(from: tempURL, to: finalURL, error)
        }
        return finalURL
    }

    /// Path relative to the vault root, e.g. `notes/2026/09/10/14-23-01--…md`.
    /// Used as the `notes.path` column in the index.
    public func relativePath(of url: URL) -> String {
        let rootPath = locator.root.standardizedFileURL.path
        let urlPath = url.standardizedFileURL.path
        if urlPath.hasPrefix(rootPath + "/") {
            return String(urlPath.dropFirst(rootPath.count + 1))
        }
        return urlPath
    }

    private func filenameTimePrefix(for date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(
            format: "%02d-%02d-%02d",
            parts.hour ?? 0,
            parts.minute ?? 0,
            parts.second ?? 0
        )
    }
}
