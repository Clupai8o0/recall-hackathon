// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import CoreVideo
import Foundation
import Vision

/// Apple Vision wrapper. Runs `VNRecognizeTextRequest` against an in-memory
/// pixel buffer and returns the joined text. Phase 1 ships this as the
/// minimal viable OCR; Phase 2 (OC1) adds backpressure, language hints, and
/// a richer return type.
public actor OCRService {
    public init() {}

    /// Recognise text in `pixelBuffer`. Returns the empty string if Vision
    /// finds nothing — callers use that to skip writing empty notes.
    public func recognize(pixelBuffer: CVPixelBuffer) async throws -> String {
        try await run(VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:]), fast: false)
    }

    /// Recognise text in a `CGImage`. Same Vision configuration as the live
    /// pipeline; `fast` swaps to the quicker, lower-accuracy recognition path
    /// (and disables language correction) so callers can compare the two.
    /// Used by `recallctl ocr`.
    public func recognize(cgImage: CGImage, fast: Bool = false) async throws -> String {
        try await run(VNImageRequestHandler(cgImage: cgImage, options: [:]), fast: fast)
    }

    private func run(_ handler: VNImageRequestHandler, fast: Bool) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let text =
                    observations
                    .compactMap { $0.topCandidates(1).first?.string }
                    .joined(separator: "\n")
                continuation.resume(returning: text)
            }
            request.recognitionLevel = fast ? .fast : .accurate
            request.usesLanguageCorrection = !fast

            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
