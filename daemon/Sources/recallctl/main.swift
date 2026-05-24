// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import RecallCore

let args = Array(CommandLine.arguments.dropFirst())

switch args.first {
case "version", "--version", "-v":
    print(Recall.version)

case "vault":
    handleVault(Array(args.dropFirst()))

case "reindex":
    handleReindex()

case "token":
    handleToken(Array(args.dropFirst()))

case "gc":
    handleGC()

case "notes":
    handleNotes(Array(args.dropFirst()))

case "export":
    handleExport(Array(args.dropFirst()))

case "bench":
    await handleBench(Array(args.dropFirst()))

case "ocr":
    await handleOCR(Array(args.dropFirst()))

case "watch":
    await handleWatch(Array(args.dropFirst()))

case "redact":
    await handleRedact(Array(args.dropFirst()))

case nil, "help", "--help", "-h":
    printUsage()

default:
    fail("unknown command \"\(args.first ?? "")\"\n  run `recallctl help` for usage", code: 64)
}

func printUsage() {
    print(
        """
        recallctl \(Recall.version)

        usage: recallctl <command> [args...]

        commands:
          vault path             Print the vault root.
          vault info             Summarise vault contents (note count, range, size).
          reindex                Rebuild index.db from the markdown tree.
          gc                     Remove orphaned .tmp files; prune stale raw captures.
          token print            Print the current API bearer token.
          token rotate           Generate a fresh API bearer token.
          notes ls               List notes (--since, --until, --kind, --limit flags).
          notes show <id>        Print a note's frontmatter + body.
          notes search <q>       Full-text search.
          export                 Export notes to a tar archive (--since, --until, -o).
          bench                  Benchmark the 3 capture models: reasoning, latency, energy/battery.
          ocr [image]            Capture the screen (or OCR an image file) and print the recognized text.
          watch                  Live: capture → OCR → qwen extract, logging what the model understands.
          redact                 Preview what secrets would be scrubbed before a cloud send.
          version                Print the recallctl version.
          help                   Show this help.

        See docs/ for full reference.
        """
    )
}

func handleVault(_ args: [String]) {
    let locator = VaultLocator()
    switch args.first {
    case "path":
        print(locator.root.path)
    case "info":
        runVaultInfo(locator: locator)
    case nil, "help", "--help":
        print(
            """
            usage: recallctl vault <subcommand>

            subcommands:
              path     Print the vault root.
              info     Summarise vault contents.
            """
        )
    default:
        fail("unknown vault subcommand \"\(args.first ?? "")\"", code: 64)
    }
}

func runVaultInfo(locator: VaultLocator) {
    do {
        try locator.ensureExists()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())

        let count = try database.queryFirstInt("SELECT COUNT(*) FROM notes") ?? 0
        let oldest = try database.queryFirstText(
            "SELECT ts FROM notes ORDER BY ts ASC  LIMIT 1"
        )
        let newest = try database.queryFirstText(
            "SELECT ts FROM notes ORDER BY ts DESC LIMIT 1"
        )
        let totalSize = totalMarkdownSize(at: locator.notesDirectory)

        print("vault root:    \(locator.root.path)")
        print("notes (db):    \(count)")
        print("oldest ts:     \(oldest ?? "—")")
        print("newest ts:     \(newest ?? "—")")
        print("markdown size: \(formatBytes(totalSize))")
    } catch {
        fail("vault info: \(error)", code: 1)
    }
}

func handleToken(_ args: [String]) {
    let store = TokenStore()
    switch args.first {
    case "print":
        do {
            let token = try store.ensureExists()
            print(token)
        } catch {
            fail("token print: \(error)", code: 1)
        }
    case "rotate":
        do {
            try store.delete()
            let fresh = try store.ensureExists()
            print(fresh)
            FileHandle.standardError.write(
                Data(
                    "recallctl: token rotated; restart Recall.app for the new token to take effect.\n".utf8
                )
            )
        } catch {
            fail("token rotate: \(error)", code: 1)
        }
    default:
        print(
            """
            usage: recallctl token <subcommand>

            subcommands:
              print     Print the current API bearer token (creates one if missing).
              rotate    Replace the current token with a fresh one.
            """
        )
    }
}

func handleReindex() {
    do {
        let locator = VaultLocator()
        try locator.ensureExists()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        let stats = try VaultReindexer(locator: locator, database: database).rebuild()
        print(
            "reindex complete: \(stats.indexed) note(s) — "
                + "\(stats.skippedMalformed) malformed, "
                + "\(stats.skippedReadFailed) unreadable"
        )
    } catch {
        fail("reindex: \(error)", code: 1)
    }
}

func handleNotes(_ args: [String]) {
    switch args.first {
    case "ls":
        handleNotesLs(Array(args.dropFirst()))
    case "show":
        guard let id = args.dropFirst().first else {
            fail("usage: recallctl notes show <id>", code: 64)
        }
        handleNotesShow(id: id)
    case "search":
        let query = args.dropFirst().joined(separator: " ")
        guard !query.isEmpty else {
            fail("usage: recallctl notes search <query>", code: 64)
        }
        handleNotesSearch(query: query)
    default:
        print(
            """
            usage: recallctl notes <subcommand>

            subcommands:
              ls                List notes.
              show <id>         Show a note's contents.
              search <q>        Full-text search.
            """
        )
    }
}

