// SPDX-License-Identifier: AGPL-3.0-or-later
import AppKit

/// Owns the menu-bar status item and renders capture state.
final class StatusItemController {
    enum State {
        case idle
        case capturing
        case paused
        case error
    }

    private let statusItem: NSStatusItem

    private(set) var state: State = .idle

    init() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        apply(state: .idle)
    }

    func set(state newState: State) {
        state = newState
        apply(state: newState)
    }

    var button: NSStatusBarButton? { statusItem.button }

    var menu: NSMenu? {
        get { statusItem.menu }
        set { statusItem.menu = newValue }
    }

    private func apply(state: State) {
        guard let button = statusItem.button else { return }
        let render = renderConfiguration(for: state)
        let symbolConfig = NSImage.SymbolConfiguration(paletteColors: [render.color])
            .applying(.init(pointSize: 14, weight: .semibold))
        let image = NSImage(
            systemSymbolName: render.symbolName,
            accessibilityDescription: "Recall: \(render.label)"
        )?.withSymbolConfiguration(symbolConfig)
        image?.isTemplate = false
        button.image = image
        button.toolTip = "Recall — \(render.label)"
    }

    private struct Render {
        let symbolName: String
        let color: NSColor
        let label: String
    }

    private func renderConfiguration(for state: State) -> Render {
        switch state {
        case .idle:
            return Render(symbolName: "circle.dashed", color: .secondaryLabelColor, label: "idle")
        case .capturing:
            return Render(symbolName: "record.circle.fill", color: .systemGreen, label: "capturing")
        case .paused:
            return Render(symbolName: "pause.circle.fill", color: .systemYellow, label: "paused")
        case .error:
            return Render(
                symbolName: "exclamationmark.triangle.fill",
                color: .systemRed,
                label: "error — check Screen Recording"
            )
        }
    }
}
