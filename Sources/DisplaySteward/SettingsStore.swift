import Foundation

// MARK: - Stored preferences

/// App preferences backed by `UserDefaults`. Runtime display state (parked
/// displays, active scene, known names) lives in `StateStore` instead, because
/// it is shared with the watchdog process.
final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    private enum Key {
        static let autoDisconnect = "autoDisconnectBuiltinOnExternal"
        static let autoRestore = "autoRestoreBuiltinOnUnplug"
        static let reapplyWake = "reapplySceneAfterWake"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Every background rule starts off: by default the app is a plain
        // on-demand window that quits as soon as it is closed. Turning on any
        // rule below opts into running in the background.
        defaults.register(defaults: [
            Key.autoDisconnect: false,
            Key.autoRestore: false,
            Key.reapplyWake: false,
        ])
    }

    var autoDisconnectBuiltinOnExternal: Bool {
        get { defaults.bool(forKey: Key.autoDisconnect) }
        set { defaults.set(newValue, forKey: Key.autoDisconnect) }
    }

    var autoRestoreBuiltinOnUnplug: Bool {
        get { defaults.bool(forKey: Key.autoRestore) }
        set { defaults.set(newValue, forKey: Key.autoRestore) }
    }

    var reapplySceneAfterWake: Bool {
        get { defaults.bool(forKey: Key.reapplyWake) }
        set { defaults.set(newValue, forKey: Key.reapplyWake) }
    }
}
