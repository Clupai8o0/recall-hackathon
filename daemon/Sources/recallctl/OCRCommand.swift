// SPDX-License-Identifier: AGPL-3.0-or-later
import CoreGraphics
import Foundation
import ImageIO
import RecallCore
import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

/// `recallctl ocr` — capture the screen (or load an image file) and run the
/// exact same Apple Vision OCR the capture pipeline uses, printing the
/// recognized text plus timing so you can eyeball accuracy.
///
///   recallctl ocr                 capture the main display, OCR it
///   recallctl ocr --save shot.png capture, also save the screenshot to compare
///   recallctl ocr path/to/img.png OCR an existing image file (no permissions)
///   recallctl ocr --fast          use the faster, lower-accuracy recognizer
func handleOCR(_ args: [String]) async {
    var path: String?
    var savePath: String?
    var fast = false

    var i = 0
    while i < args.count {
        switch args[i] {
        case "--save":
            i += 1
            savePath = args[safe: i]
        case "--fast":
            fast = true
        case "-h", "--help", "help":
            printOCRUsage()
            return
        default:
            if !args[i].hasPrefix("-") { path = args[i] }
        }
        i += 1
    }

    do {
        let image: CGImage
        let source: String
        let obtainStart = Date()

        if let path {
            image = try loadCGImage(path: path)
            source = path
        } else {
            image = try await captureMainDisplay()
            source = "main display"
            if let savePath {
                try saveCGImage(image, to: savePath)
            }
        }
        let obtainMs = Date().timeIntervalSince(obtainStart) * 1000

        let ocr = OCRService()
        let ocrStart = Date()
        let text = try await ocr.recognize(cgImage: image, fast: fast)
        let ocrMs = Date().timeIntervalSince(ocrStart) * 1000

        let lineCount = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
        print("source:  \(source)")
        if let savePath, path == nil { print("saved:   \(savePath)") }
        print("image:   \(image.width)×\(image.height)px  (\(fmt(obtainMs)) ms to obtain)")
        print(
            "ocr:     \(fast ? ".fast" : ".accurate"), "
                + "language-correction \(fast ? "off" : "on")  —  "
                + "\(lineCount) lines, \(text.count) chars, \(fmt(ocrMs)) ms"
        )
        print("\n----- recognized text -----")
        print(text.isEmpty ? "(no text recognized)" : text)
        print("---------------------------")
    } catch {
        fail("ocr: \(error)", code: 1)
    }
}

func printOCRUsage() {
    print(
        """
        usage: recallctl ocr [image-path] [--save <path>] [--fast]

        Capture the screen (or load an image file) and run the pipeline's
        Apple Vision OCR, printing the recognized text and timing.

          (no path)        Capture the main display and OCR it.
          <image-path>     OCR an existing image (png/jpg/heic). No screen
                           recording permission needed.
          --save <path>    When capturing, also write the screenshot here so
                           you can compare it against the recognized text.
          --fast           Use Vision's .fast recognizer (lower accuracy, no
                           language correction) instead of the default
                           .accurate path the pipeline uses.

        Note: capturing the screen prompts for Screen Recording permission the
        first time (System Settings ▸ Privacy & Security ▸ Screen Recording).
        """
    )
}

// MARK: - Capture

/// Mirrors `DisplayCaptureSession`'s configuration so the test reflects what
/// the live pipeline actually feeds to OCR.
func captureMainDisplay() async throws -> CGImage {
    let content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: true
    )
    guard let display = content.displays.first else {
        throw OCRCommandError.noDisplay
    }
    let filter = SCContentFilter(
        display: display,
        excludingApplications: [],
        exceptingWindows: []
    )
    let config = SCStreamConfiguration()
    config.width = display.width
    config.height = display.height
    config.showsCursor = false
    return try await SCScreenshotManager.captureImage(
        contentFilter: filter,
        configuration: config
    )
}

/// Capture every connected display (one CGImage each). The live daemon runs a
/// `DisplayCaptureSession` per display; this mirrors that so the watch test
/// doesn't miss the screen you're actually focused on.
func captureAllDisplays() async throws -> [CGImage] {
    let content = try await SCShareableContent.excludingDesktopWindows(
        false,
        onScreenWindowsOnly: true
    )
    guard !content.displays.isEmpty else { throw OCRCommandError.noDisplay }
    var images: [CGImage] = []
    for display in content.displays {
        let filter = SCContentFilter(
            display: display,
            excludingApplications: [],
            exceptingWindows: []
        )
        let config = SCStreamConfiguration()
        config.width = display.width
        config.height = display.height
        config.showsCursor = false
        if let image = try? await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: config
        ) {
            images.append(image)
        }
    }
    return images
}

// MARK: - Image file I/O

func loadCGImage(path: String) throws -> CGImage {
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    guard FileManager.default.fileExists(atPath: url.path) else {
        throw OCRCommandError.fileNotFound(url.path)
    }
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else {
        throw OCRCommandError.unreadableImage(url.path)
    }
    return image
}

private func saveCGImage(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
    guard
        let dest = CGImageDestinationCreateWithURL(
            url as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        )
    else {
        throw OCRCommandError.cannotWrite(url.path)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw OCRCommandError.cannotWrite(url.path)
    }
}

private func fmt(_ ms: Double) -> String { String(format: "%.0f", ms) }

private enum OCRCommandError: Error, CustomStringConvertible {
    case noDisplay
    case fileNotFound(String)
    case unreadableImage(String)
    case cannotWrite(String)

    var description: String {
        switch self {
        case .noDisplay: return "no display found to capture"
        case .fileNotFound(let p): return "no file at \(p)"
        case .unreadableImage(let p): return "could not decode image at \(p)"
        case .cannotWrite(let p): return "could not write image to \(p)"
        }
    }
}
