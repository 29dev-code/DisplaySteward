import CoreGraphics
import Foundation

// MARK: - Modes

/// A single display mode, decoupled from the CoreGraphics object so it can cross
/// module boundaries and be compared/identified easily.
public struct DisplayModeInfo: Identifiable, Hashable, Sendable {
    /// IOKit display mode ID (`CGDisplayMode.ioDisplayModeID`), unique per display.
    public let id: Int32
    /// Logical width in points ("looks like").
    public let width: Int
    /// Logical height in points ("looks like").
    public let height: Int
    /// Physical pixel width.
    public let pixelWidth: Int
    /// Physical pixel height.
    public let pixelHeight: Int
    public let refreshRate: Double

    public init(id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int, refreshRate: Double) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
    }

    /// True when the mode renders at a higher pixel resolution than its logical size.
    public var isHiDPI: Bool {
        pixelWidth > width || pixelHeight > height
    }

    public var pixelArea: Int {
        pixelWidth * pixelHeight
    }

    public var resolutionLabel: String {
        "\(width) × \(height)" + (isHiDPI ? "（HiDPI）" : "")
    }

    public var refreshLabel: String {
        "\(Int(refreshRate.rounded())) Hz"
    }

    /// Short label used on buttons, e.g. `1920 × 1080（HiDPI）`.
    public var shortLabel: String {
        resolutionLabel
    }

    /// Full label, e.g. `1920 × 1080（HiDPI） · 60 Hz`.
    public var fullLabel: String {
        "\(resolutionLabel) · \(refreshLabel)"
    }
}

/// Modes grouped by logical resolution, with the highest-density pixel variant chosen.
public struct DisplayModeGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// Modes in this group, sorted by refresh rate descending.
    public let modes: [DisplayModeInfo]

    public var isHiDPI: Bool {
        pixelWidth > width || pixelHeight > height
    }

    public var title: String {
        "\(width) × \(height)" + (isHiDPI ? "（HiDPI）" : "")
    }

    public var maxRefresh: Double {
        modes.map(\.refreshRate).max() ?? 0
    }
}

// MARK: - Displays

public struct DisplayInfo: Identifiable, Equatable, Sendable {
    public let id: CGDirectDisplayID
    public let name: String
    public let isBuiltin: Bool
    /// The display is enabled and part of the current configuration.
    public let isConnected: Bool
    /// The display is actively scanned out right now.
    public let isActive: Bool
    public let isMain: Bool
    public let isMirrored: Bool
    public let bounds: CGRect
    public let currentMode: DisplayModeInfo?

    public init(
        id: CGDirectDisplayID,
        name: String,
        isBuiltin: Bool,
        isConnected: Bool,
        isActive: Bool,
        isMain: Bool,
        isMirrored: Bool,
        bounds: CGRect,
        currentMode: DisplayModeInfo?
    ) {
        self.id = id
        self.name = name
        self.isBuiltin = isBuiltin
        self.isConnected = isConnected
        self.isActive = isActive
        self.isMain = isMain
        self.isMirrored = isMirrored
        self.bounds = bounds
        self.currentMode = currentMode
    }

    public var kindLabel: String { isBuiltin ? "内建" : "外接" }

    /// One-line summary used in diagnostics and accessibility labels.
    public var summaryLine: String {
        if isConnected {
            let mode = currentMode?.fullLabel ?? "未知分辨率"
            return "\(kindLabel) · \(mode)"
        }
        return "\(kindLabel) · 已断开"
    }

    public var currentModeLabel: String {
        currentMode?.fullLabel ?? "分辨率未知"
    }
}

public struct DisplaySnapshot: Equatable, Sendable {
    public let displays: [DisplayInfo]
    public let activeSceneID: String?

    public init(displays: [DisplayInfo], activeSceneID: String?) {
        self.displays = displays
        self.activeSceneID = activeSceneID
    }

    public var connectedDisplays: [DisplayInfo] {
        displays.filter(\.isConnected)
    }

    public var offlineDisplays: [DisplayInfo] {
        displays.filter { !$0.isConnected }
    }

    public var builtin: DisplayInfo? {
        displays.first(where: \.isBuiltin)
    }

    public var externals: [DisplayInfo] {
        displays.filter { !$0.isBuiltin }
    }

    public var mainDisplay: DisplayInfo? {
        displays.first(where: \.isMain)
    }

    public func display(_ id: CGDirectDisplayID) -> DisplayInfo? {
        displays.first { $0.id == id }
    }
}

// MARK: - Scenes

/// Built-in scene presets.
public enum BuiltinScene: String, CaseIterable, Codable, Sendable {
    case onlyExternal = "only-external"
    case extend = "extend"
    case restore = "restore"

    public var title: String {
        switch self {
        case .onlyExternal: return "仅外接屏"
        case .extend: return "双屏扩展"
        case .restore: return "全部恢复"
        }
    }

    public var detail: String {
        switch self {
        case .onlyExternal:
            return "连接全部外接显示器，并断开内建显示屏"
        case .extend:
            return "启用全部显示屏，取消镜像，内建屏居左作为主屏"
        case .restore:
            return "重新连接所有已断开的显示屏"
        }
    }
}

// MARK: - Outcomes

public struct OperationOutcome: Equatable, Sendable {
    public let ok: Bool
    public let message: String

    public init(ok: Bool, message: String) {
        self.ok = ok
        self.message = message
    }

    public static func success(_ message: String) -> OperationOutcome {
        OperationOutcome(ok: true, message: message)
    }

    public static func failure(_ message: String) -> OperationOutcome {
        OperationOutcome(ok: false, message: message)
    }
}
