import AppKit
import Combine
import DisplayStewardCore
import SwiftUI

/// AppKit application delegate.
///
/// DisplaySteward is a regular app (visible in the Dock) with a status item in
/// the menu bar. The control panel lives in a popover anchored to the status
/// item; clicking the Dock icon or reopening the app brings it back on screen,
/// and a fresh launch shows it right away so double-clicking the app gives
/// immediate feedback.
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let model = AppModel.shared
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var previewWindow: NSWindow?
    private var displayIconCancellable: AnyCancellable?
    private var lastPopoverClose = Date.distantPast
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
        setUpStatusItem()
        setUpPopover()
        AppModel.shared.start()

        // A user-initiated launch (double-click in Finder, `open`) should show
        // the panel, not just add a menu bar icon.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            self?.showPanel()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppModel.shared.shutdown()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Clicking the Dock icon or reopening the app brings the panel back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !previewMode else { return true }
        if let settingsWindow, settingsWindow.isVisible { return true }
        showPanel()
        return false
    }

    // MARK: Main menu (only shown while the app is active)

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 DisplaySteward", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings(_:)), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 DisplaySteward", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 DisplaySteward", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: Status item

    private static func menuBarImage(connectedCount: Int) -> NSImage? {
        let name = connectedCount >= 2 ? "display.2" : "display"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "DisplaySteward")
        image?.isTemplate = true
        return image
    }

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = Self.menuBarImage(connectedCount: model.displays.filter(\.isConnected).count)
            button.toolTip = "DisplaySteward"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
        }
        statusItem = item
        displayIconCancellable = model.$displays
            .receive(on: RunLoop.main)
            .sink { [weak self] displays in
                self?.statusItem?.button?.image = Self.menuBarImage(connectedCount: displays.filter(\.isConnected).count)
            }
    }

    // MARK: Panel (popover)

    private func setUpPopover() {
        let hosting = NSHostingController(
            rootView: MenuBarView(model: model, onOpenSettings: { [weak self] in self?.openSettings() })
        )
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        togglePanel()
    }

    private func togglePanel() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // Clicking the status item while the transient popover is open first
        // closes the popover (mouse-down) and then delivers this click on
        // mouse-up — don't immediately reopen it in that case.
        guard Date().timeIntervalSince(lastPopoverClose) > 0.12 else { return }
        showPanel()
    }

    func popoverDidClose(_ notification: Notification) {
        lastPopoverClose = Date()
    }

    private func showPanel() {
        // If the status item is pushed off screen (overflowing menu bar), fall
        // back to the Settings window so the user always sees something.
        guard let button = statusItem?.button,
              let window = button.window,
              NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) else {
            openSettings()
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: Settings window

    @objc private func menuOpenSettings(_ sender: Any?) {
        openSettings()
    }

    private func openSettings() {
        if popover.isShown { popover.performClose(nil) }
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(model: model))
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = ""
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.contentViewController = hosting
            let size = fittedSize(of: hosting.view)
            window.setContentSize(size)
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// The window has to exist first: before a hosting view is attached to a
    /// window its `fittingSize` is not reliable for content-sized layouts.
    private func fittedSize(of view: NSView) -> NSSize {
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        return NSSize(width: max(size.width, 1), height: max(size.height, 1))
    }

    // MARK: Development preview (`DISPLAYSTEWARD_PREVIEW=menu|settings`)

    /// Renders the popover or Settings view in a regular window for visual
    /// inspection during development.
    private func showPreviewWindow(mode: String) {
        let root: AnyView
        if mode == "settings" {
            root = AnyView(SettingsView(model: AppModel.shared))
        } else {
            root = AnyView(MenuBarView(model: AppModel.shared, onOpenSettings: { [weak self] in self?.openSettings() }))
        }
        let hosting = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 600),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = mode == "settings" ? "DisplaySteward 设置" : "DisplaySteward"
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
}
