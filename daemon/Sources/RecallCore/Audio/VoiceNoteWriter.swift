// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Logging

/// Orchestrates the voice-note pipeline: record → transcode → transcribe →
/// write markdown note → index. Holds the recorder state so the app can
/// start/stop recording and wait for the pipeline to complete.
public actor VoiceNoteWriter {
    private let vault: MarkdownVault
    private let indexer: Indexer
    private let whisper: WhisperRunner
    private let keepAudio: Bool
    private let log: Logger

    private var recorder = AudioRecorder()
    private var startTime: Date?
    private var cafURL: URL?

    public init(
        vault: MarkdownVault,
        indexer: Indexer,
        whisper: WhisperRunner,
        keepAudio: Bool = false,
        log: Logger = Logger(label: "dev.recall.voice")
    ) {
        self.vault = vault
        self.indexer = indexer
        self.whisper = whisper
        self.keepAudio = keepAudio
        self.log = log
    }

    public var isRecording: Bool { recorder.isRecording }

    /// Begin microphone capture. Idempotent if already recording.
    public func startRecording() throws {
        guard !recorder.isRecording else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recall-voice-\(Int(Date().timeIntervalSince1970)).caf")
        try recorder.start(to: url)
        cafURL = url
        startTime = Date()
    }

    /// Stop capture, transcode, transcribe, write the note, and return its URL.
    public func stopRecording() async throws -> URL {
        let cafSrc = try recorder.stop()
        let started = startTime ?? Date()
        let durationMs = Int(Date().timeIntervalSince(started) * 1000)
        startTime = nil
        cafURL = nil

        let m4aURL = cafSrc.deletingPathExtension().appendingPathExtension("m4a")
        do {
            try await AudioRecorder.transcode(from: cafSrc, to: m4aURL)
        } catch {
            try? FileManager.default.removeItem(at: cafSrc)
            throw error
        }

        let note: RenderedNote
        do {
            let transcript = try await whisper.transcribe(audioURL: m4aURL)
            let title = Self.deriveTitle(from: transcript.text)
            note = RenderedNote(
                id: NoteIdentifier.make(prefix: "n", now: started),
                timestamp: started,
                kind: .voice,
                title: title,
                body: transcript.text,
                durationMs: durationMs,
                whisperModel: transcript.model,
                transcriptStatus: "completed"
            )
        } catch {
            log.error("transcription failed", metadata: ["error": "\(error)"])
            note = RenderedNote(
                id: NoteIdentifier.make(prefix: "n", now: started),
                timestamp: started,
                kind: .voice,
                title: "Voice note (transcription failed)",
                body: "_Transcription failed: \(error)_",
                durationMs: durationMs,
                whisperModel: whisper.model,
                transcriptStatus: "failed"
            )
        }

        if !keepAudio {
            try? FileManager.default.removeItem(at: m4aURL)
        }

        let url = try vault.write(note)
        try indexer.upsert(note: note, relativePath: vault.relativePath(of: url))
        return url
    }

    private static func deriveTitle(from text: String) -> String? {
        let first =
            text
            .components(separatedBy: ". ")
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let t = first, !t.isEmpty else { return nil }
        return t.count > 80 ? String(t.prefix(80)) + "…" : t
    }
}
