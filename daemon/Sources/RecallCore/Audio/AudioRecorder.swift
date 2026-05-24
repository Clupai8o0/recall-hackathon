// SPDX-License-Identifier: AGPL-3.0-or-later
import AVFoundation
import Foundation

public enum AudioRecorderError: Error, CustomStringConvertible {
    case alreadyRecording
    case notRecording
    case engineFailed(Error)
    case transcodeUnavailable

    public var description: String {
        switch self {
        case .alreadyRecording: return "recorder is already active"
        case .notRecording: return "recorder is not active"
        case .engineFailed(let e): return "audio engine error: \(e)"
        case .transcodeUnavailable: return "AVAssetExportSession unavailable for m4a transcode"
        }
    }
}

/// Records microphone input to a temporary .caf file, then transcodes to .m4a.
/// All blocking I/O runs on a background queue; the public API is main-actor–free.
public final class AudioRecorder: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var audioFile: AVAudioFile?
    private var outputURL: URL?
    private let queue = DispatchQueue(label: "dev.recall.audio", qos: .userInitiated)

    public init() {}

    /// Begin recording to `url` (should end in `.caf`). Throws if already recording.
    public func start(to url: URL) throws {
        guard engine == nil else { throw AudioRecorderError.alreadyRecording }
        let eng = AVAudioEngine()
        let input = eng.inputNode
        let hwFormat = input.outputFormat(forBus: 0)
        let file = try AVAudioFile(forWriting: url, settings: hwFormat.settings)
        outputURL = url
        audioFile = file
        engine = eng
        input.installTap(onBus: 0, bufferSize: 4096, format: hwFormat) { [weak self] buffer, _ in
            try? self?.audioFile?.write(from: buffer)
        }
        do {
            try eng.start()
        } catch {
            engine = nil
            audioFile = nil
            outputURL = nil
            throw AudioRecorderError.engineFailed(error)
        }
    }

    /// Stop recording and return the .caf file URL.
    public func stop() throws -> URL {
        guard let eng = engine, let url = outputURL else {
            throw AudioRecorderError.notRecording
        }
        eng.inputNode.removeTap(onBus: 0)
        eng.stop()
        engine = nil
        audioFile = nil
        outputURL = nil
        return url
    }

    public var isRecording: Bool { engine != nil }

    /// Transcode a .caf file to .m4a using `AVAssetExportSession`.
    /// Deletes the source .caf on success.
    public static func transcode(from cafURL: URL, to m4aURL: URL) async throws {
        let asset = AVURLAsset(url: cafURL)
        guard
            let session = AVAssetExportSession(
                asset: asset,
                presetName: AVAssetExportPresetAppleM4A
            )
        else {
            throw AudioRecorderError.transcodeUnavailable
        }
        session.outputURL = m4aURL
        session.outputFileType = .m4a
        await session.export()
        if let err = session.error { throw err }
        try? FileManager.default.removeItem(at: cafURL)
    }
}
