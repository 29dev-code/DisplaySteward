import Foundation

// MARK: - Stored preferences

/// App preferences backed by `UserDefaults`. Runtime display state (parked
/// displays, known names) lives in `StateStore` instead, because it is shared
/// with the watchdog process.
final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    private enum Key {
        static let desiredParked = "desiredParkedDisplayIDs"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.desiredParked: [String](),
        ])
    }

    /// IDs of displays the user chose to switch off. Remembered across sleep
    /// so the built-in wake behaviour knows what to park again, independent of
    /// what the system did to the screens meanwhile.
    var desiredParkedDisplayIDs: [String] {
        get { defaults.stringArray(forKey: Key.desiredParked) ?? [] }
        set { defaults.set(newValue, forKey: Key.desiredParked) }
    }
}
