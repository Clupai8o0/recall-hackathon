// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Logging

/// Privacy gate around a cloud extractor. For every frame:
///
///   - If `SecretRedactor` finds a **high-confidence** secret (API key, password,
///     SSN, card, …), the frame is processed by the **local** extractor with the
///     original text — nothing is sent to the cloud.
///   - Otherwise the OCR text is scrubbed and the redacted version is sent to the
///     cloud extractor. If the cloud call throws (offline, rate limit, bad key),
///     it falls back to the local extractor so capture never stalls.
///
/// This is what the daemon installs when the user opts into cloud capture, so
/// the cloud path can never see a raw secret and degrades gracefully to local.
public struct RedactingCloudExtractor: Extractor {
    public nonisolated let name = "cloud-redacted"

    private let cloud: any Extractor
    private let local: any Extractor
    private let redactor: SecretRedactor
    private let log: Logger

    public init(
        cloud: any Extractor,
        local: any Extractor,
        redactor: SecretRedactor = SecretRedactor(),
        log: Logger = Logger(label: "dev.recall.cloud")
    ) {
        self.cloud = cloud
        self.local = local
        self.redactor = redactor
        self.log = log
    }

    public func extract(input: ExtractorInput) async throws -> ExtractedNote {
        let result = redactor.redact(input.ocrText)

        // A definite secret is on screen → never leave the device.
        if result.highConfidence {
            log.info(
                "secret detected; keeping frame local",
                metadata: ["redactions": "\(result.redactionCount)"]
            )
            return try await local.extract(input: input)
        }

        // Otherwise send the scrubbed text to the cloud; fall back on failure.
        let scrubbed = ExtractorInput(
            ocrText: result.clean,
            timestamp: input.timestamp,
            context: input.context
        )
        do {
            return try await cloud.extract(input: scrubbed)
        } catch {
            log.info("cloud extractor failed; falling back to local", metadata: ["error": "\(error)"])
            return try await local.extract(input: input)
        }
    }
}
