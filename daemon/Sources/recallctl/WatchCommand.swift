// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import Foundation
import RecallCore

/// `recallctl watch` — run the real capture pipeline live for a few frames:
/// capture the screen → OCR → feed it to the same local LLM extractor the
/// daemon uses (qwen by default) → log what the model concluded, alongside the
/// OCR it actually saw, so you can judge its reasoning. Writes a markdown
/// session log into `.tmp/qwen-watch/`.
///
///   recallctl watch                       6 frames, 5s apart, efficient model
///   recallctl watch --count 10 --interval 3
///   recallctl watch --preset balanced     use qwen3:14b instead of 7b
///   recallctl watch --model qwen3:14b     explicit model override
func handleWatch(_ args: [String]) async {
    var interval: Double = 5
    var count = 6
    var model: String?
    var preset: ExtractorPreset = .efficient
    var outDir = ".tmp/qwen-watch"
    var apiKey: String?

    var i = 0
    while i < args.count {
        switch args[i] {
        case "--interval": i += 1; interval = args[safe: i].flatMap(Double.init) ?? interval
        case "--count": i += 1; count = args[safe: i].flatMap(Int.init) ?? count
        case "--model": i += 1; model = args[safe: i]
        case "--preset":
            i += 1
            preset = args[safe: i].flatMap(ExtractorPreset.init(rawValue:)) ?? preset
        case "--key": i += 1; apiKey = args[safe: i]
        case "--out": i += 1; outDir = args[safe: i] ?? outDir
        case "-h", "--help", "help": printWatchUsage(); return
        default: break
        }
        i += 1
    }

    let modelName = model ?? preset.modelName
    let isGemini = modelName.hasPrefix("gemini")

    // Pick the extractor: Gemini (cloud) when the model is a gemini-* tag,
    // otherwise the local Ollama-backed LLMExtractor.
    let extractor: any Extractor
    // When sending to the cloud, scrub secrets first and keep a local model on
    // hand to process any frame that contains a definite secret.
    var redactor: SecretRedactor?
    var localFallback: (any Extractor)?
    if isGemini {
        let key =
            apiKey
            ?? ProcessInfo.processInfo.environment["GEMINI_API_KEY"]
            ?? ProcessInfo.processInfo.environment["GOOGLE_API_KEY"]
        guard let key, !key.isEmpty else {
            fail(
                "watch: \(modelName) needs an API key — set GEMINI_API_KEY or pass --key <key>",
                code: 64
            )
        }
        extractor = GeminiExtractor(model: modelName, apiKey: key)
        redactor = SecretRedactor()
        localFallback = LLMExtractor(
            config: LLMExtractor.Config(model: ExtractorPreset.efficient.modelName)
        )
    } else {
        extractor = LLMExtractor(config: LLMExtractor.Config(model: modelName))
    }
    count = max(1, count)
    interval = max(0, interval)

    // Best-effort: pull the same continuity context the live pipeline injects
    // (recent note titles + the memory profile) so this reflects production.
    var recentTitles: [String] = []
    var profile: String?
    if let db = try? openIndexDatabase() {
        recentTitles =
            (try? db.queryColumn(
                "SELECT title FROM notes WHERE title IS NOT NULL ORDER BY ts DESC LIMIT 5"
            )) ?? []
        profile = (try? db.queryFirstText(
            "SELECT value FROM memory_meta WHERE key = ?",
            [.text(MemoryStore.metaProfile)]
        )).flatMap { $0 }.map { String($0.prefix(700)) }
    }

    // Output file.
    if isGemini, outDir == ".tmp/qwen-watch" { outDir = ".tmp/gemini-watch" }
    let fm = FileManager.default
    let dirURL = URL(fileURLWithPath: outDir, isDirectory: true)
    do { try fm.createDirectory(at: dirURL, withIntermediateDirectories: true) } catch {
        fail("watch: cannot create \(outDir): \(error)", code: 1)
    }
    let stamp = fileStamp()
    let fileURL = dirURL.appendingPathComponent("session-\(stamp).md")

    let ocr = OCRService()

    var log = """
        # qwen watch session

        - model: `\(modelName)`\(model == nil ? " (preset: \(preset.rawValue))" : "")
        - started: \(humanStamp())
        - frames: \(count), interval: \(interval)s
        - profile injected: \(profile == nil ? "no" : "yes (\(profile!.count) chars)")
        - recent task titles fed as context: \(recentTitles.isEmpty ? "none" : recentTitles.joined(separator: ", "))

        ---

        """
    write(log, to: fileURL)
    print("watching with \(modelName) → \(fileURL.path)\n")

    for frame in 1...count {
        let entry = await captureAndExtract(
            frame: frame,
            of: count,
            ocr: ocr,
            extractor: extractor,
            redactor: redactor,
            localFallback: localFallback,
            recentTitles: recentTitles,
            profile: profile
        )
        log += entry.markdown + "\n"
        write(log, to: fileURL)
        print(entry.console)

        if frame < count, interval > 0 {
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
    }

    print("\nsaved \(count) frame(s) → \(fileURL.path)")
}

// MARK: - One frame

private struct FrameEntry {
    let markdown: String
    let console: String
}

private func captureAndExtract(
    frame: Int,
    of total: Int,
    ocr: OCRService,
    extractor: any Extractor,
    redactor: SecretRedactor?,
    localFallback: (any Extractor)?,
    recentTitles: [String],
    profile: String?
) async -> FrameEntry {
    let now = Date()
    let front = await MainActor.run { FrontmostWindow.snapshot() }
    let appLine = [front.bundleID, front.windowTitle].compactMap { $0 }
        .filter { !$0.isEmpty }.joined(separator: " — ")

    // Capture + OCR every display, then keep the one with the most text — that
    // is almost always the screen you're actively working on, and avoids
    // blending unrelated monitors into one soup.
    var ocrText = ""
    var ocrError: String?
    var displayCount = 0
    do {
        let images = try await captureAllDisplays()
        displayCount = images.count
        var best = ""
        for image in images {
            let text = try await ocr.recognize(cgImage: image)
            if text.count > best.count { best = text }
        }
        ocrText = best
    } catch {
        ocrError = "\(error)"
    }
    let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)

    // Privacy gate (cloud only): scrub secrets, and if a *definite* secret is
    // present, process that frame locally instead of sending anything.
    var redactionCount = 0
    var routedLocal = false
    var textForExtract = ocrText
    var chosen: any Extractor = extractor
    if let redactor, !trimmed.isEmpty {
        let red = redactor.redact(ocrText)
        redactionCount = red.redactionCount
        if red.highConfidence, let localFallback {
            chosen = localFallback           // secret present → keep on device
            routedLocal = true
            textForExtract = ocrText         // local model may see the original
        } else {
            textForExtract = red.clean       // cloud gets the scrubbed text
        }
    }

    // Extract (the part we actually want to evaluate).
    var title: String?
    var body = ""
    var extractMs: Double = 0
    if !trimmed.isEmpty {
        let context = ExtractorContext(
            appBundle: front.bundleID,
            windowTitle: front.windowTitle,
            recentTitles: recentTitles,
            userProfile: profile
        )
        let input = ExtractorInput(ocrText: textForExtract, timestamp: now, context: context)
        let start = Date()
        if let note = try? await chosen.extract(input: input) {
            title = note.title
            body = note.body
        }
        extractMs = Date().timeIntervalSince(start) * 1000
    }

    let time = clockStamp(now)
    let ocrSnippet = String(trimmed.prefix(900))
    let privacyLine: String
    if routedLocal {
        privacyLine = "\n**privacy:** secret detected → kept LOCAL (\(redactionCount) redaction(s) found), not sent to cloud"
    } else if redactor != nil {
        privacyLine = "\n**privacy:** \(redactionCount) secret(s) scrubbed before cloud send"
    } else {
        privacyLine = ""
    }

    let md = """
        ## \(time)  ·  frame \(frame)/\(total)

        **frontmost:** \(appLine.isEmpty ? "—" : appLine)
        **ocr:** \(trimmed.count) chars from \(displayCount) display(s)\(ocrError.map { " (capture error: \($0))" } ?? "")\(privacyLine)
        **extract:** \(String(format: "%.0f", extractMs)) ms\(routedLocal ? " (local)" : "")

        ### qwen understood
        - **title:** \(title ?? "(none)")
        - **body:** \(body.isEmpty ? "(empty)" : body)

        <details><summary>OCR the model saw (first 900 chars)</summary>

        ```
        \(ocrSnippet)
        ```
        </details>
        """

    let privacyNote =
        routedLocal
        ? "  [secret → kept local]"
        : (redactionCount > 0 ? "  [\(redactionCount) scrubbed]" : "")
    let console = """
        [\(time)] frame \(frame)/\(total) · \(appLine.isEmpty ? "—" : appLine)
          ocr \(trimmed.count) chars · \(String(format: "%.0f", extractMs)) ms\(privacyNote)
          → \(title ?? "(no task identified)")
        """
    return FrameEntry(markdown: md, console: console)
}

