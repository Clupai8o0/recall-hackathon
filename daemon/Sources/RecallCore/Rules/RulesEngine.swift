// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import Yams

public struct InstructionsConfig: Sendable {
    public let version: Int
    public let exclusions: ExclusionRules
    public let significanceRules: [SignificanceRule]
    public let retention: RetentionEvaluator
    /// Seconds between screenshots. Sourced from `capture.interval_seconds`.
    public let captureIntervalSeconds: Double
}

public struct ExclusionRules: Sendable {
    public let appBundleIDs: Set<String>
    public let appBundleGlobs: [String]
    public let windowTitleRegexes: [NSRegularExpression]

    public init(
        appBundleIDs: Set<String> = [],
        appBundleGlobs: [String] = [],
        windowTitleRegexes: [NSRegularExpression] = []
    ) {
        self.appBundleIDs = appBundleIDs
        self.appBundleGlobs = appBundleGlobs
        self.windowTitleRegexes = windowTitleRegexes
    }
}

/// Config block for LLM-based significance scoring or extraction (LM2).
public struct LLMRuleConfig: Sendable {
    public let model: String
    public let prompt: String

    public init(model: String, prompt: String) {
        self.model = model
        self.prompt = prompt
    }
}

public struct SignificanceRule: Sendable {
    public let name: String
    public let predicate: Predicate
    /// Static score. `nil` when the rule uses `llm_significance` instead.
    public let score: Double?
    /// Present when `llm_significance` is specified in YAML (LM2).
    public let llmSignificance: LLMRuleConfig?
    /// Present when `llm_extract` is specified in YAML (LM2).
    public let llmExtract: LLMRuleConfig?

    public init(
        name: String,
        predicate: Predicate,
        score: Double? = nil,
        llmSignificance: LLMRuleConfig? = nil,
        llmExtract: LLMRuleConfig? = nil
    ) {
        self.name = name
        self.predicate = predicate
        self.score = score
        self.llmSignificance = llmSignificance
        self.llmExtract = llmExtract
    }
}

public enum RulesError: Error, CustomStringConvertible {
    case unsupportedVersion(Int)
    case malformed(String)
    case noBundledDefault

    public var description: String {
        switch self {
        case .unsupportedVersion(let v):
            return "instructions.yaml version \(v) is not supported (this build supports version 1)"
        case .malformed(let reason):
            return "instructions.yaml is malformed: \(reason)"
        case .noBundledDefault:
            return "default_instructions.yaml is missing from the RecallCore bundle"
        }
    }
}

/// Loads + validates `instructions.yaml`, exposes the parsed
/// configuration, and answers the predicates the pipeline needs.
public final class RulesEngine {
    public private(set) var config: InstructionsConfig

    public init(config: InstructionsConfig) {
        self.config = config
    }

    /// URL of the bundled default YAML, if it exists in the module bundle.
    public static var bundledDefaultURL: URL? {
        Bundle.module.url(forResource: "default_instructions", withExtension: "yaml")
    }

    /// Load the bundled default rules. Used on first launch when
    /// `~/.../instructions.yaml` does not yet exist.
    public static func loadBundledDefault() throws -> RulesEngine {
        guard let url = bundledDefaultURL else {
            throw RulesError.noBundledDefault
        }
        let yaml = try String(contentsOf: url, encoding: .utf8)
        return try load(yaml: yaml)
    }

    public static func load(from url: URL) throws -> RulesEngine {
        let yaml = try String(contentsOf: url, encoding: .utf8)
        return try load(yaml: yaml)
    }

    /// Reload config from `url`. On parse failure the existing config is
    /// kept so the daemon never stops capturing due to a transient edit.
    public func reload(from url: URL) {
        guard let engine = try? Self.load(from: url) else { return }
        config = engine.config
    }

    public static func load(yaml: String) throws -> RulesEngine {
        let raw = try Yams.load(yaml: yaml) as? [String: Any] ?? [:]
        let config = try parse(raw)
        return RulesEngine(config: config)
    }

    /// True if Recall is permitted to capture this app/window. Frames that
    /// fail this check never enter the pipeline.
    public func shouldCapture(bundleID: String?, windowTitle: String?) -> Bool {
        if let bundle = bundleID {
            if config.exclusions.appBundleIDs.contains(bundle) { return false }
            for glob in config.exclusions.appBundleGlobs
            where Predicate.matches(glob: glob, value: bundle) {
                return false
            }
        }
        if let title = windowTitle {
            let range = NSRange(title.startIndex..., in: title)
            for regex in config.exclusions.windowTitleRegexes
            where regex.firstMatch(in: title, range: range) != nil {
                return false
            }
        }
        return true
    }

    /// Soft score for a frame. First matching rule wins; an absent
    /// catch-all means unmatched frames score 0. LLM-significance rules
    /// report their static fallback score (0.5) here; the Pipeline asks
    /// Ollama separately when a rule has `llmSignificance` set (LM2).
    public func score(bundleID: String?, windowTitle: String?) -> Double {
        let input = PredicateInput(appBundleID: bundleID, windowTitle: windowTitle)
        for rule in config.significanceRules where rule.predicate.evaluate(against: input) {
            return rule.score ?? (rule.llmSignificance != nil ? 0.5 : 0)
        }
        return 0
    }

    /// Return the first matching rule that has an `llmExtract` config, if any.
    public func llmExtractRule(bundleID: String?, windowTitle: String?) -> LLMRuleConfig? {
        let input = PredicateInput(appBundleID: bundleID, windowTitle: windowTitle)
        for rule in config.significanceRules where rule.predicate.evaluate(against: input) {
            if let cfg = rule.llmExtract { return cfg }
        }
        return nil
    }

    // MARK: - Parsing

