import CoreGraphics
import Foundation

// MARK: - Snapshots and mode catalogues

extension DisplayService {
    /// Reads every display the system currently knows about — online displays,
    /// displays soft-disabled by this app (or another) and any cached parked
    /// entries — reconciling the shared state along the way.
    public func snapshot() -> DisplaySnapshot {
        var state = stateStore.load()
        let onlineIDs = Set(system.onlineDisplayIDs())
        let screenNames = system.currentScreenNames()

        var candidates = onlineIDs
        // A soft-disabled display disappears from CGGetOnlineDisplayList but is
        // still known to CoreGraphics (CGDisplayIsBuiltin / modes / vendor keep
        // working). Display IDs are small integers, so scanning a bounded range
        // reliably finds displays disabled by us or by another app.
        for raw in 1...64 {
            let id = CGDirectDisplayID(raw)
            if system.isValidDisplay(id) {
                candidates.insert(id)
            }
        }
        for key in state.parkedDisplays.keys {
            if let id = UInt32(key) {
                candidates.insert(id)
            }
        }

        var stateChanged = false
        var displays: [DisplayInfo] = []
        var seenIDs = Set<CGDirectDisplayID>()

        for id in candidates.sorted() where id != 0 {
            guard let probe = system.probe(id: id, onlineIDs: onlineIDs, screenNames: screenNames) else {
                if state.parkedDisplays.removeValue(forKey: String(id)) != nil {
                    stateChanged = true
                }
                continue
            }

            // An online display is by definition no longer parked.
            if probe.isOnline, state.parkedDisplays.removeValue(forKey: String(id)) != nil {
                stateChanged = true
            }

            let key = String(id)
            let name: String
            if let liveName = probe.liveName {
                name = liveName
                if state.knownDisplayNames[key] != liveName {
                    state.knownDisplayNames[key] = liveName
                    stateChanged = true
                }
            } else if let cached = state.knownDisplayNames[key], !cached.isEmpty {
                name = cached
            } else if let parkedName = state.parkedDisplays[key], !parkedName.isEmpty {
                name = parkedName
            } else {
                name = probe.isBuiltin ? "内建显示屏" : "外接显示器 \(id)"
            }

            displays.append(DisplayInfo(
                id: id,
                name: name,
                isBuiltin: probe.isBuiltin,
                isConnected: probe.isOnline,
                isActive: probe.isActive,
                isMain: probe.isMain,
                isMirrored: probe.isMirrored,
                bounds: probe.bounds,
                currentMode: probe.currentMode
            ))
            seenIDs.insert(id)
        }

        // Drop parked entries for displays that no longer exist (e.g. an external
        // monitor was unplugged while it was parked).
        for key in Array(state.parkedDisplays.keys) {
            guard let id = UInt32(key), seenIDs.contains(id) else {
                state.parkedDisplays.removeValue(forKey: key)
                stateChanged = true
                continue
            }
        }

        if stateChanged {
            let newState = state
            state = stateStore.mutate { $0 = newState }.state
        }

        displays.sort { lhs, rhs in
            if lhs.isBuiltin != rhs.isBuiltin { return lhs.isBuiltin }
            return lhs.id < rhs.id
        }

        return DisplaySnapshot(displays: displays, activeSceneID: state.activeSceneID)
    }

    /// All selectable modes for a display (deduplicated, low-refresh variants included).
    public func modes(for displayID: CGDirectDisplayID) -> [DisplayModeInfo] {
        ModeCatalog.sortedForListing(system.modeInfos(for: displayID))
    }

    /// Curated modes grouped for menus (highest density per logical resolution, sensible refresh rates).
    public func curatedModeGroups(for displayID: CGDirectDisplayID) -> [DisplayModeGroup] {
        ModeCatalog.curatedGroups(system.modeInfos(for: displayID))
    }
}
