import AppKit
import DisplayStewardCore
import SwiftUI

/// Menu bar app. Started from `DisplayStewardEntry.main()` so that the same
/// binary can also serve as the `--watchdog` helper process.
struct DisplayStewardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(model: model)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)

        Window("DisplaySteward 设置", id: "settings") {
            SettingsView(model: model)
        }
        .windowResizability(.contentSize)
        .defaultPosition(.center)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var previewWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let previewMode = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW"]
        NSApp.setActivationPolicy(previewMode == nil ? .accessory : .regular)

        if let previewMode {
            AppModel.shared.startPreview()
            showPreviewWindow(mode: previewMode)
        } else {
            AppModel.shared.start()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Renders the popover or Settings view in a regular window for visual
    /// inspection during development (`DISPLAYSTEWARD_PREVIEW=menu|settings`).
    private func showPreviewWindow(mode: String) {
        let root: AnyView
        if mode == "settings" {
            root = AnyView(SettingsView(model: AppModel.shared))
        } else {
            root = AnyView(MenuBarView(model: AppModel.shared))
        }
        let hosting = NSHostingView(rootView: root)
        let size = hosting.fittingSize
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = mode == "settings" ? "DisplaySteward 设置" : "DisplaySteward"
        if let appearance = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_APPEARANCE"] {
            window.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua)
        }
        window.contentView = hosting
        window.setContentSize(size)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        previewWindow = window

        if let snapshotPath = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let view = window.contentView {
                    view.layoutSubtreeIfNeeded()
                    let bounds = view.bounds
                    if let rep = view.bitmapImageRepForCachingDisplay(in: bounds) {
                        view.cacheDisplay(in: bounds, to: rep)
                        if let data = rep.representation(using: .png, properties: [:]) {
                            try? data.write(to: URL(fileURLWithPath: snapshotPath))
                        }
                    }
                }
                if ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW_EXIT"] == "1" {
                    NSApp.terminate(nil)
                }
            }
        }
    }
}
