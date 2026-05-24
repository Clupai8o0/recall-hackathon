// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import Foundation
import RecallCore

/// `recallctl redact` — preview exactly what `SecretRedactor` would scrub from
/// your real screen (or an image) before any cloud send. Lets you trust the
/// filter before enabling a cloud provider.
///
///   recallctl redact                 capture screen, show what would be scrubbed
///   recallctl redact path/to/img.png check an image file
///   recallctl redact --text "..."    check a literal string
func handleRedact(_ args: [String]) async {
    var path: String?
    var literal: String?

    var i = 0
    while i < args.count {
        switch args[i] {
        case "--text": i += 1; literal = args[safe: i]
        case "-h", "--help", "help": printRedactUsage(); return
        default: if !args[i].hasPrefix("-") { path = args[i] }
        }
        i += 1
    }

    do {
        let text: String
        let source: String
        if let literal {
            text = literal
            source = "--text"
        } else if let path {
            let image = try loadCGImage(path: path)
            text = try await OCRService().recognize(cgImage: image)
            source = path
        } else {
            let ocr = OCRService()
            var best = ""
            for image in try await captureAllDisplays() {
                let t = try await ocr.recognize(cgImage: image)
                if t.count > best.count { best = t }
            }
            text = best
            source = "screen capture"
        }

        let result = SecretRedactor().redact(text)
        print("source:    \(source)")
        print("input:     \(text.count) chars")
        print("redactions: \(result.redactionCount)")
        print("categories: \(result.categories.isEmpty ? "—" : result.categories.sorted().joined(separator: ", "))")
        print(
            "verdict:    "
                + (result.highConfidence
                    ? "HIGH-CONFIDENCE secret present → this frame would be kept LOCAL (not sent to cloud)"
                    : result.redactionCount > 0
                        ? "low-confidence tokens scrubbed → cloud send would use the redacted text below"
                        : "nothing sensitive detected → safe to send")
        )
        print("\n----- text that would be sent to the cloud -----")
        print(result.clean.isEmpty ? "(empty)" : result.clean)
        print("------------------------------------------------")
    } catch {
        fail("redact: \(error)", code: 1)
    }
}

func printRedactUsage() {
    print(
        """
        usage: recallctl redact [image-path] [--text "<string>"]

        Preview what SecretRedactor would scrub before any cloud send.

          (no args)        Capture the screen, OCR it, show what would be redacted.
          <image-path>     Check an image file (png/jpg/heic).
          --text "<str>"   Check a literal string (no capture).

        High-confidence secrets (API keys, private keys, passwords, OTPs, cards)
        cause a frame to be kept LOCAL; low-confidence tokens are scrubbed and the
        redacted text is what a cloud model would receive.
        """
    )
}