func handleNotesLs(_ args: [String]) {
    do {
        let locator = VaultLocator()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        let service = NoteQueryService(database: database)

        var since: Date? = nil
        var until: Date? = nil
        var kind: String? = nil
        var limit = 20
        var i = 0
        while i < args.count {
            switch args[i] {
            case "--since":
                i += 1
                since = args[safe: i].flatMap(parseDate)
            case "--until":
                i += 1
                until = args[safe: i].flatMap(parseDate)
            case "--kind":
                i += 1
                kind = args[safe: i]
            case "--limit":
                i += 1
                limit = args[safe: i].flatMap(Int.init) ?? limit
            default: break
            }
            i += 1
        }

        for note in try service.list(since: since, until: until, kind: kind, limit: limit) {
            print("\(note.ts)  [\(note.kind)]  \(note.id)  \(note.title ?? "—")")
        }
    } catch {
        fail("notes ls: \(error)", code: 1)
    }
}

func handleNotesShow(id: String) {
    do {
        let locator = VaultLocator()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        guard let note = try NoteQueryService(database: database).find(id: id) else {
            fail("no note with id \(id)", code: 1)
        }
        let url = locator.root.appendingPathComponent(note.path)
        print(try String(contentsOf: url, encoding: .utf8))
    } catch {
        fail("notes show: \(error)", code: 1)
    }
}

func handleNotesSearch(query: String) {
    do {
        let locator = VaultLocator()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        for note in try NoteQueryService(database: database).search(query: query) {
            print("\(note.ts)  [\(note.kind)]  \(note.id)  \(note.title ?? "—")")
        }
    } catch {
        fail("notes search: \(error)", code: 1)
    }
}

func handleExport(_ args: [String]) {
    var since: Date? = nil
    var until: Date? = nil
    var output: URL? = nil

    var i = 0
    while i < args.count {
        switch args[i] {
        case "--since":
            i += 1
            since = args[safe: i].flatMap(parseDate)
        case "--until":
            i += 1
            until = args[safe: i].flatMap(parseDate)
        case "-o":
            i += 1
            output = args[safe: i].map { URL(fileURLWithPath: $0) }
        default: break
        }
        i += 1
    }

    do {
        let locator = VaultLocator()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        let notes = try NoteQueryService(database: database).list(since: since, until: until, limit: 100_000)

        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory
            .appendingPathComponent("recall-export-\(Int(Date().timeIntervalSince1970))")
        try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)

        for note in notes {
            let src = locator.root.appendingPathComponent(note.path)
            let dst = tmpDir.appendingPathComponent(note.path)
            try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: src, to: dst)
        }

        let archiveURL = output ?? fm.temporaryDirectory.appendingPathComponent("recall-export.tar.gz")
        let tar = Process()
        tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        tar.arguments = ["-czf", archiveURL.path, "-C", tmpDir.path, "."]
        try tar.run()
        tar.waitUntilExit()
        try? fm.removeItem(at: tmpDir)

        print("exported \(notes.count) note(s) → \(archiveURL.path)")
    } catch {
        fail("export: \(error)", code: 1)
    }
}

// MARK: - Helpers

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

func parseDate(_ raw: String) -> Date? {
    if let d = ISO8601DateFormatter.recall.date(from: raw) { return d }
    if let d = ISO8601DateFormatter().date(from: raw) { return d }
    guard let last = raw.last, let value = Double(raw.dropLast()) else { return nil }
    let seconds: Double
    switch last {
    case "s": seconds = value
    case "m": seconds = value * 60
    case "h": seconds = value * 3600
    case "d": seconds = value * 86_400
    default: return nil
    }
    return Date().addingTimeInterval(-seconds)
}

func handleGC() {
    let locator = VaultLocator()
    let fm = FileManager.default
    let notes = locator.notesDirectory
    guard
        let enumerator = fm.enumerator(
            at: notes,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )
    else {
        print("gc: notes directory not found at \(notes.path)")
        return
    }

    var removedTmp = 0
    var removedRaw = 0
    let rawMaxAge: TimeInterval = 7 * 86_400  // default 7 days

    for case let url as URL in enumerator {
        let name = url.lastPathComponent
        let ext = url.pathExtension

        // Sweep orphaned .tmp files (crash leftovers).
        if name.hasSuffix(".md.tmp") {
            if (try? fm.removeItem(at: url)) != nil { removedTmp += 1 }
            continue
        }

        // Prune co-located raw captures past retention window.
        if ["heic", "png", "jpg", "jpeg", "m4a", "caf"].contains(ext) {
            let modDate =
                (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            if Date().timeIntervalSince(modDate) > rawMaxAge {
                if (try? fm.removeItem(at: url)) != nil { removedRaw += 1 }
            }
        }
    }

    // Re-sync the index after cleanup.
    do {
        try locator.ensureExists()
        let database = try Database(url: locator.indexDatabaseURL)
        try MigrationRunner(database: database).apply(MigrationRunner.bundled())
        let stats = try VaultReindexer(locator: locator, database: database).rebuild()
        print(
            "gc complete: removed \(removedTmp) .tmp, \(removedRaw) raw — "
                + "reindexed \(stats.indexed) note(s)"
        )
    } catch {
        fail("gc reindex: \(error)", code: 1)
    }
}

func totalMarkdownSize(at directory: URL) -> Int64 {
    let fm = FileManager.default
    guard
        let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )
    else {
        return 0
    }
    var total: Int64 = 0
    for case let url as URL in enumerator where url.pathExtension == "md" {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        total += Int64(values?.fileSize ?? 0)
    }
    return total
}

func formatBytes(_ count: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: count)
}

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("recallctl: \(message)\n".utf8))
    exit(code)
}
