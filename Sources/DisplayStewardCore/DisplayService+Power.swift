import CoreGraphics
import Foundation

// MARK: - Enable / disable (soft disconnect)

extension DisplayService {
    @discardableResult
    public func setEnabled(_ id: CGDirectDisplayID, _ enabled: Bool, clearScene: Bool = true) -> OperationOutcome {
        let snap = snapshot()
        guard let display = snap.display(id) else {
            return .failure("未找到 ID 为 \(id) 的显示屏")
        }

        if enabled {
            guard !display.isConnected else {
                return .success("「\(display.name)」已处于连接状态")
            }
            guard let error = enableDisplay(display, clearScene: clearScene) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接「\(display.name)」（错误 \(error.rawValue)）")
            }
            return .success("已重新连接「\(display.name)」")
        } else {
            guard display.isConnected else {
                return .success("「\(display.name)」已处于断开状态")
            }
            guard snap.connectedDisplays.count > 1 else {
                return .failure("最后一块亮着的屏幕不可断开")
            }
            guard let error = disableDisplay(display, clearScene: clearScene) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法断开「\(display.name)」（错误 \(error.rawValue)）")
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

        var failedTarget: DisplayInfo?
        var apiVanished = false
        let outcome = DisplayTransaction.run { config in
            for target in targets {
                guard let error = api.setEnabled(config: config, display: target.id, enabled: false) else {
                    apiVanished = true
                    return .failure
                }
                guard error == .success else {
                    failedTarget = target
                    return error
                }
            }
            return .success
        }
        if apiVanished { return .failure(apiUnavailableMessage) }

        switch outcome {
        case .committed:
            stateStore.mutate { state in
                for target in targets { state.park(target) }
                state.activeSceneID = nil
            }
            return .success("已断开除主屏外的 \(targets.count) 块显示屏")
        case .beginFailed(let error):
            return .failure("无法开始显示配置（错误 \(error.rawValue)）")
        case .configureFailed(let error):
            return .failure("无法断开「\(failedTarget?.name ?? "")」（错误 \(error.rawValue)）")
        case .commitFailed(let error):
            return .failure("无法完成显示配置（错误 \(error.rawValue)）")
        }
    }

    /// Reconnects every display that is currently disconnected (including displays
    /// disabled by another app), without applying a scene.
    @discardableResult
    public func restoreAll() -> OperationOutcome {
        let outcome = restoreAllDisplays()
        if outcome.ok {
            clearActiveScene()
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
                stateStore.mutate { $0.removeParked(id: id) }
                continue
            }
            if display.isConnected {
                stateStore.mutate { $0.removeParked(id: id) }
                continue
            }
            guard let error = enableDisplay(display, rememberName: false) else {
                return .failure(apiUnavailableMessage)
            }
            if error == .success {
                restoredNames.append(display.name)
            } else {
                failures.append(failureDetail(display.name, error))
            }
        }

        if !restoredNames.isEmpty {
            clearActiveScene()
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
            guard let error = enableDisplay(candidate, clearScene: true) else {
                return (nil, .failure(apiUnavailableMessage))
            }
            if error == .success {
                return (candidate, .success("已自动点亮「\(candidate.name)」"))
            }
            lastError = "无法点亮「\(candidate.name)」（错误 \(error.rawValue)）"
        }
        return (nil, .failure(lastError))
    }

    /// Reconnects every offline display without touching the active scene.
    /// Shared by `restoreAll()` and the "restore" scene preset.
    func restoreAllDisplays() -> OperationOutcome {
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
            guard let error = enableDisplay(display) else {
                return .failure(apiUnavailableMessage)
            }
            if error == .success {
                restored.append(display.name)
            } else {
                failures.append(failureDetail(display.name, error))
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
}
