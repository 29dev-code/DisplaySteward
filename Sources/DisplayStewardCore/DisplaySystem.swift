import AppKit
import CoreGraphics
import Foundation

/// Read-only bridge over the CoreGraphics / AppKit display queries used by
/// `DisplayService`. Keeping every raw system call in one place leaves the
/// service itself free to focus on state reconciliation and operation outcomes.
struct DisplaySystem {
    /// What CoreGraphics can tell us about one candidate display ID.
    struct Probe {
        let isOnline: Bool
        let isBuiltin: Bool
        let isActive: Bool
        let isMain: Bool
        let isMirrored: Bool
        let bounds: CGRect
        let currentMode: DisplayModeInfo?
        /// `NSScreen.localizedName`, when the display is online and named.
        let liveName: String?
    }

    /// Vendor identifier of the virtual "unkn" placeholder macOS creates when
    /// the last real display goes away; it must never be treated as real.
    static let virtualDisplayVendor: UInt32 = 0x756e_6b6e
    static let invalidVendor: UInt32 = 0xFFFF_FFFF

    // MARK: - Enumeration

    func onlineDisplayIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        let error = CGGetOnlineDisplayList(count, &ids, &count)
        guard error == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    /// Cheap validity check used when scanning the bounded range of display IDs.
    func isValidDisplay(_ id: CGDirectDisplayID) -> Bool {
        guard id != 0 else { return false }
        if CGDisplayIsBuiltin(id) == 1 { return true }
        if CGDisplayIsOnline(id) == 1 { return true }
        if CGDisplayVendorNumber(id) == Self.invalidVendor { return false }
        return CGDisplayCopyAllDisplayModes(id, nil) != nil
    }

    /// Returns `nil` for invalid display IDs and the virtual placeholder vendor.
    func probe(
        id: CGDirectDisplayID,
        onlineIDs: Set<CGDirectDisplayID>,
        screenNames: [CGDirectDisplayID: String]
    ) -> Probe? {
        guard CGDisplayVendorNumber(id) != Self.virtualDisplayVendor else { return nil }

        let isOnline = onlineIDs.contains(id)
        let isBuiltin = CGDisplayIsBuiltin(id) == 1
        let isValid = isOnline || isBuiltin || CGDisplayCopyAllDisplayModes(id, nil) != nil
        guard isValid else { return nil }

        let liveName = screenNames[id].flatMap { $0.isEmpty ? nil : $0 }
        let mode = CGDisplayCopyDisplayMode(id).map(Self.modeInfo)

        return Probe(
            isOnline: isOnline,
            isBuiltin: isBuiltin,
            isActive: CGDisplayIsActive(id) == 1,
            isMain: CGDisplayIsMain(id) == 1,
            isMirrored: CGDisplayMirrorsDisplay(id) != kCGNullDirectDisplay,
            bounds: CGDisplayBounds(id),
            currentMode: mode,
            liveName: liveName
        )
    }

    // MARK: - Modes

    func rawModes(for displayID: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let array = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode] else {
            return []
        }
        return array.filter { $0.isUsableForDesktopGUI() }
    }

    func modeInfos(for displayID: CGDirectDisplayID) -> [DisplayModeInfo] {
        rawModes(for: displayID).map(Self.modeInfo)
    }

    static func modeInfo(_ mode: CGDisplayMode) -> DisplayModeInfo {
        DisplayModeInfo(
            id: Int32(mode.ioDisplayModeID),
            width: mode.width,
            height: mode.height,
            pixelWidth: mode.pixelWidth,
            pixelHeight: mode.pixelHeight,
            refreshRate: mode.refreshRate
        )
    }

    // MARK: - Screen names

    func currentScreenNames() -> [CGDirectDisplayID: String] {
        var result: [CGDirectDisplayID: String] = [:]
        for screen in NSScreen.screens {
            if let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                result[number.uint32Value] = screen.localizedName
            }
        }
        return result
    }
}
