import Foundation

/// Tiny helper for comparing dotted release versions ("2.1.0", "v2.2", "3.0.0-beta").
public enum SemanticVersion {
    /// True when `candidate` is strictly newer than `current`.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let newer = components(candidate)
        let older = components(current)
        let count = max(newer.count, older.count)
        for index in 0..<count {
            let lhs = index < newer.count ? newer[index] : 0
            let rhs = index < older.count ? older[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    public static func components(_ raw: String) -> [Int] {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        if let cut = text.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            text = String(text[..<cut])
        }
        return text.split(separator: ".").map { Int($0) ?? 0 }
    }
}
