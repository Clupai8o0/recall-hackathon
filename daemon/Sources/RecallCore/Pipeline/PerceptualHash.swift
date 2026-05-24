// SPDX-License-Identifier: AGPL-3.0-or-later
import Collections
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation

/// 64-bit dHash. Two frames whose hashes differ by ≤4 bits (Hamming) are
/// considered duplicates by the dedupe stage (PH2). The threshold is
/// configurable on the ring buffer.
public struct PerceptualHash: Hashable, Sendable {
    public let value: UInt64

    public init(value: UInt64) {
        self.value = value
    }

    /// Compute the dHash of `pixelBuffer` (any pixel format CIImage accepts).
    /// Returns nil if rendering fails — caller should treat that as a missed
    /// dedupe opportunity, not a hard error.
    public static func dHash(
        pixelBuffer: CVPixelBuffer,
        context: CIContext = CIContext()
    ) -> PerceptualHash? {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = ciImage.extent
        guard extent.width > 0, extent.height > 0 else { return nil }

        let scaleX = 9.0 / extent.width
        let scaleY = 8.0 / extent.height
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))

        guard
            let cgImage = context.createCGImage(
                scaled,
                from: CGRect(x: 0, y: 0, width: 9, height: 8)
            )
        else {
            return nil
        }

        var pixels = [UInt8](repeating: 0, count: 9 * 8)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard
            let ctx = CGContext(
                data: &pixels,
                width: 9,
                height: 8,
                bitsPerComponent: 8,
                bytesPerRow: 9,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
        else {
            return nil
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: 9, height: 8))

        var hash: UInt64 = 0
        var bit: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let left = pixels[y * 9 + x]
                let right = pixels[y * 9 + x + 1]
                if left > right { hash |= (1 << bit) }
                bit += 1
            }
        }
        return PerceptualHash(value: hash)
    }

    public func hammingDistance(to other: PerceptualHash) -> Int {
        (value ^ other.value).nonzeroBitCount
    }
}

/// Per-display ring buffer of recent perceptual hashes. The dedupe stage
/// asks "have I seen something close to this lately?". Closer than
/// `threshold` bits → drop the frame (PH2 wires this into the pipeline).
public final class PerceptualHashRingBuffer {
    public let capacity: Int
    public let threshold: Int

    private var buffer: Deque<PerceptualHash>

    public init(capacity: Int = 64, threshold: Int = 4) {
        self.capacity = capacity
        self.threshold = threshold
        buffer = Deque<PerceptualHash>()
        buffer.reserveCapacity(capacity)
    }

    /// Observe `hash`. If a near-duplicate is already in the buffer (within
    /// `threshold` Hamming distance), returns false — caller should drop
    /// the frame. Otherwise records the hash and returns true.
    public func observeIfNovel(_ hash: PerceptualHash) -> Bool {
        for existing in buffer where hash.hammingDistance(to: existing) <= threshold {
            return false
        }
        buffer.append(hash)
        if buffer.count > capacity { _ = buffer.popFirst() }
        return true
    }

    public var count: Int { buffer.count }
}
