// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Maintains the SQLite index in lock-step with the markdown tree. Every
/// successful `MarkdownVault.write(_:)` should be followed by an
/// `Indexer.upsert(note:relativePath:)` so search reflects what the user
/// can already `cat` from disk.
///
/// `notes_fts` is a contentless FTS5 table; each upsert deletes any prior
/// row keyed by `note_id` and inserts fresh title + body.
public final class Indexer {
    private let database: Database

    public init(database: Database) {
        self.database = database
    }

    public func upsert(note: RenderedNote, relativePath: String) throws {
        let ts = ISO8601DateFormatter.recall.string(from: note.timestamp)
        try database.execute(
            """
            INSERT INTO notes (
                id, ts, kind, path,
                app_bundle, window_title, display_id, duration_ms,
                significance, extractor, title,
                whisper_model, transcript_status
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              ts                = excluded.ts,
              kind              = excluded.kind,
              path              = excluded.path,
              app_bundle        = excluded.app_bundle,
              window_title      = excluded.window_title,
              display_id        = excluded.display_id,
              duration_ms       = excluded.duration_ms,
              significance      = excluded.significance,
              extractor         = excluded.extractor,
              title             = excluded.title,
              whisper_model     = excluded.whisper_model,
              transcript_status = excluded.transcript_status
            """,
            [
                .text(note.id),
                .text(ts),
                .text(note.kind.rawValue),
                .text(relativePath),
                sqlOrNull(note.appBundle),
                sqlOrNull(note.windowTitle),
                note.displayID.map { .integer(Int64($0)) } ?? .null,
                note.durationMs.map { .integer(Int64($0)) } ?? .null,
                note.significance.map { .real($0) } ?? .null,
                sqlOrNull(note.extractor),
                sqlOrNull(note.title),
                sqlOrNull(note.whisperModel),
                sqlOrNull(note.transcriptStatus),
            ]
        )
        try database.execute(
            "DELETE FROM notes_fts WHERE note_id = ?",
            [.text(note.id)]
        )
        try database.execute(
            "INSERT INTO notes_fts (note_id, title, body) VALUES (?, ?, ?)",
            [
                .text(note.id),
                .text(note.title ?? ""),
                .text(note.body),
            ]
        )
    }

    /// Remove a note row + its FTS entry. Used by the API DELETE handler.
    public func delete(id: String) throws {
        try database.execute("DELETE FROM notes_fts WHERE note_id = ?", [.text(id)])
        try database.execute("DELETE FROM notes WHERE id = ?", [.text(id)])
    }
}

private func sqlOrNull(_ value: String?) -> SQLValue {
    value.map { .text($0) } ?? .null
}
