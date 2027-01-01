import AppKit
import SwiftUI

/// Owns the single main window: sizes it to fit its content on roomy displays
/// and to scroll on shorter ones, and drops the app back into accessory mode
/// (no Dock icon, no menu bar) when the window closes while the background
/// safeguards keep running.
final class MainWindowController: NSObject, NSWindowDelegate {
    private let model: AppModel
    private var window: NSWindow?

    init(model: AppModel) {
        self.model = model
        super.init()
    }

    /// Shows (creating it on first use) and focuses the main window.
    func show() {
        NSApp.setActivationPolicy(.regular)
        if window == nil {
            window = makeWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    // MARK: NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        // The app keeps running for its built-in safeguards. Without a window
        // there is nothing to click in the Dock or menu bar, so hide both.
        NSApp.setActivationPolicy(.accessory)
    }

    // MARK: Window construction

    private func makeWindow() -> NSWindow {
        // Measure the natural content height first so the window fits its
        // content on roomy displays and scrolls on shorter ones.
        let hosting = NSHostingController(rootView: AnyView(MainContentView(model: model)))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: WindowMetrics.windowWidth, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DisplaySteward"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.minSize = NSSize(width: WindowMetrics.windowWidth, height: 460)
        window.delegate = self
        window.contentViewController = hosting

        hosting.view.layoutSubtreeIfNeeded()
        let fitted = hosting.view.fittingSize
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visibleHeight = screen?.visibleFrame.height ?? 900
        let maxContentHeight = max(420, visibleHeight - 56)
        let contentHeight = min(max(fitted.height, 420), maxContentHeight)

        hosting.rootView = AnyView(MainWindowView(model: model))

        let contentRect = NSRect(x: 0, y: 0, width: WindowMetrics.windowWidth, height: contentHeight)
        var frame = window.frameRect(forContentRect: contentRect)
        if let screen {
            frame.origin.x = screen.visibleFrame.midX - frame.width / 2
            frame.origin.y = screen.visibleFrame.midY - frame.height / 2
        }
        window.setFrame(frame, display: false)
        return window
    }
}
