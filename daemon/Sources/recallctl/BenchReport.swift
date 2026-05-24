// SPDX-License-Identifier: AGPL-3.0-or-later
import Foundation
import RecallCore

/// Turns the raw per-model metrics into a markdown report: a cross-model
/// comparison table, then a per-model breakdown including the actual hourly
/// digest (the reasoning-quality output) and every per-frame title.
enum BenchReport {
    struct Derived {
        let preset: ExtractorPreset
        let available: Bool
        let aborted: Bool
        var note: String?
        var frameCount = 0
        var parsedOK = 0
        var relevant = 0
        var latMean = 0.0, latP50 = 0.0, latP95 = 0.0, latMin = 0.0, latMax = 0.0
        var tokPerSec = 0.0
        var avgEvalTokens = 0.0
        var avgPromptTokens = 0.0
        var coldLoadS: Double?
        var frameAvgW: Double?
        var frameMarginalW: Double?
        var framePeakW: Double?
        var perFrameMWh: Double?
        var perFrameMarginalMWh: Double?
        var drainContinuousPctPerHr: Double?
        var drainAtIntervalPctPerHr: Double?
        var digestLatencyS = 0.0
        var digestTokPerSec = 0.0
        var digestAvgW: Double?
        var digestEnergyMWh: Double?
        var peakRSSMB = 0.0
        var batteryDelta: Int?
    }

    static func build(
        metrics: [ModelMetrics], idle: PowerSampler.Reading?,
        env: BenchEnv.Snapshot, options: BenchOptions
    ) -> String {
        let idleMW = idle?.avgCombinedMW ?? 0
        let framesPerHour = 3600.0 / options.captureInterval
        let derived = metrics.map {
            derive($0, idleMW: idleMW, batteryWh: env.batteryWh, framesPerHour: framesPerHour)
        }

        var out = "# Recall capture-understanding benchmark\n\n"
        out += "- Date: \(iso(Date()))\n"
        out += "- Machine: \(env.machine) (\(env.cores) cores)\n"
        out += "- Power source: \(env.onBattery ? "battery" : "AC")"
        if let p = env.batteryPct { out += " \(p)%" }
        out += "; battery capacity ≈ \(f1(env.batteryWh)) Wh\(env.batteryWhAssumed ? " (assumed)" : "")\n"
        out +=
            "- powermetrics: "
            + (PowerSampler.probe()
                ? "root — package power measured"
                : "not root — energy figures unavailable; re-run `sudo recallctl bench`") + "\n"
        if let idle {
            out +=
                "- Idle package power: \(f2(idle.avgCombinedMW / 1000)) W "
                + "(subtracted to give the *marginal* cost of inference)\n"
        }
        out +=
            "- Fixtures: fixed \(BenchFixtures.hour.count)-frame developer session; "
            + "battery projections assume one capture every \(f0(options.captureInterval))s "
            + "(\(f0(framesPerHour)) frames/hour)\n"
        out +=
            "- Per-frame prompt = production task-extraction prompt; "
            + "digest prompt reasons over the whole hour.\n\n"

        // Comparison table.
        out += "## Cross-model comparison\n\n"
        out +=
            "| Model | Frame p50 | Frame p95 | Tok/s | Title relevance | Pkg power | Marginal | Energy/frame | Batt drain @\(f0(options.captureInterval))s | Digest |\n"
        out += "|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|\n"
        for d in derived {
            guard d.available else {
                let reason = (d.note ?? "unavailable")
                    .replacingOccurrences(of: "|", with: "/")
                    .replacingOccurrences(of: "`", with: "")
                out += "| \(d.preset.displayName) `\(d.preset.modelName)` | _\(reason)_ |  |  |  |  |  |  |  |  |\n"
                continue
            }
            out +=
                "| \(d.preset.displayName) `\(d.preset.modelName)` "
                + "| \(f1(d.latP50))s | \(f1(d.latP95))s "
                + "| \(f1(d.tokPerSec)) "
                + "| \(pct(d.relevant, d.frameCount)) "
                + "| \(optW(d.frameAvgW)) | \(optW(d.frameMarginalW)) "
                + "| \(optMWh(d.perFrameMarginalMWh)) "
                + "| \(optPct(d.drainAtIntervalPctPerHr)) "
                + "| \(f1(d.digestLatencyS))s |\n"
        }
        out += "\n_Marginal = power above idle baseline. Energy/frame and battery drain use the marginal figure (idle power is spent whether or not capture runs)._\n\n"

        // Per-model detail.
        for (m, d) in zip(metrics, derived) {
            out += detail(m, d, env: env, options: options)
        }

        out += "## How to read this\n\n"
        out += "- **Title relevance** — share of frames whose extracted task title overlapped the fixture's expected keywords (a coarse correctness proxy; read the titles below to judge quality).\n"
        out += "- **Tok/s** — Ollama's own generation throughput (output tokens ÷ eval time).\n"
        out += "- **Energy/frame** — marginal package energy per captured frame; multiply by frames/hour for the hourly cost.\n"
        out += "- **Battery drain** — projected % of this battery consumed per hour of capture at the stated interval, from marginal energy.\n"
        out += "- **Digest** — the hourly reasoning pass; its text under each model is the real test of reasoning strength.\n"
        return out
    }

