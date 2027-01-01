import CoreGraphics
import Foundation

// MARK: - Resolution / refresh rate

extension DisplayService {
    @discardableResult
    public func setMode(_ id: CGDirectDisplayID, modeID: Int32) -> OperationOutcome {
        let snap = snapshot()
        guard let display = snap.display(id) else {
            return .failure("未找到 ID 为 \(id) 的显示屏")
        }
        guard display.isConnected else {
            return .failure("「\(display.name)」当前处于断开状态，无法切换分辨率")
        }
        let allModes = system.rawModes(for: id)
        let infos = allModes.map(DisplaySystem.modeInfo)
        guard let info = infos.first(where: { $0.id == modeID }),
              let liveMode = allModes.first(where: { $0.ioDisplayModeID == modeID }) else {
            return .failure("未找到指定的分辨率模式（ID \(modeID)）")
        }

        let outcome = DisplayTransaction.run { config in
            CGConfigureDisplayWithDisplayMode(config, id, liveMode, nil)
        }
        switch outcome {
        case .committed:
            return .success("已将「\(display.name)」切换为 \(info.fullLabel)")
        case .beginFailed(let error):
            return .failure("无法开始显示配置（错误 \(error.rawValue)）")
        case .configureFailed(let error):
            return .failure("无法切换分辨率（错误 \(error.rawValue)）")
        case .commitFailed(let error):
            return .failure("无法完成分辨率切换（错误 \(error.rawValue)）")
        }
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
}
