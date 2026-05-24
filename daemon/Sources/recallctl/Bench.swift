// SPDX-License-Identifier: AGPL-3.0-or-later
import Darwin
import Foundation
import RecallCore

// MARK: - Public entry point

/// `recallctl bench` — runs the screen-capture understanding pipeline across the
/// three `ExtractorPreset` models over a fixed 1-hour fixture set and reports
/// reasoning quality, latency, throughput, memory, and energy/battery cost.
///
/// Power is sampled with `powermetrics` (root). Run the whole command under
/// sudo for real package-power numbers:
///     sudo recallctl bench --report /tmp/recall-bench.md
/// Without root it still reports latency, throughput, quality and a battery-%
/// delta; only the watt/energy figures are marked unavailable.
func handleBench(_ args: [String]) async {
    var options = BenchOptions()
    var i = 0
    while i < args.count {
        switch args[i] {
        case "--models":
            i += 1
            options.presets = (args[safe: i] ?? "").split(separator: ",")
                .compactMap { ExtractorPreset(rawValue: String($0).trimmingCharacters(in: .whitespaces)) }
        case "--frames":
            i += 1
            options.frameLimit = args[safe: i].flatMap(Int.init)
        case "--quick":
            options.frameLimit = 8
        case "--interval":
            i += 1
            options.captureInterval = args[safe: i].flatMap(Double.init) ?? options.captureInterval
        case "--battery-floor":
            i += 1
            options.batteryFloor = args[safe: i].flatMap(Int.init) ?? options.batteryFloor
        case "--report":
            i += 1
            options.reportPath = args[safe: i]
        case "--endpoint":
            i += 1
            options.endpoint = args[safe: i].flatMap(URL.init(string:)) ?? options.endpoint
        case "help", "--help", "-h":
            printBenchUsage()
            return
        default:
            break
        }
        i += 1
    }
    if options.presets.isEmpty { options.presets = ExtractorPreset.allCases }

    await BenchRunner(options: options).run()
}

func printBenchUsage() {
    print(
        """
        usage: recallctl bench [flags]

        Runs the capture-understanding pipeline across the 3 capture-model presets
        over a fixed 1-hour developer-session fixture, measuring per-frame task
        extraction + an hourly reasoning digest, with latency / throughput / memory
        / energy metrics per model.

        flags:
          --models <a,b,c>     Subset of presets: efficient,balanced,quality (default: all 3).
          --frames N           Cap frames per model (default: all 21 fixtures).
          --quick              Shorthand for --frames 8.
          --interval S         Capture interval to project battery drain against (default: 10).
          --battery-floor P    Abort a model run if on battery and charge <= P% (default: 15).
          --report PATH        Also write the full markdown report to PATH.
          --endpoint URL       Ollama generate endpoint (default: 127.0.0.1:11434).

        For real watt/energy numbers run the whole command as root:
          sudo recallctl bench --report /tmp/recall-bench.md
        """
    )
}

// MARK: - Options & result types

struct BenchOptions {
    var presets: [ExtractorPreset] = []
    var frameLimit: Int?
    var captureInterval: Double = 10
    var batteryFloor: Int = 15
    var reportPath: String?
    var endpoint = URL(string: "http://127.0.0.1:11434/api/generate")!
}

struct FrameResult {
    let minute: Int
    let latencyS: Double
    let timings: OllamaClient.Timings
    let title: String?
    let parsedOK: Bool
    let relevant: Bool
}

struct ModelMetrics {
    let preset: ExtractorPreset
    var available: Bool
    var aborted: Bool
    var note: String?
    var coldLoadS: Double?
    var frames: [FrameResult]
    var framePower: PowerSampler.Reading?
    var frameWindowS: Double
    var digest: HourlyDigest?
    var digestLatencyS: Double
    var digestTimings: OllamaClient.Timings
    var digestPower: PowerSampler.Reading?
    var peakOllamaRSSkB: Int
    var batteryStart: Int?
    var batteryEnd: Int?
}

// MARK: - Runner

struct BenchRunner {
    let options: BenchOptions

