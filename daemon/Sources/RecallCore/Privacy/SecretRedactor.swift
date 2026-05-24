// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation

/// Scrubs likely secrets out of OCR text before it is sent anywhere off-device
/// (e.g. a cloud extractor). Two confidence bands:
///
///   - **high** — a definite secret (API key, private key, JWT, a labelled
///     password/token, an OTP/CVV/card). Callers should keep these frames
///     **local** rather than send a redacted version, since their mere presence
///     means the screen is sensitive.
///   - **low**  — a high-entropy token that *might* be a secret (or a benign
///     hash/id). Redacted in place; safe to still send.
///
/// This is best-effort defence in depth, not a guarantee: it catches the
/// high-signal, structured secrets but cannot catch every free-text leak. Pair
/// it with app-level capture exclusions (the rules engine) for real coverage.
public struct SecretRedactor: Sendable {
    public static let placeholder = "[REDACTED]"

    public struct Result: Sendable, Equatable {
        public let clean: String
        public let redactionCount: Int
        /// A definite secret was found — caller should prefer local processing.
        public let highConfidence: Bool
        public let categories: Set<String>

        public init(clean: String, redactionCount: Int, highConfidence: Bool, categories: Set<String>) {
            self.clean = clean
            self.redactionCount = redactionCount
            self.highConfidence = highConfidence
            self.categories = categories
        }
    }

    public init() {}

    /// A labelled regex rule. `high` marks a definite-secret category.
    private struct Rule {
        let category: String
        let pattern: String
        let options: NSRegularExpression.Options
        let high: Bool
    }

    private static let rules: [Rule] = [
        // Definite secrets (high confidence).
        Rule(
            category: "private-key",
            pattern: "-----BEGIN [A-Z ]*PRIVATE KEY-----[\\s\\S]*?-----END [A-Z ]*PRIVATE KEY-----",
            options: [], high: true
        ),
        Rule(category: "jwt", pattern: "eyJ[A-Za-z0-9_-]{6,}\\.eyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9_-]{6,}", options: [], high: true),
        Rule(category: "google-key", pattern: "AIza[0-9A-Za-z_-]{35}", options: [], high: true),
        Rule(category: "openai-key", pattern: "sk-[A-Za-z0-9_-]{20,}", options: [], high: true),
        Rule(category: "stripe-key", pattern: "sk_(live|test)_[0-9A-Za-z]{16,}", options: [], high: true),
        Rule(category: "github-token", pattern: "gh[pousr]_[A-Za-z0-9]{20,}", options: [], high: true),
        Rule(category: "aws-key", pattern: "AKIA[0-9A-Z]{16}", options: [], high: true),
        Rule(category: "slack-token", pattern: "xox[baprs]-[A-Za-z0-9-]{10,}", options: [], high: true),
        Rule(category: "bearer", pattern: "(?i)bearer\\s+[A-Za-z0-9._~+/=-]{16,}", options: [], high: true),
        // Labelled secrets (high confidence): "password: …", "api_key=…", etc.
        Rule(
            category: "labelled-secret",
            pattern: "(?i)(password|passwd|pwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret|private[_-]?key)\\s*[:=]\\s*\\S+",
            options: [], high: true
        ),
        Rule(category: "cvv", pattern: "(?i)\\b(cvv|cvc|cvv2)\\b\\s*[:=]?\\s*\\d{3,4}", options: [], high: true),
        Rule(
            category: "otp",
            pattern: "(?i)(otp|verification code|one[ -]?time (code|password|passcode)|2fa code|auth(?:entication)? code)\\D{0,24}\\d{4,8}",
            options: [], high: true
        ),
        // US Social Security number (dashed/spaced, or labelled).
        Rule(category: "ssn", pattern: "\\b\\d{3}[ -]\\d{2}[ -]\\d{4}\\b", options: [], high: true),
        Rule(
            category: "ssn",
            pattern: "(?i)\\b(ssn|social security)\\b\\D{0,12}\\d{3}[ -]?\\d{2}[ -]?\\d{4}",
            options: [], high: true
        ),
        // IBAN: 2-letter country + 2 check digits + 11–30 alphanumerics.
        Rule(category: "iban", pattern: "\\b[A-Z]{2}\\d{2}[A-Z0-9]{11,30}\\b", options: [], high: true),
        // Labelled bank routing / account numbers.
        Rule(
            category: "bank-account",
            pattern: "(?i)\\b(routing|account|acct|sort\\s*code|swift|bic)\\s*(number|no|num|#)?\\s*[:#]?\\s*[A-Z0-9-]{6,17}",
            options: [], high: true
        ),
    ]

