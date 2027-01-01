import CoreGraphics
import Foundation

// MARK: - Main display

extension DisplayService {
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

        let targetRect = CGRect(origin: .zero, size: target.bounds.size)
        let oldMainID = snap.mainDisplay?.id
        let others = snap.connectedDisplays.filter { $0.id != id }.sorted { lhs, rhs in
            if lhs.id == oldMainID { return true }
            if rhs.id == oldMainID { return false }
            if lhs.bounds.minX != rhs.bounds.minX { return lhs.bounds.minX < rhs.bounds.minX }
            return lhs.id < rhs.id
        }

        let outcome = DisplayTransaction.run { config in
            let first = CGConfigureDisplayOrigin(config, id, 0, 0)
            guard first == .success else { return first }
            var nextX = target.bounds.width
            for other in others {
                let needsMove = other.id == oldMainID || other.bounds.intersects(targetRect)
                guard needsMove else { continue }
                let error = CGConfigureDisplayOrigin(config, other.id, Int32(nextX.rounded()), 0)
                guard error == .success else { return error }
                nextX += other.bounds.width
            }
            return .success
        }

        switch outcome {
        case .committed:
            clearActiveScene()
            return .success("已将「\(target.name)」设为主屏")
        case .beginFailed(let error):
            return .failure("无法开始显示配置（错误 \(error.rawValue)）")
        case .configureFailed(let error):
            return .failure("无法切换主屏（错误 \(error.rawValue)）")
        case .commitFailed(let error):
            return .failure("无法完成主屏切换（错误 \(error.rawValue)）")
        }
    }
}

// MARK: - Scene presets

extension DisplayService {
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
            guard let error = enableDisplay(external) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接外接显示器「\(external.name)」（错误 \(error.rawValue)）")
            }
        }

        snap = snapshot()
        guard snap.externals.contains(where: \.isConnected) else {
            return .failure("未能启用外接显示器，无法仅使用外接屏")
        }

        if let builtin = snap.builtin, builtin.isConnected {
            guard let error = disableDisplay(builtin) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法断开内建显示屏（错误 \(error.rawValue)）")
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
            guard let error = enableDisplay(display) else {
                return .failure(apiUnavailableMessage)
            }
            guard error == .success else {
                return .failure("无法连接「\(display.name)」（错误 \(error.rawValue)）")
            }
        }

        snap = snapshot()
        guard snap.connectedDisplays.count >= 2 else {
            return .failure("双屏扩展需要至少两块可用的显示屏")
        }

        if let error = unmirrorAll(), error != .success {
            return .failure("无法取消镜像（错误 \(error.rawValue)）")
        }

        if let error = arrangeSideBySide(preferBuiltinPrimary: true), error != .success {
            return .failure("无法排列显示屏（错误 \(error.rawValue)）")
        }

        stateStore.mutate { $0.activeSceneID = BuiltinScene.extend.rawValue }
        return .success("已切换到双屏扩展")
    }

    private func applyRestore() -> OperationOutcome {
        let outcome = restoreAllDisplays()
        guard outcome.ok else { return outcome }
        stateStore.mutate { $0.activeSceneID = BuiltinScene.restore.rawValue }
        return outcome
    }

    /// Unmirrors every mirrored display. Returns `nil` when there is nothing to do.
    private func unmirrorAll() -> CGError? {
        let snap = snapshot()
        let mirrored = snap.connectedDisplays.filter(\.isMirrored)
        guard !mirrored.isEmpty else { return nil }

        let outcome = DisplayTransaction.run { config in
            for display in mirrored {
                let error = CGConfigureDisplayMirrorOfDisplay(config, display.id, kCGNullDirectDisplay)
                if error != .success { return error }
            }
            return .success
        }
        return outcome.error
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

        let primaryRect = CGRect(origin: .zero, size: primary.bounds.size)
        let others = connected.filter { $0.id != primary.id }.sorted { lhs, rhs in
            let lhsOverlaps = lhs.bounds.intersects(primaryRect)
            let rhsOverlaps = rhs.bounds.intersects(primaryRect)
            if lhsOverlaps != rhsOverlaps { return lhsOverlaps }
            if lhs.bounds.minX != rhs.bounds.minX { return lhs.bounds.minX < rhs.bounds.minX }
            return lhs.id < rhs.id
        }

        let outcome = DisplayTransaction.run { config in
            let first = CGConfigureDisplayOrigin(config, primary.id, 0, 0)
            guard first == .success else { return first }
            var nextX = primary.bounds.width
            for other in others {
                let error = CGConfigureDisplayOrigin(config, other.id, Int32(nextX.rounded()), 0)
                guard error == .success else { return error }
                nextX += other.bounds.width
            }
            return .success
        }
        return outcome.error
    }
}
