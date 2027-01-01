import AppKit
import CoreGraphics
import Foundation

/// Core display operations. All methods are synchronous and intended to be called
/// from the main thread (the app and CLI both do so).
public final class DisplayService {
    public let stateStore: StateStore
    private let api: DisplayPrivateAPI
    private let apiUnavailableMessage = "当前系统不支持断开显示器的私有接口（CGSConfigureDisplayEnabled 不可用）"

    public init(stateStore: StateStore = StateStore()) {
        self.stateStore = stateStore
        self.api = DisplayPrivateAPI()
    }

    public var canSoftDisconnect: Bool {
        api.isAvailable
    }

    // MARK: - Enumeration

    public func snapshot() -> DisplaySnapshot {
        var state = stateStore.load()
        let onlineIDs = Set(onlineDisplayIDs())
        var candidates = onlineIDs

        // A soft-disabled display disappears from CGGetOnlineDisplayList but is still
        // known to CoreGraphics (CGDisplayIsBuiltin / modes / vendor keep working).
        // Display IDs are small integers, so scanning a bounded range reliably finds
        // displays disabled by us or by another app.
        for raw in 1...64 {
            let id = CGDirectDisplayID(raw)
            if isValidDisplay(id) {
                candidates.insert(id)
            }
        }
        for key in state.parkedDisplays.keys {
            if let id = UInt32(key) {
                candidates.insert(id)
            }
        }

        let screenNames = currentScreenNames()
        var stateChanged = false
        var displays: [DisplayInfo] = []
        var seenIDs = Set<CGDirectDisplayID>()

        for id in candidates.sorted() where id != 0 {
            // Skip the virtual "unkn" placeholder macOS creates when the last real
            // display goes away; treating it as real would hide a black screen.
            let vendor = CGDisplayVendorNumber(id)
            if vendor == 0x756e_6b6e { continue }

            let isOnline = onlineIDs.contains(id)
            let isBuiltin = CGDisplayIsBuiltin(id) == 1
            let valid = isOnline || isBuiltin || CGDisplayCopyAllDisplayModes(id, nil) != nil
            guard valid else {
                if state.parkedDisplays.removeValue(forKey: String(id)) != nil { stateChanged = true }
                continue
            }

            if isOnline, state.parkedDisplays.removeValue(forKey: String(id)) != nil {
                stateChanged = true
            }

            let key = String(id)
            let name: String
            if let liveName = screenNames[id], !liveName.isEmpty {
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
                name = isBuiltin ? "内建显示屏" : "外接显示器 \(id)"
            }

            let mode = CGDisplayCopyDisplayMode(id).map(Self.modeInfo)
            let info = DisplayInfo(
                id: id,
                name: name,
                isBuiltin: isBuiltin,
                isConnected: isOnline,
                isActive: CGDisplayIsActive(id) == 1,
                isMain: CGDisplayIsMain(id) == 1,
                isMirrored: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay,
                bounds: CGDisplayBounds(id),
                currentMode: mode
            )
            displays.append(info)
            seenIDs.insert(id)
        }

        // Drop parked entries for displays that no longer exist (e.g. an external
        // monitor was unplugged while it was parked).
        for key in Array(state.parkedDisplays.keys) {
            guard let id = UInt32(key) else {
                state.parkedDisplays.removeValue(forKey: key)
                stateChanged = true
                continue
            }
            if !seenIDs.contains(id) {
                state.parkedDisplays.removeValue(forKey: key)
                stateChanged = true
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
        let raws = rawModes(for: displayID)
        return ModeCatalog.sortedForListing(raws.map(Self.modeInfo))
    }

    /// Curated modes grouped for menus (highest density per logical resolution, sensible refresh rates).
    public func curatedModeGroups(for displayID: CGDirectDisplayID) -> [DisplayModeGroup] {
        ModeCatalog.curatedGroups(rawModes(for: displayID).map(Self.modeInfo))
    }

    // MARK: - Enable / disable (soft disconnect)

    @discardableResult
    public func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool, clearScene: Bool = true) -> OperationOutcome {
        let snap = snapshot()
        guard let display = snap.display(id) else {
            return .failure("未找到 ID 为 \(id) 的显示屏")
        }

        if enabled {
            if display.isConnected {
                return .success("「\(display.name)」已处于连接状态")
            }
            guard let error = performSetEnabled(id, enabled: true) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接「\(display.name)」（错误 \(error.rawValue)）")
            }
            stateStore.mutate { state in
                state.parkedDisplays.removeValue(forKey: String(id))
                state.knownDisplayNames[String(id)] = display.name
                if clearScene { state.activeSceneID = nil }
            }
            return .success("已重新连接「\(display.name)」")
        } else {
            if !display.isConnected {
                return .success("「\(display.name)」已处于断开状态")
            }
            guard snap.connectedDisplays.count > 1 else {
                return .failure("最后一块亮着的屏幕不可断开")
            }
            guard let error = performSetEnabled(id, enabled: false) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法断开「\(display.name)」（错误 \(error.rawValue)）")
            }
            stateStore.mutate { state in
                state.parkedDisplays[String(id)] = display.name
                state.knownDisplayNames[String(id)] = display.name
                if clearScene { state.activeSceneID = nil }
            }
            return .success("已断开「\(display.name)」")
        }
    }

    /// Disconnects every connected non-main display in a single transaction.
    @discardableResult
    public func disconnectAllExceptMain() -> OperationOutcome {
        let snap = snapshot()
        guard let main = snap.mainDisplay else {
            return .failure("未找到主显示屏")
        }
        let targets = snap.connectedDisplays.filter { $0.id != main.id }
        guard !targets.isEmpty else {
            return .success("只有主屏处于连接状态")
        }
        guard api.isAvailable else { return .failure(apiUnavailableMessage) }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            return .failure("无法开始显示配置（错误 \(begin.rawValue)）")
        }
        for target in targets {
            guard let error = api.setEnabled(config: config, display: target.id, enabled: false) else {
                CGCancelDisplayConfiguration(config)
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                CGCancelDisplayConfiguration(config)
                return .failure("无法断开「\(target.name)」（错误 \(error.rawValue)）")
            }
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        guard done == .success else {
            return .failure("无法完成显示配置（错误 \(done.rawValue)）")
        }

        stateStore.mutate { state in
            for target in targets {
                state.parkedDisplays[String(target.id)] = target.name
                state.knownDisplayNames[String(target.id)] = target.name
            }
            state.activeSceneID = nil
        }
        return .success("已断开除主屏外的 \(targets.count) 块显示屏")
    }

    /// Reconnects every display that is currently disconnected (including displays
    /// disabled by another app), without applying a scene.
    @discardableResult
    public func restoreAll() -> OperationOutcome {
        let outcome = restoreAllInternal()
        if outcome.ok {
            stateStore.mutate { $0.activeSceneID = nil }
        }
        return outcome
    }

    /// Reconnects only displays this app parked (used on quit / crash recovery).
    /// Clears the active scene if anything was restored.
    @discardableResult
    public func restoreParked() -> OperationOutcome {
        let parked = stateStore.load().parkedDisplays
        guard !parked.isEmpty else {
            return .success("没有需要恢复的显示屏")
        }
        let snap = snapshot()
        let ids = parked.keys.compactMap { UInt32($0) }.sorted()
        var restoredNames: [String] = []
        var failures: [String] = []

        for id in ids {
            guard let display = snap.display(id) else {
                stateStore.mutate { $0.parkedDisplays.removeValue(forKey: String(id)) }
                continue
            }
            if display.isConnected {
                stateStore.mutate { $0.parkedDisplays.removeValue(forKey: String(id)) }
                continue
            }
            guard let error = performSetEnabled(id, enabled: true) else {
                return .failure(apiUnavailableMessage)
            }
            if error == .success {
                restoredNames.append(display.name)
                stateStore.mutate { $0.parkedDisplays.removeValue(forKey: String(id)) }
            } else {
                failures.append("「\(display.name)」（错误 \(error.rawValue)）")
            }
        }

        if !restoredNames.isEmpty {
            stateStore.mutate { $0.activeSceneID = nil }
        }
        if restoredNames.isEmpty && !failures.isEmpty {
            return .failure("无法恢复显示屏：" + failures.joined(separator: "、"))
        }
        var message = restoredNames.isEmpty
            ? "没有需要恢复的显示屏"
            : "已恢复「\(restoredNames.joined(separator: "」「"))」"
        if !failures.isEmpty {
            message += "；部分未能恢复：" + failures.joined(separator: "、")
        }
        return .success(message)
    }

    /// Blackout guard: when nothing is lit, turn on the built-in display first,
    /// then any parked display, then any other available display.
    @discardableResult
    public func restoreAnyDisplay() -> (display: DisplayInfo?, outcome: OperationOutcome) {
        let snap = snapshot()
        guard snap.connectedDisplays.isEmpty else {
            return (nil, .success("仍有亮着的显示屏"))
        }
        let parkedKeys = Set(stateStore.load().parkedDisplays.keys)
        let candidates = snap.offlineDisplays.sorted { lhs, rhs in
            let lhsPriority = lhs.isBuiltin ? 0 : (parkedKeys.contains(String(lhs.id)) ? 1 : 2)
            let rhsPriority = rhs.isBuiltin ? 0 : (parkedKeys.contains(String(rhs.id)) ? 1 : 2)
            if lhsPriority != rhsPriority { return lhsPriority < rhsPriority }
            return lhs.id < rhs.id
        }
        guard !candidates.isEmpty else {
            return (nil, .failure("没有可点亮的显示屏"))
        }
        var lastError = "没有可点亮的显示屏"
        for candidate in candidates {
            guard let error = performSetEnabled(candidate.id, enabled: true) else {
                return (nil, .failure(apiUnavailableMessage))
            }
            if error == .success {
                stateStore.mutate { state in
                    state.parkedDisplays.removeValue(forKey: String(candidate.id))
                    state.knownDisplayNames[String(candidate.id)] = candidate.name
                    state.activeSceneID = nil
                }
                return (candidate, .success("已自动点亮「\(candidate.name)」"))
            }
            lastError = "无法点亮「\(candidate.name)」（错误 \(error.rawValue)）"
        }
        return (nil, .failure(lastError))
    }

    // MARK: - Main display

    @discardableResult
    public func setMain(_ id: CGDirectDisplayID) -> OperationOutcome {
        let snap = snapshot()
        guard let target = snap.display(id) else {
            return .failure("未找到 ID 为 \(id) 的显示屏")
        }
        guard target.isConnected else {
            return .failure("「\(target.name)」当前处于断开状态，无法设为主屏")
        }
        if target.isMain {
            return .success("「\(target.name)」已是主屏")
        }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            return .failure("无法开始显示配置（错误 \(begin.rawValue)）")
        }

        let targetRect = CGRect(origin: .zero, size: target.bounds.size)
        var error = CGConfigureDisplayOrigin(config, id, 0, 0)
        if error == .success {
            let oldMainID = snap.mainDisplay?.id
            let others = snap.connectedDisplays.filter { $0.id != id }.sorted { lhs, rhs in
                if lhs.id == oldMainID { return true }
                if rhs.id == oldMainID { return false }
                if lhs.bounds.minX != rhs.bounds.minX { return lhs.bounds.minX < rhs.bounds.minX }
                return lhs.id < rhs.id
            }
            var nextX = target.bounds.width
            for other in others {
                let overlapsTarget = other.bounds.intersects(targetRect)
                if other.id == oldMainID || overlapsTarget {
                    error = CGConfigureDisplayOrigin(config, other.id, Int32(nextX.rounded()), 0)
                    if error != .success { break }
                    nextX += other.bounds.width
                }
            }
        }
        if error != .success {
            CGCancelDisplayConfiguration(config)
            return .failure("无法切换主屏（错误 \(error.rawValue)）")
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        guard done == .success else {
            return .failure("无法完成主屏切换（错误 \(done.rawValue)）")
        }

        stateStore.mutate { $0.activeSceneID = nil }
        return .success("已将「\(target.name)」设为主屏")
    }

    // MARK: - Resolution / refresh rate

    @discardableResult
    public func setMode(_ id: CGDirectDisplayID, modeID: Int32) -> OperationOutcome {
        let snap = snapshot()
        guard let display = snap.display(id) else {
            return .failure("未找到 ID 为 \(id) 的显示屏")
        }
        guard display.isConnected else {
            return .failure("「\(display.name)」当前处于断开状态，无法切换分辨率")
        }
        let allModes = rawModes(for: id)
        let infos = allModes.map(Self.modeInfo)
        guard let info = infos.first(where: { $0.id == modeID }) else {
            return .failure("未找到指定的分辨率模式（ID \(modeID)）")
        }
        guard let liveMode = allModes.first(where: { $0.ioDisplayModeID == modeID }) else {
            return .failure("未找到指定的分辨率模式（ID \(modeID)）")
        }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else {
            return .failure("无法开始显示配置（错误 \(begin.rawValue)）")
        }
        let error = CGConfigureDisplayWithDisplayMode(config, id, liveMode, nil)
        guard error == .success else {
            CGCancelDisplayConfiguration(config)
            return .failure("无法切换分辨率（错误 \(error.rawValue)）")
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        guard done == .success else {
            return .failure("无法完成分辨率切换（错误 \(done.rawValue)）")
        }
        return .success("已将「\(display.name)」切换为 \(info.fullLabel)")
    }

    /// Selects a mode by logical size (and optional refresh rate) rather than mode ID.
    @discardableResult
    public func setMode(
        _ id: CGDirectDisplayID,
        width: Int,
        height: Int,
        refreshRate: Double? = nil,
        preferHiDPI: Bool? = nil
    ) -> OperationOutcome {
        let infos = modes(for: id)
        guard let mode = ModeCatalog.select(
            from: infos,
            width: width,
            height: height,
            refreshRate: refreshRate,
            preferHiDPI: preferHiDPI
        ) else {
            let rates = ModeCatalog.availableRefreshRates(
                in: infos,
                width: width,
                height: height,
                preferHiDPI: preferHiDPI
            )
            if rates.isEmpty {
                return .failure("「\(width) × \(height)」不是该显示屏支持的分辨率")
            }
            let rateList = rates.map { "\(Int($0.rounded())) Hz" }.joined(separator: "、")
            return .failure("该分辨率不支持请求的刷新率（可用：\(rateList)）")
        }
        return setMode(id, modeID: mode.id)
    }

    // MARK: - Scenes

    @discardableResult
    public func applyScene(_ scene: BuiltinScene) -> OperationOutcome {
        switch scene {
        case .onlyExternal: return applyOnlyExternal()
        case .extend: return applyExtend()
        case .restore: return applyRestore()
        }
    }

    private func applyOnlyExternal() -> OperationOutcome {
        var snap = snapshot()
        let externals = snap.externals
        guard !externals.isEmpty else {
            return .failure("未检测到可用的外接显示器，无法仅使用外接屏")
        }

        // Bring any parked external displays back first.
        for external in externals where !external.isConnected {
            guard let error = performSetEnabled(external.id, enabled: true) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接外接显示器「\(external.name)」（错误 \(error.rawValue)）")
            }
            stateStore.mutate { state in
                state.parkedDisplays.removeValue(forKey: String(external.id))
                state.knownDisplayNames[String(external.id)] = external.name
            }
        }

        snap = snapshot()
        guard snap.externals.contains(where: \.isConnected) else {
            return .failure("未能启用外接显示器，无法仅使用外接屏")
        }

        if let builtin = snap.builtin, builtin.isConnected {
            guard let error = performSetEnabled(builtin.id, enabled: false) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法断开内建显示屏（错误 \(error.rawValue)）")
            }
            stateStore.mutate { state in
                state.parkedDisplays[String(builtin.id)] = builtin.name
                state.knownDisplayNames[String(builtin.id)] = builtin.name
            }
        }

        stateStore.mutate { $0.activeSceneID = BuiltinScene.onlyExternal.rawValue }
        if snap.builtin == nil {
            return .success("当前没有内建显示屏，已保持外接屏连接")
        }
        return .success("已切换到仅外接屏")
    }

    private func applyExtend() -> OperationOutcome {
        var snap = snapshot()
        guard snap.displays.count >= 2 else {
            return .failure("双屏扩展需要至少两块可用的显示屏")
        }

        for display in snap.offlineDisplays {
            guard let error = performSetEnabled(display.id, enabled: true) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接「\(display.name)」（错误 \(error.rawValue)）")
            }
            stateStore.mutate { state in
                state.parkedDisplays.removeValue(forKey: String(display.id))
                state.knownDisplayNames[String(display.id)] = display.name
            }
        }

        snap = snapshot()
        guard snap.connectedDisplays.count >= 2 else {
            return .failure("双屏扩展需要至少两块可用的显示屏")
        }

        if let error = unmirrorAll() {
            guard error == .success else {
                return .failure("无法取消镜像（错误 \(error.rawValue)）")
            }
        }

        if let error = arrangeSideBySide(preferBuiltinPrimary: true) {
            guard error == .success else {
                return .failure("无法排列显示屏（错误 \(error.rawValue)）")
            }
        }

        stateStore.mutate { $0.activeSceneID = BuiltinScene.extend.rawValue }
        return .success("已切换到双屏扩展")
    }

    private func applyRestore() -> OperationOutcome {
        let outcome = restoreAllInternal()
        guard outcome.ok else { return outcome }
        stateStore.mutate { $0.activeSceneID = BuiltinScene.restore.rawValue }
        return outcome
    }

    private func restoreAllInternal() -> OperationOutcome {
        let snap = snapshot()
        let offline = snap.offlineDisplays.sorted { lhs, rhs in
            if lhs.isBuiltin != rhs.isBuiltin { return lhs.isBuiltin }
            return lhs.id < rhs.id
        }
        guard !offline.isEmpty else {
            return .success("全部显示屏均已连接")
        }

        var restored: [String] = []
        var failures: [String] = []
        for display in offline {
            guard let error = performSetEnabled(display.id, enabled: true) else {
                return .failure(apiUnavailableMessage)
            }
            if error == .success {
                restored.append(display.name)
                stateStore.mutate { state in
                    state.parkedDisplays.removeValue(forKey: String(display.id))
                    state.knownDisplayNames[String(display.id)] = display.name
                }
            } else {
                failures.append("「\(display.name)」（错误 \(error.rawValue)）")
            }
        }

        if restored.isEmpty && !failures.isEmpty {
            return .failure("无法恢复显示屏：" + failures.joined(separator: "、"))
        }
        var message = restored.isEmpty ? "全部显示屏均已连接" : "已恢复 \(restored.count) 块显示屏"
        if !failures.isEmpty {
            message += "；部分未能恢复：" + failures.joined(separator: "、")
        }
        return .success(message)
    }

    // MARK: - Configuration helpers

    /// Performs a single enable/disable in its own `.forSession` transaction.
    /// Returns `nil` if the private API is missing.
    private func performSetEnabled(_ id: CGDirectDisplayID, enabled: Bool) -> CGError? {
        guard api.isAvailable else { return nil }
        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else { return begin }
        guard let error = api.setEnabled(config: config, display: id, enabled: enabled) else {
            CGCancelDisplayConfiguration(config)
            return nil
        }
        guard error == .success else {
            CGCancelDisplayConfiguration(config)
            return error
        }
        let done = CGCompleteDisplayConfiguration(config, .forSession)
        return done
    }

    /// Unmirrors every mirrored display. Returns `nil` when there is nothing to do.
    private func unmirrorAll() -> CGError? {
        let snap = snapshot()
        let mirrored = snap.connectedDisplays.filter(\.isMirrored)
        guard !mirrored.isEmpty else { return nil }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else { return begin }
        for display in mirrored {
            let error = CGConfigureDisplayMirrorOfDisplay(config, display.id, kCGNullDirectDisplay)
            if error != .success {
                CGCancelDisplayConfiguration(config)
                return error
            }
        }
        return CGCompleteDisplayConfiguration(config, .forSession)
    }

    /// Places the primary display at (0,0) and every other connected display
    /// side by side to its right. Returns `nil` when fewer than two displays are connected.
    private func arrangeSideBySide(preferBuiltinPrimary: Bool) -> CGError? {
        let snap = snapshot()
        let connected = snap.connectedDisplays
        guard connected.count >= 2 else { return nil }

        let primary: DisplayInfo
        if preferBuiltinPrimary, let builtin = connected.first(where: \.isBuiltin) {
            primary = builtin
        } else if let main = snap.mainDisplay, main.isConnected {
            primary = main
        } else if let first = connected.first {
            primary = first
        } else {
            return nil
        }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success, let config else { return begin }

        let primaryRect = CGRect(origin: .zero, size: primary.bounds.size)
        var error = CGConfigureDisplayOrigin(config, primary.id, 0, 0)
        if error == .success {
            let others = connected.filter { $0.id != primary.id }.sorted { lhs, rhs in
                let lhsOverlaps = lhs.bounds.intersects(primaryRect)
                let rhsOverlaps = rhs.bounds.intersects(primaryRect)
                if lhsOverlaps != rhsOverlaps { return lhsOverlaps }
                if lhs.bounds.minX != rhs.bounds.minX { return lhs.bounds.minX < rhs.bounds.minX }
                return lhs.id < rhs.id
            }
            var nextX = primary.bounds.width
            for other in others {
                error = CGConfigureDisplayOrigin(config, other.id, Int32(nextX.rounded()), 0)
                if error != .success { break }
                nextX += other.bounds.width
            }
        }
        if error != .success {
            CGCancelDisplayConfiguration(config)
            return error
        }
        return CGCompleteDisplayConfiguration(config, .forSession)
    }

    // MARK: - CoreGraphics helpers

    private func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let error = CGGetOnlineDisplayList(count, &ids, &count)
        guard error == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    private func isValidDisplay(_ id: CGDirectDisplayID) -> Bool {
        guard id != 0 else { return false }
        if CGDisplayIsBuiltin(id) == 1 { return true }
        if CGDisplayIsOnline(id) == 1 { return true }
        if CGDisplayVendorNumber(id) == 0xFFFF_FFFF { return false }
        return CGDisplayCopyAllDisplayModes(id, nil) != nil
    }

    private func rawModes(for displayID: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let array = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
            return []
        }
        return array.filter { $0.isUsableForDesktopGUI() }
    }

    private func currentScreenNames() -> [CGDirectDisplayID: String] {
        var result: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                result[number.uint32Value] = screen.localizedName
            }
        }
        return result
    }

    private static func modeInfo(_ mode: CGDisplayMode) -> DisplayModeInfo {
        DisplayModeInfo(
            id: Int32(mode.ioDisplayModeID),
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate
        )
    }
}