    public func redact(_ text: String) -> Result {
        var working = text
        var count = 0
        var categories: Set<String> = []
        var high = false

        for rule in Self.rules {
            guard
                let regex = try? NSRegularExpression(pattern: rule.pattern, options: rule.options)
            else { continue }
            let range = NSRange(working.startIndex..., in: working)
            let matches = regex.numberOfMatches(in: working, range: range)
            guard matches > 0 else { continue }
            working = regex.stringByReplacingMatches(
                in: working, range: NSRange(working.startIndex..., in: working),
                withTemplate: Self.placeholder
            )
            count += matches
            categories.insert(rule.category)
            if rule.high { high = true }
        }

        // Credit-card numbers, validated with Luhn to cut false positives.
        let (afterCards, cardHits) = redactCreditCards(in: working)
        if cardHits > 0 {
            working = afterCards
            count += cardHits
            categories.insert("credit-card")
            high = true
        }

        // High-entropy standalone tokens (unknown key formats) — low confidence.
        let (afterEntropy, entropyHits) = redactHighEntropyTokens(in: working)
        if entropyHits > 0 {
            working = afterEntropy
            count += entropyHits
            categories.insert("high-entropy")
        }

        return Result(clean: working, redactionCount: count, highConfidence: high, categories: categories)
    }

    /// Convenience: does the text contain a definite (high-confidence) secret?
    public func containsHighConfidenceSecret(_ text: String) -> Bool {
        redact(text).highConfidence
    }

    // MARK: - Credit cards (Luhn)

    private func redactCreditCards(in text: String) -> (String, Int) {
        guard let regex = try? NSRegularExpression(pattern: "\\b(?:\\d[ -]?){13,19}\\b") else {
            return (text, 0)
        }
        let ns = text as NSString
        var result = ""
        var lastEnd = 0
        var hits = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let token = ns.substring(with: match.range)
            let digits = token.filter(\.isNumber)
            result += ns.substring(with: NSRange(location: lastEnd, length: match.range.location - lastEnd))
            if digits.count >= 13, digits.count <= 19, luhnValid(digits) {
                result += Self.placeholder
                hits += 1
            } else {
                result += token
            }
            lastEnd = match.range.location + match.range.length
        }
        result += ns.substring(from: lastEnd)
        return (result, hits)
    }

    private func luhnValid(_ digits: String) -> Bool {
        var sum = 0
        var alternate = false
        for ch in digits.reversed() {
            guard var d = ch.wholeNumberValue else { return false }
            if alternate {
                d *= 2
                if d > 9 { d -= 9 }
            }
            sum += d
            alternate.toggle()
        }
        return sum % 10 == 0
    }

    // MARK: - Entropy

    private func redactHighEntropyTokens(in text: String) -> (String, Int) {
        let separators = CharacterSet(charactersIn: " \t\n\r\"'`(){}[]<>,;")
        let tokens = text.components(separatedBy: separators)
        var hits = 0
        var working = text
        var seen: Set<String> = []
        for token in tokens where token.count >= 24 {
            guard !seen.contains(token), Self.placeholder != token else { continue }
            if looksLikeSecretToken(token) {
                working = working.replacingOccurrences(of: token, with: Self.placeholder)
                seen.insert(token)
                hits += 1
            }
        }
        return (working, hits)
    }

    private func looksLikeSecretToken(_ token: String) -> Bool {
        // Skip URLs / file paths / dotted identifiers — common benign long strings.
        if token.contains("/") || token.contains("\\") || token.contains("://") { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_+-=")
        if token.unicodeScalars.contains(where: { !allowed.contains($0) }) { return false }
        let hasLetter = token.contains { $0.isLetter }
        let hasDigit = token.contains { $0.isNumber }
        guard hasLetter, hasDigit else { return false }  // random keys mix both
        return shannonEntropy(token) >= 4.0
    }

    private func shannonEntropy(_ s: String) -> Double {
        guard !s.isEmpty else { return 0 }
        var freq: [Character: Int] = [:]
        for ch in s { freq[ch, default: 0] += 1 }
        let len = Double(s.count)
        return freq.values.reduce(0.0) { acc, c in
            let p = Double(c) / len
            return acc - p * log2(p)
        }
    }
}
