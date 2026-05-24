// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Compact, sortable, 128-bit identifier — Crockford base32, 26 characters.
/// Format mirrors a ULID: 48 bits of millisecond timestamp followed by 80
/// bits of randomness. Sortable by creation time when compared as strings.
public enum NoteIdentifier {
    private static let alphabet: [Character] = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

    /// Returns a new note id. Optional `now` for deterministic tests.
    /// `prefix` is used by the architecture to distinguish kinds in the
    /// rendered filename (`f_…` for frames, `n_…` for voice notes).
    public static func make(prefix: String = "f", now: Date = Date()) -> String {
        return prefix + "_" + ulid(now: now)
    }

    /// Pure ULID without the prefix; tests that want sort-stability hit this.
    public static func ulid(now: Date) -> String {
        var milliseconds =
            UInt64(max(0, now.timeIntervalSince1970) * 1000)
            & ((UInt64(1) << 48) - 1)
        var timestamp = ""
        for _ in 0..<10 {
            timestamp = String(alphabet[Int(milliseconds & 0x1f)]) + timestamp
            milliseconds >>= 5
        }

        var randomness = ""
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<16 {
            randomness.append(alphabet[Int.random(in: 0..<32, using: &generator)])
        }

        return timestamp + randomness
    }
}
