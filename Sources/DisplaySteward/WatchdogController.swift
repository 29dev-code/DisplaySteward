import DisplayStewardCore
import Foundation

/// Launches and disarms the crash-recovery helper: the same executable started
/// again with `--watchdog <token>`, blocked on the read end of a pipe owned by
/// this process.
///
/// The helper's token is stored in the shared state file. Releasing the
/// watchdog on a normal quit clears the token first, then closes the pipe, so
/// the helper wakes up, sees a mismatched token and exits without touching the
/// displays. If the app crashes or is killed instead, the helper sees EOF
/// while its token still matches and restores the parked displays.
final class WatchdogController {
    private let stateStore: StateStore
    private var process: Process?
    private var pipe: Pipe?
    private var token: String?

    init(stateStore: StateStore) {
        self.stateStore = stateStore
    }

    /// Spawns the helper process and records its token in the shared state.
    func start() {
        let token = UUID().uuidString
        self.token = token
        stateStore.mutate { $0.watchdogToken = token }

        // The same executable doubles as the watchdog: `--watchdog <token>`
        // makes it block on stdin without starting AppKit/SwiftUI. It inherits
        // `-psn_…` style arguments from LaunchServices, so the flag is looked
        // up by name.
        guard let executable = Bundle.main.executableURL else {
            relinquishToken()
            return
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["--watchdog", token]
        let pipe = Pipe()
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            self.process = process
            self.pipe = pipe
        } catch {
            relinquishToken()
        }
    }

    /// Disarms and detaches the helper for a normal quit.
    func release() {
        relinquishToken()
        if let pipe {
            try? pipe.fileHandleForWriting.close()
        }
        pipe = nil
        process = nil
    }

    private func relinquishToken() {
        guard let token else { return }
        let owned = token
        stateStore.mutate { state in
            if state.watchdogToken == owned { state.watchdogToken = nil }
        }
        self.token = nil
    }
}
