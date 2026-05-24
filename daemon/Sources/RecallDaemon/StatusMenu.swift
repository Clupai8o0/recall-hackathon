// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit
import RecallCore

@MainActor
final class StatusMenu: NSObject {
    static let defaultWebURL = "http://localhost:3000/app"

    private let coordinator: CaptureCoordinator
    private let vaultURL: URL
    private let pauseItem: NSMenuItem
    private let openWeb: () -> Void
    private let copyAPIToken: () -> Void
    private(set) var menu: NSMenu

    init(
        coordinator: CaptureCoordinator,
        vaultURL: URL,
        openWeb: @escaping () -> Void = {},
        copyAPIToken: @escaping () -> Void = {}
    ) {
        self.coordinator = coordinator
        self.vaultURL = vaultURL
        self.openWeb = openWeb
        self.copyAPIToken = copyAPIToken
        menu = NSMenu()
        pauseItem = NSMenuItem(
            title: "Pause Capture",
            action: #selector(pauseResumeTapped),
            keyEquivalent: ""
        )
        super.init()

        pauseItem.target = self
        menu.addItem(pauseItem)
        menu.addItem(makeItem(title: "Open Web Tracker", selector: #selector(openWebTapped)))
        menu.addItem(makeItem(title: "Copy API Token", selector: #selector(copyAPITokenTapped)))
        menu.addItem(.separator())
        menu.addItem(makeItem(title: "Open Vault Folder", selector: #selector(openVaultTapped)))
        menu.addItem(
            makeItem(title: "Screen Recording Settings…", selector: #selector(openScreenCaptureTapped))
        )
        menu.addItem(.separator())
        menu.addItem(
            NSMenuItem(
                title: "Quit Recall",
                action: #selector(NSApplication.terminate(_:)),
                keyEquivalent: "q"
            )
        )
        refreshPauseTitle()
    }

    func refreshPauseTitle() {
        switch coordinator.state {
        case .capturing:
            pauseItem.title = "Pause Capture"
            pauseItem.isEnabled = true
        case .paused:
            pauseItem.title = "Resume Capture"
            pauseItem.isEnabled = true
        case .stopped:
            pauseItem.title = "Start Capture"
            pauseItem.isEnabled = true
        case .error:
            pauseItem.title = "Capture (error — check permissions)"
            pauseItem.isEnabled = false
        }
    }

    @objc
    private func pauseResumeTapped() {
        switch coordinator.state {
        case .capturing: coordinator.pause()
        case .paused: coordinator.resume()
        case .stopped: coordinator.start()
        case .error: break
        }
        refreshPauseTitle()
    }

    @objc
    private func openWebTapped() {
        openWeb()
    }

    @objc
    private func copyAPITokenTapped() {
        copyAPIToken()
    }

    @objc
    private func openVaultTapped() {
        try? FileManager.default.createDirectory(
            at: vaultURL,
            withIntermediateDirectories: true
        )
        NSWorkspace.shared.open(vaultURL)
    }

    @objc
    private func openScreenCaptureTapped() {
        if let url = PermissionsCheck.screenCaptureSettingsURL as URL? {
            NSWorkspace.shared.open(url)
        }
    }

    private func makeItem(title: String, selector: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        return item
    }
}
