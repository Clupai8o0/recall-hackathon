// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import RecallCore

@main
enum RecallDaemonMain {
    static func main() {
        SingleInstance.claim()
        let app = NSApplication.shared
        app.delegate = DaemonDelegate()
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
