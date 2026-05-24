// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Walks `notes/**/*.md` and rebuilds the SQLite index from scratch.
/// Powers `recallctl reindex`. The markdown tree is the source of truth;
/// any mismatch between disk and DB is resolved in favour of disk.
public final class VaultReindexer {
    public struct Stats: Equatable {
        public var indexed: Int = 0
        public var skippedMalformed: Int = 0
        public var skippedReadFailed: Int = 0
    }

    private let locator: VaultLocator
    private let database: Database
    private let indexer: Indexer
    private let vault: MarkdownVault

    public init(locator: VaultLocator, database: Database) {
        self.locator = locator
        self.database = database
        self.indexer = Indexer(database: database)
        self.vault = MarkdownVault(locator: locator)
    }

    @discardableResult
    public func rebuild() throws -> Stats {
        try database.executeScript(
            """
            DELETE FROM notes;
            DELETE FROM notes_fts;
            """
        )

        var stats = Stats()
        let fm = FileManager.default
        guard
            let enumerator = fm.enumerator(
                at: locator.notesDirectory,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
        else {
            return stats
        }

        for case let url as URL in enumerator
        where url.pathExtension == "md" && !url.lastPathComponent.hasSuffix(".md.tmp") {
            let content: String
            do {
                content = try String(contentsOf: url, encoding: .utf8)
            } catch {
                stats.skippedReadFailed += 1
                continue
            }

            let document: MarkdownDocument
            do {
                document = try MarkdownDocument.parse(content)
            } catch {
                stats.skippedMalformed += 1
                continue
            }

            guard let note = document.asRenderedNote() else {
                stats.skippedMalformed += 1
                continue
            }
            let relativePath = vault.relativePath(of: url)
            try indexer.upsert(note: note, relativePath: relativePath)
            stats.indexed += 1
        }
        return stats
    }
}
