import AppKit

/// AppKit application delegate.
///
/// DisplaySteward is a single-window app. While its window is open it is a
/// regular Dock app with a normal menu bar; closing the window drops it into
/// accessory mode (no Dock icon, no menu bar) while the built-in safeguards
/// keep running in the background. Launching the app again brings the window
/// back.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = AppModel.shared
    private lazy var mainWindowController = MainWindowController(model: model)
    private let previewWindowController = PreviewWindowController()
    private var previewMode = false

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let preview = ProcessInfo.processInfo.environment["DISPLAYSTEWARD_PREVIEW"] {
            previewMode = true
            model.startPreview()
            previewWindowController.show(mode: preview)
            return
        }

        MainMenu.install()
        model.start()
        showMainWindow()
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }

    /// Closing the window keeps the app running in the background for its
    /// built-in safeguards. Displays stay exactly as configured.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// Launching the app again while it sits in the background brings the
    /// window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !previewMode else { return true }
        showMainWindow()
        return false
    }

    private func showMainWindow() {
        mainWindowController.show()
    }
}
