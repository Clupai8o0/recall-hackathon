// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Invokes the bundled `whisper-cli` binary over a `Process` and parses its
/// JSON output. If the binary is absent, transcription fails gracefully with
/// `transcript_status = 'failed'` in the note frontmatter.
public struct WhisperRunner: Sendable {
    public struct Transcript: Sendable {
        public let text: String
        public let model: String
    }

    public enum WhisperError: Error, CustomStringConvertible {
        case binaryNotFound(URL)
        case processFailed(Int32)
        case malformedOutput

        public var description: String {
            switch self {
            case .binaryNotFound(let path):
                return "whisper-cli not found at \(path.path) — see docs/sidecars.md"
            case .processFailed(let code):
                return "whisper-cli exited with code \(code)"
            case .malformedOutput:
                return "could not parse whisper-cli JSON output"
            }
        }
    }

    public let binaryURL: URL
    public let model: String

    public init(binaryURL: URL, model: String = "base.en") {
        self.binaryURL = binaryURL
        self.model = model
    }

    /// Default sidecar location inside the app bundle (or next to the binary
    /// for development builds).
    public static var defaultBinaryURL: URL {
        // In a released .app bundle the binary lives in Contents/Resources/Sidecars/.
        if let url = Bundle.main.url(
            forResource: "whisper-cli",
            withExtension: nil,
            subdirectory: "Sidecars"
        ) {
            return url
        }
        // Fall back to the executable's directory for development.
        let execDir = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent()
        return execDir.appendingPathComponent("whisper-cli")
    }

    /// Run transcription on `audioURL`. Throws `WhisperError.binaryNotFound`
    /// if the binary has not been bundled yet (WC1).
    public func transcribe(audioURL: URL) async throws -> Transcript {
        guard FileManager.default.fileExists(atPath: binaryURL.path) else {
            throw WhisperError.binaryNotFound(binaryURL)
        }

        let stdout = Pipe()
        let stderr = Pipe()
        let process = Process()
        process.executableURL = binaryURL
        process.arguments = [
            "--model", model,
            "--output-json",
            "--file", audioURL.path,
        ]
        process.standardOutput = stdout
        process.standardError = stderr

        return try await withCheckedThrowingContinuation { cont in
            do {
                try process.run()
            } catch {
                cont.resume(throwing: error)
                return
            }
            process.terminationHandler = { proc in
                guard proc.terminationStatus == 0 else {
                    cont.resume(throwing: WhisperError.processFailed(proc.terminationStatus))
                    return
                }
                let data = stdout.fileHandleForReading.readDataToEndOfFile()
                guard
                    let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                    let segments = json["transcription"] as? [[String: Any]]
                else {
                    cont.resume(throwing: WhisperError.malformedOutput)
                    return
                }
                // Concatenate segment texts.
                let text =
                    segments
                    .compactMap { $0["text"] as? String }
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                cont.resume(returning: Transcript(text: text, model: self.model))
            }
        }
    }
}
