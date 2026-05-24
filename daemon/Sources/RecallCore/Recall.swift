// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Top-level constants and metadata for the Recall project.
public enum Recall {
    /// Semantic version of the running build. Bump in lockstep with `CHANGELOG.md`.
    public static let version: String = "0.0.0-dev"

    /// Reverse-DNS subsystem identifier used for logging, Keychain, and TCC.
    public static let bundleIdentifier: String = "dev.recall.app"
}