    func run() async {
        let fixtures: [BenchFixture] = {
            if let limit = options.frameLimit { return Array(BenchFixtures.hour.prefix(limit)) }
            return BenchFixtures.hour
        }()
        let client = OllamaClient(endpoint: options.endpoint, timeout: 300)
        let env = BenchEnv.snapshot()

        // Which of the requested presets are actually installed?
        let installed = await installedModels()
        let onBattery = env.onBattery

        printErr("recall bench — \(env.machine), \(onBattery ? "on battery \(env.batteryPct.map { "\($0)%" } ?? "")" : "on AC")")
        printErr("powermetrics: \(PowerSampler.probe() ? "available (root)" : "unavailable — run under sudo for energy numbers")")
        printErr("models requested: \(options.presets.map(\.modelName).joined(separator: ", "))")
        printErr("fixtures: \(fixtures.count) frames + 1 hourly digest per model\n")

        // Idle baseline so we can report the *marginal* power of inference.
        printErr("measuring idle baseline power (3s)…")
        let idle = PowerSampler.measureIdle(seconds: 3)
        if let idle { printErr(String(format: "idle package power: %.2f W\n", idle.avgCombinedMW / 1000)) }

        var all: [ModelMetrics] = []
        for preset in options.presets {
            guard installed.contains(where: { $0.hasPrefix(preset.modelName) }) else {
                printErr("⚠︎ \(preset.displayName) (\(preset.modelName)) not installed — skipping. Run: \(preset.pullCommand)")
                all.append(emptyMetrics(preset, available: false, note: "not installed — run `\(preset.pullCommand)`"))
                continue
            }
            printErr("▶ \(preset.displayName) — \(preset.modelName)")
            let m = await runModel(preset, fixtures: fixtures, client: client, onBattery: onBattery)
            all.append(m)
            printErr("")
        }

        let report = BenchReport.build(metrics: all, idle: idle, env: env, options: options)
        print(report)
        if let path = options.reportPath {
            try? report.write(toFile: path, atomically: true, encoding: .utf8)
            printErr("\nreport written to \(path)")
        }
    }

    private func runModel(
        _ preset: ExtractorPreset,
        fixtures: [BenchFixture],
        client: OllamaClient,
        onBattery: Bool
    ) async -> ModelMetrics {
        // Free memory first: unload any other resident model so a big model
        // (e.g. 32b on a 24 GB machine) has room to load.
        unloadOthers(keeping: preset.modelName)

        // Warm up so the timed frames don't pay the (one-time) model-load cost;
        // capture that load duration separately as the cold-start figure.
        var coldLoadS: Double?
        do {
            let warm = try await client.generate(
                model: preset.modelName,
                prompt: "Reply with exactly one word: ready.",
                options: ["temperature": 0]
            )
            coldLoadS = warm.timings.loadSeconds
            printErr(String(format: "  cold load: %.1fs", coldLoadS ?? 0))
        } catch {
            printErr("  ✗ model failed to load: \(error)")
            return emptyMetrics(preset, available: false, note: "failed to load: \(error)")
        }

        let reasoning = OllamaClient.isReasoningModel(preset.modelName)
        let batteryStart = BenchEnv.batteryPercent()
        var recentTitles: [String] = []
        var results: [FrameResult] = []
        var peakRSS = 0
        var aborted = false

        let frameSampler = PowerSampler()
        _ = frameSampler.start()
        let loopStart = Date()
        for (idx, fx) in fixtures.enumerated() {
            if onBattery, let b = BenchEnv.batteryPercent(), b <= options.batteryFloor {
                printErr("  ⚠︎ battery \(b)% ≤ floor \(options.batteryFloor)% — aborting run early")
                aborted = true
                break
            }
            let prompt = Self.framePrompt(fx, recent: recentTitles)
            let t0 = Date()
            var title: String?
            var timings = OllamaClient.Timings()
            do {
                let resp = try await client.generate(
                    model: preset.modelName, prompt: prompt, json: true,
                    think: reasoning ? false : nil,
                    options: ["temperature": 0, "seed": 7]
                )
                timings = resp.timings
                title = Self.parseTitle(resp.text)
            } catch {
                title = nil
            }
            let dt = Date().timeIntervalSince(t0)
            if let title, !title.isEmpty {
                recentTitles.append(title)
                if recentTitles.count > 5 { recentTitles.removeFirst() }
            }
            let relevant =
                title.map { t in
                    let lower = t.lowercased()
                    return fx.expectedKeywords.contains { lower.contains($0.lowercased()) }
                } ?? false
            results.append(
                FrameResult(
                    minute: fx.minute, latencyS: dt, timings: timings,
                    title: title, parsedOK: (title != nil), relevant: relevant
                )
            )
            peakRSS = max(peakRSS, BenchEnv.ollamaRSSkB())
            printErr("  [\(idx + 1)/\(fixtures.count)] " + String(format: "%5.1fs", dt) + "  " + (title ?? "—"))
        }
        let frameWindowS = Date().timeIntervalSince(loopStart)
        let framePower = frameSampler.stop()

        // Hourly digest — the reasoning-over-an-hour test. Always reasons over
        // the full fixture hour, even when --frames capped the per-frame loop.
        let captures = BenchFixtures.hour.map { Self.capture(from: $0) }
        let digestPrompt = ActivityDigester.buildPrompt(captures: ActivityDigester.sample(captures))
        let digestSampler = PowerSampler()
        _ = digestSampler.start()
        let d0 = Date()
        var digest: HourlyDigest?
        var digestTimings = OllamaClient.Timings()
        do {
            let resp = try await client.generate(
                model: preset.modelName, prompt: digestPrompt, json: true,
                think: reasoning ? false : nil,
                options: ["temperature": 0, "seed": 7]
            )
            digestTimings = resp.timings
            digest = ActivityDigester.parse(resp.text, model: preset.modelName, captures: captures)
        } catch {
            printErr("  ✗ digest failed: \(error)")
        }
        let digestLatencyS = Date().timeIntervalSince(d0)
        let digestPower = digestSampler.stop()
        peakRSS = max(peakRSS, BenchEnv.ollamaRSSkB())
        printErr("  digest: " + String(format: "%.1fs", digestLatencyS) + " — " + (digest?.focus ?? "—"))

        return ModelMetrics(
            preset: preset, available: true, aborted: aborted,
            note: aborted ? "partial run — battery floor reached" : nil,
            coldLoadS: coldLoadS,
            frames: results, framePower: framePower, frameWindowS: frameWindowS,
            digest: digest, digestLatencyS: digestLatencyS, digestTimings: digestTimings,
            digestPower: digestPower, peakOllamaRSSkB: peakRSS,
            batteryStart: batteryStart, batteryEnd: BenchEnv.batteryPercent()
        )
    }

