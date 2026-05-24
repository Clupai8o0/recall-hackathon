// SPDX-License-Identifier: AGPL-3.0-or-later
import Darwin
import Foundation
import RecallCore

// MARK: - Power sampling via powermetrics

/// Wraps a `powermetrics` subprocess that samples CPU+GPU+ANE package power for
/// the lifetime of a measured window. Requires root: either run the whole
/// `recallctl` under sudo (`geteuid() == 0`) or have a cached sudo credential
/// (`sudo -n`). When neither holds, `start()` returns false and the caller
/// reports energy as unavailable.
final class PowerSampler {
    struct Reading {
        let avgCombinedMW: Double
        let peakCombinedMW: Double
        let avgCPUmW: Double
        let avgGPUmW: Double
        let avgANEmW: Double
        let samples: Int
    }

    private var process: Process?
    private var outHandle: FileHandle?
    private var outURL: URL?

    @discardableResult
    func start(intervalMs: Int = 500) -> Bool {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("recall-pm-\(UUID().uuidString).txt")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: url) else { return false }

        let p = Process()
        let pmArgs = ["--samplers", "cpu_power", "-i", "\(intervalMs)", "-n", "100000"]
        if geteuid() == 0 {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/powermetrics")
            p.arguments = pmArgs
        } else {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
            p.arguments = ["-n", "/usr/bin/powermetrics"] + pmArgs
        }
        p.standardOutput = handle
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
        } catch {
            try? handle.close()
            return false
        }
        // Catch immediate failure (sudo -n with no cached credential exits fast).
        usleep(700_000)
        if !p.isRunning {
            try? handle.close()
            return false
        }
        self.process = p
        self.outHandle = handle
        self.outURL = url
        return true
    }

    func stop() -> Reading? {
        guard let p = process, let url = outURL else { return nil }
        if p.isRunning { p.terminate() }
        p.waitUntilExit()
        try? outHandle?.close()
        process = nil
        outHandle = nil
        let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        try? FileManager.default.removeItem(at: url)
        return Self.parse(text)
    }

    static func measureIdle(seconds: Double) -> Reading? {
        let sampler = PowerSampler()
        guard sampler.start() else { return nil }
        Thread.sleep(forTimeInterval: seconds)
        return sampler.stop()
    }

    /// True if power sampling is possible right now (root, or cached sudo).
    static func probe() -> Bool {
        if geteuid() == 0 { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/sudo")
        p.arguments = ["-n", "/usr/bin/true"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
        } catch {
            return false
        }
        return p.terminationStatus == 0
    }

    static func parse(_ text: String) -> Reading? {
        var combined: [Double] = []
        var cpu: [Double] = []
        var gpu: [Double] = []
        var ane: [Double] = []
        for raw in text.split(separator: "\n") {
            let line = String(raw)
            if line.contains("Combined Power"), let v = mw(line) {
                combined.append(v)
            } else if line.contains("CPU Power:"), let v = mw(line) {
                cpu.append(v)
            } else if line.contains("GPU Power:"), let v = mw(line) {
                gpu.append(v)
            } else if line.contains("ANE Power:"), let v = mw(line) {
                ane.append(v)
            }
        }
        if combined.isEmpty {
            // Older formats omit the combined line — synthesise from parts.
            let n = max(cpu.count, max(gpu.count, ane.count))
            guard n > 0 else { return nil }
            let perSampleSum = mean(cpu) + mean(gpu) + mean(ane)
            return Reading(
                avgCombinedMW: perSampleSum, peakCombinedMW: perSampleSum,
                avgCPUmW: mean(cpu), avgGPUmW: mean(gpu), avgANEmW: mean(ane), samples: n
            )
        }
        return Reading(
            avgCombinedMW: mean(combined),
            peakCombinedMW: combined.max() ?? 0,
            avgCPUmW: mean(cpu), avgGPUmW: mean(gpu), avgANEmW: mean(ane),
            samples: combined.count
        )
    }

    private static func mw(_ line: String) -> Double? {
        if let v = number(line, unit: "mW") { return v }
        if let v = number(line, unit: "W") { return v * 1000 }
        return nil
    }

    private static func number(_ line: String, unit: String) -> Double? {
        guard let re = try? NSRegularExpression(pattern: "([0-9]+(?:\\.[0-9]+)?)\\s*" + unit + "\\b")
        else { return nil }
        let ns = line as NSString
        guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return Double(ns.substring(with: m.range(at: 1)))
    }

    private static func mean(_ xs: [Double]) -> Double {
        xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count)
    }
}

