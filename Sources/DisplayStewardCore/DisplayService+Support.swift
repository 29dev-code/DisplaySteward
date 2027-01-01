import CoreGraphics

// MARK: - Shared operation helpers

extension DisplayService {
    /// Performs a single enable/disable in its own `.forSession` transaction.
    /// Returns `nil` if the private API is missing.
    func performSetEnabled(_ id: CGDirectDisplayID, enabled: Bool) -> CGError? {
        guard api.isAvailable else { return nil }
        let outcome = DisplayTransaction.run { config in
            api.setEnabled(config: config, display: id, enabled: enabled) ?? .failure
        }
        return outcome.error
    }

    /// Enables a display and records it in shared state. Returns `nil` when the
    /// private API is unavailable.
    func enableDisplay(
        _ display: DisplayInfo,
        rememberName: Bool = true,
        clearScene: Bool = false
    ) -> CGError? {
        guard let error = performSetEnabled(display.id, enabled: true) else { return nil }
        guard error == .success else { return error }
        stateStore.mutate { state in
            state.removeParked(id: display.id)
            if rememberName { state.knownDisplayNames[String(display.id)] = display.name }
            if clearScene { state.activeSceneID = nil }
        }
        return error
    }

    /// Disables a display and marks it parked in shared state. Returns `nil`
    /// when the private API is unavailable.
    func disableDisplay(_ display: DisplayInfo, clearScene: Bool = false) -> CGError? {
        guard let error = performSetEnabled(display.id, enabled: false) else { return nil }
        guard error == .success else { return error }
        stateStore.mutate { state in
            state.park(display)
            if clearScene { state.activeSceneID = nil }
        }
        return error
    }

    func clearActiveScene() {
        stateStore.mutate { $0.activeSceneID = nil }
    }

    /// Formats a single display failure for a partial-failure summary.
    func failureDetail(_ name: String, _ error: CGError) -> String {
        "「\(name)」（错误 \(error.rawValue)）"
    }
}

// MARK: - Shared state recording

extension RuntimeState {
    /// Marks `display` as parked (soft-disconnected) and remembers its name.
    mutating func park(_ display: DisplayInfo) {
        parkedDisplays[String(display.id)] = display.name
        knownDisplayNames[String(display.id)] = display.name
    }

    mutating func removeParked(id: CGDirectDisplayID) {
        parkedDisplays.removeValue(forKey: String(id))
    }
}