    // MARK: - Derivation

    private static func derive(
        _ m: ModelMetrics, idleMW: Double, batteryWh: Double, framesPerHour: Double
    ) -> Derived {
        var d = Derived(preset: m.preset, available: m.available, aborted: m.aborted)
        d.note = m.note
        guard m.available, !m.frames.isEmpty else { return d }

        d.frameCount = m.frames.count
        d.parsedOK = m.frames.filter(\.parsedOK).count
        d.relevant = m.frames.filter(\.relevant).count
        let lats = m.frames.map(\.latencyS)
        d.latMean = mean(lats)
        d.latP50 = percentile(lats, 50)
        d.latP95 = percentile(lats, 95)
        d.latMin = lats.min() ?? 0
        d.latMax = lats.max() ?? 0
        d.tokPerSec = mean(m.frames.compactMap { $0.timings.tokensPerSecond })
        d.avgEvalTokens = mean(m.frames.compactMap { $0.timings.evalCount.map(Double.init) })
        d.avgPromptTokens = mean(m.frames.compactMap { $0.timings.promptEvalCount.map(Double.init) })
        d.coldLoadS = m.coldLoadS
        d.peakRSSMB = Double(m.peakOllamaRSSkB) / 1024
        if let s = m.batteryStart, let e = m.batteryEnd { d.batteryDelta = s - e }

        if let power = m.framePower, m.frameWindowS > 0 {
            let avgW = power.avgCombinedMW / 1000
            let marginalW = max(0, power.avgCombinedMW - idleMW) / 1000
            d.frameAvgW = avgW
            d.frameMarginalW = marginalW
            d.framePeakW = power.peakCombinedMW / 1000
            let hours = m.frameWindowS / 3600
            d.perFrameMWh = avgW * hours * 1000 / Double(d.frameCount)
            d.perFrameMarginalMWh = marginalW * hours * 1000 / Double(d.frameCount)
            d.drainContinuousPctPerHr = avgW / batteryWh * 100
            if let perFrameMarg = d.perFrameMarginalMWh {
                d.drainAtIntervalPctPerHr =
                    (perFrameMarg * framesPerHour) / (batteryWh * 1000) * 100
            }
        }

        d.digestLatencyS = m.digestLatencyS
        d.digestTokPerSec = m.digestTimings.tokensPerSecond ?? 0
        if let power = m.digestPower, m.digestLatencyS > 0 {
            let avgW = power.avgCombinedMW / 1000
            d.digestAvgW = avgW
            d.digestEnergyMWh = avgW * (m.digestLatencyS / 3600) * 1000
        }
        return d
    }

    // MARK: - Per-model detail section