    private static func parse(_ root: [String: Any]) throws -> InstructionsConfig {
        let version = (root["version"] as? Int) ?? 1
        guard version == 1 else {
            throw RulesError.unsupportedVersion(version)
        }
        let exclusions = parseExclusions(root["exclusions"] as? [String: Any] ?? [:])
        let significance = parseSignificance(root["significance"] as? [String: Any] ?? [:])
        let retention = parseRetention(root["retention"])
        let captureSection = root["capture"] as? [String: Any] ?? [:]
        let captureInterval: Double
        if let d = captureSection["interval_seconds"] as? Double {
            captureInterval = d
        } else if let i = captureSection["interval_seconds"] as? Int {
            captureInterval = Double(i)
        } else {
            captureInterval = 10
        }
        return InstructionsConfig(
            version: version,
            exclusions: exclusions,
            significanceRules: significance,
            retention: retention,
            captureIntervalSeconds: captureInterval
        )
    }

    private static func parseExclusions(_ section: [String: Any]) -> ExclusionRules {
        var ids = Set<String>()
        var globs: [String] = []
        for entry in (section["apps"] as? [[String: Any]]) ?? [] {
            if let id = entry["bundle_id"] as? String { ids.insert(id) }
            if let g = entry["bundle_id_glob"] as? String { globs.append(g) }
        }
        var regexes: [NSRegularExpression] = []
        for entry in (section["windows"] as? [[String: Any]]) ?? [] {
            if let pattern = entry["title_regex"] as? String,
                let regex = try? NSRegularExpression(pattern: pattern)
            {
                regexes.append(regex)
            }
        }
        return ExclusionRules(
            appBundleIDs: ids,
            appBundleGlobs: globs,
            windowTitleRegexes: regexes
        )
    }

    private static func parseSignificance(_ section: [String: Any]) -> [SignificanceRule] {
        guard let entries = section["rules"] as? [[String: Any]] else { return [] }
        return entries.compactMap { entry in
            guard
                let name = entry["name"] as? String,
                let when = entry["when"]
            else { return nil }
            let score: Double?
            if let d = entry["score"] as? Double {
                score = d
            } else if let i = entry["score"] as? Int {
                score = Double(i)
            } else {
                score = nil
            }
            guard let predicate = parsePredicate(when) else { return nil }
            let llmSig = parseLLMRuleConfig(entry["llm_significance"])
            let llmExt = parseLLMRuleConfig(entry["llm_extract"])
            // A rule must have at least a score or an LLM config.
            guard score != nil || llmSig != nil || llmExt != nil else { return nil }
            return SignificanceRule(
                name: name,
                predicate: predicate,
                score: score,
                llmSignificance: llmSig,
                llmExtract: llmExt
            )
        }
    }

    private static func parseLLMRuleConfig(_ value: Any?) -> LLMRuleConfig? {
        guard let dict = value as? [String: Any],
            let model = dict["model"] as? String,
            let prompt = dict["prompt"] as? String
        else { return nil }
        return LLMRuleConfig(model: model, prompt: prompt)
    }

    private static func parsePredicate(_ value: Any) -> Predicate? {
        if let s = value as? String, s == "always" { return .always }
        guard let dict = value as? [String: Any] else { return nil }
        // The predicate dictionary has exactly one operator key per node.
        // Pick a deterministic order so behaviour is stable.
        for key in dict.keys.sorted() {
            guard let v = dict[key] else { continue }
            if let predicate = parseOperator(key: key, value: v) {
                return predicate
            }
        }
        return nil
    }

    private static func parseOperator(key: String, value: Any) -> Predicate? {
        switch key {
        case "any":
            guard let list = value as? [Any] else { return nil }
            return .any(list.compactMap(parsePredicate))
        case "all":
            guard let list = value as? [Any] else { return nil }
            return .all(list.compactMap(parsePredicate))
        case "not":
            return parsePredicate(value).map(Predicate.not)
        case "always":
            return .always
        case "app.bundle_id":
            return (value as? String).map(Predicate.appBundleID)
        case "app.bundle_id_glob":
            return (value as? String).map(Predicate.appBundleGlob)
        case "app.bundle_id_in":
            return (value as? [String]).map(Predicate.appBundleIn)
        case "window.title_regex":
            guard let pattern = value as? String,
                let regex = try? NSRegularExpression(pattern: pattern)
            else { return nil }
            return .windowTitleRegex(regex)
        case "window.title_contains":
            return (value as? String).map(Predicate.windowTitleContains)
        default:
            return nil
        }
    }

    private static func parseRetention(_ value: Any?) -> RetentionEvaluator {
        guard let entries = value as? [[String: Any]] else { return .default }
        var rules: [RetentionRule] = []
        var fallback: RetentionPolicy = .discard
        for entry in entries {
            if let cond = entry["if"] as? String,
                let actionString = entry["action"] as? String,
                let policy = RetentionPolicy(rawValue: actionString),
                let threshold = parseScoreCondition(cond)
            {
                rules.append(RetentionRule(scoreThreshold: threshold, action: policy))
            } else if entry["else"] != nil,
                let actionString = entry["action"] as? String,
                let policy = RetentionPolicy(rawValue: actionString)
            {
                fallback = policy
            }
        }
        if rules.isEmpty { return RetentionEvaluator(rules: [], fallback: fallback) }
        return RetentionEvaluator(rules: rules, fallback: fallback)
    }

    /// Parse `"score >= 0.3"` (only `>=` is supported in Phase 2).
    private static func parseScoreCondition(_ s: String) -> Double? {
        let trimmed = s.replacingOccurrences(of: " ", with: "")
        guard trimmed.hasPrefix("score>=") else { return nil }
        return Double(trimmed.dropFirst("score>=".count))
    }
}