// MARK: - Machine / battery environment

enum BenchEnv {
    struct Snapshot {
        let machine: String
        let cores: Int
        let onBattery: Bool
        let batteryPct: Int?
        let batteryWh: Double
        let batteryWhAssumed: Bool
    }

    static func snapshot() -> Snapshot {
        let (wh, assumed) = batteryWh()
        return Snapshot(
            machine: sysctl("machdep.cpu.brand_string") ?? sysctl("hw.model") ?? "Mac",
            cores: Int(sysctl("hw.ncpu") ?? "0") ?? 0,
            onBattery: onBatteryNow(),
            batteryPct: batteryPercent(),
            batteryWh: wh,
            batteryWhAssumed: assumed
        )
    }

    static func batteryPercent() -> Int? {
        firstInt(in: runShell("/usr/bin/pmset", ["-g", "batt"]), pattern: "(\\d+)%")
    }

    static func onBatteryNow() -> Bool {
        runShell("/usr/bin/pmset", ["-g", "batt"]).contains("Battery Power")
    }

    /// Battery capacity in watt-hours, from IORegistry (mAh × mV). Falls back to
    /// a labelled assumption if the keys aren't present or look implausible.
    static func batteryWh() -> (Double, Bool) {
        let io = runShell("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery"])
        let mAh =
            firstInt(in: io, pattern: "\"AppleRawMaxCapacity\"\\s*=\\s*(\\d+)")
            ?? firstInt(in: io, pattern: "\"NominalChargeCapacity\"\\s*=\\s*(\\d+)")
        let mV = firstInt(in: io, pattern: "\"Voltage\"\\s*=\\s*(\\d+)")
        if let mAh, let mV {
            let wh = Double(mAh) * Double(mV) / 1_000_000
            if wh >= 30 && wh <= 140 { return (wh, false) }
        }
        return (72, true)
    }

    /// Summed resident size (KB) of all `ollama` processes — best-effort; on
    /// Apple Silicon some model weights live in unified GPU memory not counted
    /// in RSS, so treat this as a floor.
    static func ollamaRSSkB() -> Int {
        let out = runShell("/bin/ps", ["-axo", "rss=,comm="])
        var total = 0
        for line in out.split(separator: "\n") where line.lowercased().contains("ollama") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let rss = Int(trimmed.prefix(while: { $0.isNumber })) { total += rss }
        }
        return total
    }

    private static func sysctl(_ key: String) -> String? {
        let out = runShell("/usr/sbin/sysctl", ["-n", key]).trimmingCharacters(in: .whitespacesAndNewlines)
        return out.isEmpty ? nil : out
    }

    private static func firstInt(in text: String, pattern: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = re.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return Int(ns.substring(with: m.range(at: 1)))
    }
}

func runShell(_ launch: String, _ args: [String]) -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: launch)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do {
        try p.run()
    } catch {
        return ""
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
}

func printErr(_ s: String) {
    FileHandle.standardError.write(Data((s + "\n").utf8))
}

func percentile(_ xs: [Double], _ p: Double) -> Double {
    guard !xs.isEmpty else { return 0 }
    let sorted = xs.sorted()
    let idx = Int((p / 100 * Double(sorted.count - 1)).rounded())
    return sorted[min(max(idx, 0), sorted.count - 1)]
}

func mean(_ xs: [Double]) -> Double {
    xs.isEmpty ? 0 : xs.reduce(0, +) / Double(xs.count)
}
