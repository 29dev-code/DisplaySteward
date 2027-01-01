import Foundation

/// Runtime state shared between the menu bar app, the CLI and the crash watchdog.
///
/// This deliberately lives in a JSON file instead of `UserDefaults`: preferences
/// written by one process are not guaranteed to be visible to another promptly,
/// and parked displays are safety-critical state that must survive a crash.
public struct RuntimeState: Codable, Equatable, Sendable {
    /// Displays this app soft-disconnected in the current session (id -> name).
    public var parkedDisplays: [String: String] = [:]
    /// Last known human-readable names, so disabled displays can still be identified.
    public var knownDisplayNames: [String: String] = [:]
    /// The most recently applied scene (`BuiltinScene.rawValue`), if any.
    public var activeSceneID: String?
    /// Token owned by the currently running menu bar app instance.
    public var watchdogToken: String?

    public init() {}

    public init(
        parkedDisplays: [String: String] = [:],
        knownDisplayNames: [String: String] = [:],
        activeSceneID: String? = nil,
        watchdogToken: String? = nil
    ) {
        self.parkedDisplays = parkedDisplays
        self.knownDisplayNames = knownDisplayNames
        self.activeSceneID = activeSceneID
        self.watchdogToken = watchdogToken
    }
}

public final class StateStore {
    public static let stateFileEnvironmentKey = "DISPLAYSTEWARD_STATE_FILE"

    /// `~/Library/Application Support/DisplaySteward/state.json`, overridable with
    /// the `DISPLAYSTEWARD_STATE_FILE` environment variable (handy for tests).
    public static let defaultURL: URL = {
        if let override = ProcessInfo.processInfo.environment[stateFileEnvironmentKey],
           !override.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return URL(fileURLWithPath: (override as NSString).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        return base
            .appendingPathComponent("DisplaySteward", isDirectory: true)
            .appendingPathComponent("state.json", isDirectory: false)
    }()

    public let url: URL
    private let lock = NSRecursiveLock()

    public init(url: URL = StateStore.defaultURL) {
        self.url = url
    }

    public func load() -> RuntimeState {
        lock.lock()
        defer { lock.unlock() }
        return readUnlocked()
    }

    /// Loads the latest state, applies `body`, and atomically writes it back if changed.
    @discardableResult
    public func mutate<T>(_ body: (inout RuntimeState) -> T) -> (state: RuntimeState, result: T) {
        lock.lock()
        defer { lock.unlock() }
        let original = readUnlocked()
        var state = original
        let result = body(&state)
        if state != original {
            writeUnlocked(state)
        }
        return (state, result)
    }

    /// Replaces the state on disk and returns it.
    @discardableResult
    public func save(_ state: RuntimeState) -> RuntimeState {
        lock.lock()
        defer { lock.unlock() }
        writeUnlocked(state)
        return state
    }

    private func readUnlocked() -> RuntimeState {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            return RuntimeState()
        }
        let decoder = JSONDecoder()
        if let state = try? decoder.decode(RuntimeState.self, from: data) {
            return state
        }
        // Tolerate partial/legacy files instead of failing every display operation.
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            var state = RuntimeState()
            state.parkedDisplays = object["parkedDisplays"] as? [String: String] ?? [:]
            state.knownDisplayNames = object["knownDisplayNames"] as? [String: String] ?? [:]
            state.activeSceneID = object["activeSceneID"] as? String
            state.watchdogToken = object["watchdogToken"] as? String
            return state
        }
        return RuntimeState()
    }

    private func writeUnlocked(_ state: RuntimeState) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
