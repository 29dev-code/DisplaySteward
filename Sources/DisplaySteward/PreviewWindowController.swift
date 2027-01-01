import AppKit
import SwiftUI

/// Development-only preview (`DISPLAYSTEWARD_PREVIEW=main`): renders the main
/// window content in a regular window so the layout can be inspected and dumped
/// as PNG without enabling safeguards or the watchdog.
final class PreviewWindowController {
    private var window: NSWindow?

    func show(mode: String) {
        let hosting = NSHostingView(rootView: MainContentView(model: AppModel.shared)
            .frame(width: WindowMetrics.windowWidth)
            .background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: WindowMetrics.windowWidth, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "DisplaySteward"
        window.isRestorable = false
        if let appearance = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_APPEARANCE"] {
            window.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        window.contentView = hosting
        window.setContentSize(fittedSize(of: hosting))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.window = window

        if let snapshotPath = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                self?.writeSnapshot(of: window, to: snapshotPath)
                if ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_EXIT"] == "1" {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    private func writeSnapshot(of window: NSWindow, to path: String) {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return }
        view.cacheDisplay(in: bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
    }

    /// The view has to exist in a window first: before a hosting view is
    /// attached to a window its `fittingSize` is not reliable for
    /// content-sized layouts.
    private func fittedSize(of view: NSView) -> NSSize {
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        return NSSize(width: max(size.width, 1), height: max(size.height, 1))
    }
}
