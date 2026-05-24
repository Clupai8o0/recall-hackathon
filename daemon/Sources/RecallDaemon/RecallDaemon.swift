// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import RecallCore

@main
enum RecallDaemonMain {
    /// Strong reference — `NSApplication.delegate` is weak.
    private static var delegate: DaemonDelegate?

    static func main() {
        SingleInstance.claim()
        let app = NSApplication.shared
        let daemonDelegate = DaemonDelegate()
        delegate = daemonDelegate
        app.delegate = daemonDelegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
