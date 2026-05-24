// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Inputs a predicate sees when evaluated. Phase 2 supplies bundle id +
/// window title; later phases add OCR text + time hooks.
public struct PredicateInput: Sendable {
    public let appBundleID: String?
    public let windowTitle: String?

    public init(appBundleID: String?, windowTitle: String?) {
        self.appBundleID = appBundleID
        self.windowTitle = windowTitle
    }
}

/// Predicate language documented in `INSTRUCTIONS.md §2`. Phase 2 wires
/// the most common predicates; OCR and time-based predicates land later.
public indirect enum Predicate: Sendable {
    case always
    case appBundleID(String)
    case appBundleGlob(String)
    case appBundleIn([String])
    case windowTitleRegex(NSRegularExpression)
    case windowTitleContains(String)
    case any([Predicate])
    case all([Predicate])
    case not(Predicate)

    public func evaluate(against input: PredicateInput) -> Bool {
        switch self {
        case .always:
            return true
        case .appBundleID(let target):
            return input.appBundleID == target
        case .appBundleGlob(let pattern):
            guard let bundle = input.appBundleID else { return false }
            return Self.matches(glob: pattern, value: bundle)
        case .appBundleIn(let targets):
            guard let bundle = input.appBundleID else { return false }
            return targets.contains(bundle)
        case .windowTitleRegex(let regex):
            guard let title = input.windowTitle else { return false }
            let range = NSRange(title.startIndex..., in: title)
            return regex.firstMatch(in: title, range: range) != nil
        case .windowTitleContains(let needle):
            guard let title = input.windowTitle else { return false }
            return title.range(of: needle, options: .caseInsensitive) != nil
        case .any(let predicates):
            return predicates.contains { $0.evaluate(against: input) }
        case .all(let predicates):
            return predicates.allSatisfy { $0.evaluate(against: input) }
        case .not(let predicate):
            return !predicate.evaluate(against: input)
        }
    }

    /// Translate a `*`-only glob into a regex. Conservative: `?` and `[…]`
    /// are not honoured (the rules grammar in INSTRUCTIONS.md only documents
    /// `*`).
    static func matches(glob: String, value: String) -> Bool {
        var pattern = "^"
        for ch in glob {
            if ch == "*" {
                pattern += ".*"
            } else if "\\^$.|?+()[]{}".contains(ch) {
                pattern += "\\\(ch)"
            } else {
                pattern.append(ch)
            }
        }
        pattern += "$"
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(value.startIndex..., in: value)
        return regex.firstMatch(in: value, range: range) != nil
    }
}
