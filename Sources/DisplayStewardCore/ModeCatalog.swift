import Foundation

/// Pure logic for deduplicating, curating and selecting display modes.
public enum ModeCatalog {
    /// Removes modes that are identical in logical size, pixel size and (rounded) refresh rate.
    public static func deduplicated(_ modes: [DisplayModeInfo]) -> [DisplayModeInfo] {
        var seen = Set<String>()
        var result: [DisplayModeInfo] = []
        for mode in modes {
            if seen.insert(dedupKey(for: mode)).inserted {
                result.append(mode)
            }
        }
        return result
    }

    private static func dedupKey(for mode: DisplayModeInfo) -> String {
        "\(mode.width)x\(mode.height)|\(mode.pixelWidth)x\(mode.pixelHeight)|\(Int(mode.refreshRate.rounded()))"
    }

    /// Groups modes by logical resolution for a compact, human-friendly menu.
    ///
    /// For each logical resolution only the highest-density pixel variant is kept
    /// (so HiDPI wins over the low-resolution duplicate). Refresh rates below 50 Hz
    /// are hidden unless they are the highest rate available for that resolution.
    public static func curatedGroups(_ modes: [DisplayModeInfo]) -> [DisplayModeGroup] {
        let unique = deduplicated(modes)
        let byLogical = Dictionary(grouping: unique) { "\($0.width)x\($0.height)" }
        var groups: [DisplayModeGroup] = []

        for (_, logicalModes) in byLogical {
            guard let best = logicalModes.max(by: { lhs, rhs in
                if lhs.pixelArea != rhs.pixelArea { return lhs.pixelArea < rhs.pixelArea }
                return lhs.id > rhs.id
            }) else { continue }

            let sameDensity = logicalModes.filter {
                $0.pixelWidth == best.pixelWidth && $0.pixelHeight == best.pixelHeight
            }
            let maxRefresh = sameDensity.map(\.refreshRate).max() ?? 0
            let rates = deduplicated(sameDensity)
                .filter { $0.refreshRate >= 49.5 || abs($0.refreshRate - maxRefresh) < 0.05 }
                .sorted { lhs, rhs in
                    if abs(lhs.refreshRate - rhs.refreshRate) > 0.01 { return lhs.refreshRate > rhs.refreshRate }
                    return lhs.id < rhs.id
                }
            guard !rates.isEmpty else { continue }
            let group = DisplayModeGroup(
                id: "\(best.width)x\(best.height)@\(best.pixelWidth)x\(best.pixelHeight)",
                width: best.width,
                height: best.height,
                pixelWidth: best.pixelWidth,
                pixelHeight: best.pixelHeight,
                modes: rates
            )
            groups.append(group)
        }

        groups.sort { lhs, rhs in
            let lhsArea = lhs.pixelWidth * lhs.pixelHeight
            let rhsArea = rhs.pixelWidth * rhs.pixelHeight
            if lhsArea != rhsArea { return lhsArea > rhsArea }
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            return lhs.height > rhs.height
        }
        return groups
    }

    /// All modes sorted for listing: logical resolution descending, then pixel area.
    public static func sortedForListing(_ modes: [DisplayModeInfo]) -> [DisplayModeInfo] {
        deduplicated(modes).sorted { lhs, rhs in
            if lhs.width != rhs.width { return lhs.width > rhs.width }
            if lhs.height != rhs.height { return lhs.height > rhs.height }
            if lhs.pixelArea != rhs.pixelArea { return lhs.pixelArea > rhs.pixelArea }
            if abs(lhs.refreshRate - rhs.refreshRate) > 0.01 { return lhs.refreshRate > rhs.refreshRate }
            return lhs.id < rhs.id
        }
    }

    public struct ResolutionRequest: Equatable, Sendable {
        public let width: Int
        public let height: Int
        public let refreshRate: Double?

        public init(width: Int, height: Int, refreshRate: Double?) {
            self.width = width
            self.height = height
            self.refreshRate = refreshRate
        }
    }

    /// Parses `1920x1080`, `1920×1080@60`, `1920 x 1080 @ 59.94` and similar forms.
    public static func parseResolution(_ text: String) -> ResolutionRequest? {
        let normalized = text
            .lowercased()
            .replacingOccurrences(of: "×", with: "x")
            .replacingOccurrences(of: " ", with: "")
        let refreshSplit = normalized.split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
        guard let sizePart = refreshSplit.first, !sizePart.isEmpty else { return nil }
        let dims = sizePart.split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        guard dims.count == 2,
              let width = Int(dims[0]), let height = Int(dims[1]),
              width > 0, height > 0 else { return nil }
        var refresh: Double?
        if refreshSplit.count == 2 {
            let raw = String(refreshSplit[1]).replacingOccurrences(of: "hz", with: "")
            guard let value = Double(raw), value > 0 else { return nil }
            refresh = value
        }
        return ResolutionRequest(width: width, height: height, refreshRate: refresh)
    }

    /// Selects the best matching mode.
    ///
    /// - `preferHiDPI == nil` prefers the highest-density mode for the logical size
    ///   (the same choice as `curatedGroups`). For native-looking sizes such as
    ///   `3840x2160` on a 4K panel, the non-HiDPI mode is selected.
    /// - `refreshRate == nil` selects the highest refresh rate available.
    public static func select(
        from modes: [DisplayModeInfo],
        width: Int,
        height: Int,
        refreshRate: Double?,
        preferHiDPI: Bool? = nil
    ) -> DisplayModeInfo? {
        let candidates = candidates(
            in: modes,
            width: width,
            height: height,
            preferHiDPI: preferHiDPI
        )
        guard !candidates.isEmpty else { return nil }

        if let requested = refreshRate {
            let matched = candidates.filter { abs($0.refreshRate - requested) <= 0.6 }
            guard !matched.isEmpty else { return nil }
            return matched.max { lhs, rhs in
                if abs(lhs.refreshRate - rhs.refreshRate) > 0.01 { return lhs.refreshRate < rhs.refreshRate }
                return lhs.id > rhs.id
            }
        }

        return candidates.max { lhs, rhs in
            if abs(lhs.refreshRate - rhs.refreshRate) > 0.01 { return lhs.refreshRate < rhs.refreshRate }
            return lhs.id > rhs.id
        }
    }

    /// Refresh rates available for a logical resolution, used in error messages.
    public static func availableRefreshRates(
        in modes: [DisplayModeInfo],
        width: Int,
        height: Int,
        preferHiDPI: Bool? = nil
    ) -> [Double] {
        let candidates = candidates(
            in: modes,
            width: width,
            height: height,
            preferHiDPI: preferHiDPI
        )
        let rates = Set(candidates.map { Int($0.refreshRate.rounded()) })
        return rates.sorted(by: >).map(Double.init)
    }

    /// Modes of one logical resolution, narrowed by the pixel-density preference.
    private static func candidates(
        in modes: [DisplayModeInfo],
        width: Int,
        height: Int,
        preferHiDPI: Bool?
    ) -> [DisplayModeInfo] {
        let logical = deduplicated(modes).filter { $0.width == width && $0.height == height }
        switch preferHiDPI {
        case .some(true):
            return logical.filter(\.isHiDPI)
        case .some(false):
            return logical.filter { !$0.isHiDPI }
        case .none:
            let bestArea = logical.map(\.pixelArea).max() ?? 0
            return logical.filter { $0.pixelArea == bestArea }
        }
    }
}
