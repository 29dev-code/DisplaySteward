import AppKit
import Combine
import DisplayStewardCore
import SwiftUI

/// AppKit application delegate.
///
/// DisplaySteward is a plain single-window app (visible in the Dock, no menu
/// bar item): launching it opens the main window with screens, scenes and
/// automation options. Closing that window quits the app unless an automation
/// rule is enabled — those rules are the only thing that needs the app to stay
/// resident, and while resident the Dock icon brings the window back.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel.shared
    private var mainWindow: NSWindow?
    private var previewWindow: NSWindow?
    private var previewMode = false

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let preview = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW"] {
            previewMode = true
            AppModel.shared.startPreview()
            showPreviewWindow(mode: preview)
            return
        }

        buildMainMenu()
        AppModel.shared.start()
        showMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    /// Closing the only window ends the app, unless a background automation
    /// rule needs it to keep running. Displays stay exactly as configured.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        guard !previewMode else { return false }
        return !model.requiresBackgroundResident
    }

    /// Clicking the Dock icon while running in the background brings the
    /// window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !previewMode else { return true }
        showMainWindow()
        return false
    }

    // MARK: Main menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 DisplaySteward", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 DisplaySteward", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 DisplaySteward", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "文件")
        let closeItem = NSMenuItem(title: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        closeItem.target = nil
        fileMenu.addItem(closeItem)
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: Main window

    private func showMainWindow() {
        if mainWindow == nil {
            mainWindow = makeMainWindow()
        }
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    private func makeMainWindow() -> NSWindow {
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

    // MARK: Development preview (`DISPLAYSTEWARD_PREVIEW=main`)

    /// Renders the main window content in a regular window for visual
    /// inspection during development.
    private func showPreviewWindow(mode: String) {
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

    /// The view has to exist in a window first: before a hosting view is
    /// attached to a window its `fittingSize` is not reliable for
    /// content-sized layouts.
    private func fittedSize(of view: NSView) -> NSSize {
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        return NSSize(width: max(size.width, 1), height: max(size.height, 1))
    }
}
