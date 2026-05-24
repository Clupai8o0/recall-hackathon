// SPDX-License-Identifier: AGPL-3.0-or-later
import Darwin
import Foundation
import RecallCore

enum SingleInstance {
    static var lockURL: URL {
        VaultLocator.applicationSupportDirectory
            .appendingPathComponent("Recall", isDirectory: true)
            .appendingPathComponent("recall.pid", isDirectory: false)
    }

    static func claim() {
        let url = lockURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let existing = readPID(at: url), existing != getpid() {
            if processName(of: existing)?.hasPrefix("RecallDaemon") == true {
                NSLog("Recall: terminating prior instance pid=%d", existing)
                terminate(pid: existing)
            }
        }
        let myPID = String(getpid())
        try? myPID.write(to: url, atomically: true, encoding: .utf8)
    }

    static func release() {
        let url = lockURL
        if let pid = readPID(at: url), pid == getpid() {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private static func readPID(at url: URL) -> pid_t? {
        guard let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return pid_t(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func processName(of pid: pid_t) -> String? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        let result: Int32 = mib.withUnsafeMutableBufferPointer { buf in
            sysctl(buf.baseAddress, UInt32(buf.count), &info, &size, nil, 0)
        }
        guard result == 0, size > 0 else { return nil }
        let commSize = MemoryLayout.size(ofValue: info.kp_proc.p_comm)
        return withUnsafePointer(to: &info.kp_proc.p_comm) { ptr -> String in
            ptr.withMemoryRebound(to: CChar.self, capacity: commSize) {
                String(cString: $0)
            }
        }
    }

    private static func terminate(pid: pid_t) {
        _ = kill(pid, SIGTERM)
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            if kill(pid, 0) != 0 { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        _ = kill(pid, SIGKILL)
        Thread.sleep(forTimeInterval: 0.2)
    }
}