    private func emptyMetrics(_ preset: ExtractorPreset, available: Bool, note: String? = nil) -> ModelMetrics {
        ModelMetrics(
            preset: preset, available: available, aborted: false, note: note, coldLoadS: nil,
            frames: [], framePower: nil, frameWindowS: 0, digest: nil,
            digestLatencyS: 0, digestTimings: .init(), digestPower: nil,
            peakOllamaRSSkB: 0, batteryStart: nil, batteryEnd: nil
        )
    }

    /// Unload every resident Ollama model except `model`, then wait until the
    /// server has actually released them, so a large model (e.g. 32b on 24 GB)
    /// has room to load instead of timing out under memory pressure.
    private func unloadOthers(keeping model: String) {
        let others = loadedModels().filter { $0 != model }
        guard !others.isEmpty else { return }
        for name in others { _ = ollama(["stop", name]) }
        // `ollama stop` returns before memory is reclaimed; poll until gone.
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 1.0)
            if loadedModels().allSatisfy({ $0 == model }) { break }
        }
    }

    private func loadedModels() -> [String] {
        ollama(["ps"]).split(separator: "\n").dropFirst().compactMap {
            $0.split(separator: " ").first.map(String.init)
        }
    }

    /// Absolute path to the `ollama` binary — a spawned process can't rely on an
    /// inherited PATH including Homebrew's bin.
    private static let ollamaPath: String = {
        for candidate in ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"]
        where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        let which = runShell("/usr/bin/which", ["ollama"]).trimmingCharacters(in: .whitespacesAndNewlines)
        return which.isEmpty ? "ollama" : which
    }()

    private func ollama(_ args: [String]) -> String {
        runShell(Self.ollamaPath, args)
    }

    // The exact production per-frame prompt, so the benchmark exercises the
    // same extraction the live daemon uses.
    static func framePrompt(_ fx: BenchFixture, recent: [String]) -> String {
        let recentContext = recent.isEmpty ? "none" : recent.joined(separator: "; ")
        return LLMExtractor.Config.defaultPromptTemplate
            .replacingOccurrences(of: "{{app}}", with: fx.app)
            .replacingOccurrences(of: "{{window}}", with: fx.window)
            .replacingOccurrences(of: "{{recent}}", with: recentContext)
            .replacingOccurrences(of: "{{ocr}}", with: fx.ocr)
    }

    static func parseTitle(_ text: String) -> String? {
        guard let data = text.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        guard let title = obj["title"] as? String, !title.trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        return title
    }

    static func capture(from fx: BenchFixture) -> CaptureSummary {
        // Anchor the session to "an hour ago" so digest timestamps read sensibly.
        let base = Date().addingTimeInterval(-3600)
        return CaptureSummary(
            timestamp: base.addingTimeInterval(Double(fx.minute) * 60),
            appBundle: fx.app, windowTitle: fx.window, text: fx.ocr
        )
    }

    private func installedModels() async -> [String] {
        let discovery = OllamaDiscovery()
        await discovery.probe()
        if case .available(let models) = await discovery.state { return models }
        return []
    }
}