    private static func detail(
        _ m: ModelMetrics, _ d: Derived, env: BenchEnv.Snapshot, options: BenchOptions
    ) -> String {
        var out = "## \(m.preset.displayName) — `\(m.preset.modelName)`\n\n"
        guard m.available else {
            out += "_\(m.note ?? "Unavailable.")_\n\n"
            return out
        }
        if m.aborted {
            out += "> ⚠︎ Run aborted early (battery floor reached); figures reflect a partial run.\n\n"
        }

        out += "**Performance**\n\n"
        out += "- Cold model load: \(d.coldLoadS.map { f1($0) + " s" } ?? "—")\n"
        out +=
            "- Per-frame latency: mean \(f1(d.latMean))s · p50 \(f1(d.latP50))s · "
            + "p95 \(f1(d.latP95))s · min \(f1(d.latMin))s · max \(f1(d.latMax))s\n"
        out +=
            "- Throughput: \(f1(d.tokPerSec)) tok/s "
            + "(avg \(f0(d.avgEvalTokens)) output, \(f0(d.avgPromptTokens)) prompt tokens)\n"
        out +=
            "- Extraction: \(d.parsedOK)/\(d.frameCount) parsed, "
            + "\(d.relevant)/\(d.frameCount) relevant (\(pct(d.relevant, d.frameCount)))\n"
        out += "- Peak ollama RSS: \(f0(d.peakRSSMB)) MB\n\n"

        out += "**Energy & battery**\n\n"
        if d.frameAvgW != nil {
            out +=
                "- Frame package power: avg \(optW(d.frameAvgW)) · marginal \(optW(d.frameMarginalW)) · peak \(optW(d.framePeakW))\n"
            out +=
                "- Energy per frame: \(optMWh(d.perFrameMWh)) total · \(optMWh(d.perFrameMarginalMWh)) marginal\n"
            out += "- Hourly cost @ \(f0(options.captureInterval))s capture: "
            if let perFrameMarg = d.perFrameMarginalMWh {
                out += "\(f1(perFrameMarg * 3600 / options.captureInterval)) mWh/hr → "
            }
            out += "\(optPct(d.drainAtIntervalPctPerHr)) of battery/hr\n"
            out += "- If pinned (continuous inference): \(optPct(d.drainContinuousPctPerHr)) of battery/hr\n"
            out += "- Digest energy: \(optMWh(d.digestEnergyMWh)) at \(optW(d.digestAvgW))\n"
        } else {
            out += "- Not measured (powermetrics needs root — re-run `sudo recallctl bench`).\n"
        }
        if let delta = d.batteryDelta {
            out += "- Observed battery change over this model's run: \(delta > 0 ? "−\(delta)" : "\(-delta)")% (coarse; 1% granularity)\n"
        }
        out += "\n"

        // The reasoning output.
        out += "**Hourly digest (reasoning over the session)**\n\n"
        if let digest = m.digest {
            out += "> \(digest.summary)\n\n"
            out += "- Focus: \(digest.focus ?? "—")\n"
            if !digest.threads.isEmpty {
                out += "- Threads:\n"
                for t in digest.threads {
                    let mins = t.minutes.map { " (\($0) min)" } ?? ""
                    let det = t.detail.map { " — \($0)" } ?? ""
                    out += "  - \(t.task)\(mins)\(det)\n"
                }
            }
            if !digest.nextActions.isEmpty {
                out += "- Suggested next actions:\n"
                for a in digest.nextActions { out += "  - \(a)\n" }
            }
            out += "- Digest latency: \(f1(d.digestLatencyS))s at \(f1(d.digestTokPerSec)) tok/s\n"
        } else {
            out += "_Digest generation failed._\n"
        }
        out += "\n"

        // Every per-frame title, for eyeballing extraction quality.
        out += "<details><summary>Per-frame extracted titles</summary>\n\n"
        out += "| min | expected keywords | extracted title | hit |\n|--:|---|---|:--:|\n"
        for f in m.frames {
            let fixture = BenchFixtures.hour.first { $0.minute == f.minute }
            let expected = fixture?.expectedKeywords.prefix(3).joined(separator: ", ") ?? ""
            let title = (f.title ?? "—").replacingOccurrences(of: "|", with: "\\|")
            out += "| \(f.minute) | \(expected) | \(title) | \(f.relevant ? "✓" : "·") |\n"
        }
        out += "\n</details>\n\n"
        return out
    }

    // MARK: - Formatting

    private static func iso(_ date: Date) -> String {
        let f = ISO8601DateFormatter()
        return f.string(from: date)
    }
    private static func f0(_ x: Double) -> String { String(format: "%.0f", x) }
    private static func f1(_ x: Double) -> String { String(format: "%.1f", x) }
    private static func f2(_ x: Double) -> String { String(format: "%.2f", x) }
    private static func pct(_ n: Int, _ total: Int) -> String {
        total == 0 ? "—" : "\(Int((Double(n) / Double(total) * 100).rounded()))%"
    }
    private static func optW(_ x: Double?) -> String { x.map { f2($0) + " W" } ?? "—" }
    private static func optMWh(_ x: Double?) -> String { x.map { f2($0) + " mWh" } ?? "—" }
    private static func optPct(_ x: Double?) -> String { x.map { f1($0) + "%" } ?? "—" }
}