// MARK: - Helpers

private func openIndexDatabase() throws -> Database {
    let locator = VaultLocator()
    let db = try Database(url: locator.indexDatabaseURL)
    try MigrationRunner(database: db).apply(MigrationRunner.bundled())
    return db
}

private func write(_ text: String, to url: URL) {
    try? text.write(to: url, atomically: true, encoding: .utf8)
}

private func clockStamp(_ date: Date) -> String {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss"
    return f.string(from: date)
}

private func humanStamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return f.string(from: Date())
}

private func fileStamp() -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyyMMdd-HHmmss"
    return f.string(from: Date())
}

func printWatchUsage() {
    print(
        """
        usage: recallctl watch [--count N] [--interval S] [--preset P] [--model NAME] [--out DIR]

        Run the live pipeline for N frames: capture the screen, OCR it, feed it
        to the local LLM extractor (qwen), and log what the model concluded next
        to the OCR it saw — so you can judge its reasoning.

          --count N       Number of frames to capture (default 6).
          --interval S    Seconds between frames (default 5).
          --preset P      efficient | balanced | quality (default efficient = qwen2.5-coder:7b).
          --model NAME    Explicit Ollama model tag (overrides --preset).
          --out DIR       Output directory (default .tmp/qwen-watch).

        Requires Ollama running with the model pulled, and Screen Recording
        permission. Writes a markdown session log you can open and read.
        """
    )
}
