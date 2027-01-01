import Foundation

/// Crash-recovery watchdog.
///
/// The menu bar app is a single executable with two modes: launched normally it
/// starts the SwiftUI app; launched by itself (or by a leftover parent) with
/// `--watchdog <token>` it becomes the watchdog instead — no AppKit or SwiftUI
/// is set up. The parent keeps the write end of this process's stdin pipe, so
/// `readDataToEndOfFile()` blocks until the app exits, crashes or is killed.
/// Only when the token still matches the state file does it restore the parked
/// displays, so a stale watchdog never interferes with a newer session.
public enum Watchdog {
    /// Returns the token when `arguments` request watchdog mode, otherwise nil.
    public static func requestedToken(in arguments: [String]) -> String? {
        guard let flagIndex = arguments.firstIndex(of: "--watchdog"),
              flagIndex + 1 < arguments.count else {
            return nil
        }
        let token = arguments[flagIndex + 1]
        return token.isEmpty ? nil : token
    }

    /// Blocks until stdin closes (the app is gone), then restores parked displays.
    public static func run(token: String) -> Never {
        let store = StateStore()
        _ = FileHandle.standardInput.readDataToEndOfFile()

        let state = store.load()
        if state.watchdogToken == token {
            let service = DisplayService(stateStore: store)
            _ = service.restoreParked()
            store.mutate { state in
                if state.watchdogToken == token { state.watchdogToken = nil }
                state.activeSceneID = nil
            }
        }
        exit(0)
    }
}
