import AppKit
import Carbon.HIToolbox
import Foundation

// MARK: - Key combos

struct KeyCombo: Codable, Equatable, Hashable {
    /// Virtual key code (`kVK_*`).
    var keyCode: UInt32
    /// Carbon modifier mask (`controlKey`, `optionKey`, `shiftKey`, `cmdKey`).
    var modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Creates a combo from a key event. Returns nil unless a real modifier
    /// (Control, Option or Command) is held, so plain typing cannot register a shortcut.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
        guard flags.contains(.control) || flags.contains(.option) || flags.contains(.command) else {
            return nil
        }
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon)
    }

    var displayString: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        text += KeyCombo.keyName(for: keyCode)
        return text
    }

    static func keyName(for keyCode: UInt32) -> String {
        if let name = keyNames[Int(keyCode)] { return name }
        return "Key \(keyCode)"
    }

    private static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "Esc",
        kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4",
        kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8",
        kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
}

// MARK: - Hot key actions

enum HotKeyAction: String, CaseIterable, Codable, Hashable {
    case toggleBuiltin
    case onlyExternal
    case restoreAll

    var title: String {
        switch self {
        case .toggleBuiltin: return "切换内建屏"
        case .onlyExternal: return "仅外接屏"
        case .restoreAll: return "全部恢复"
        }
    }

    var subtitle: String {
        switch self {
        case .toggleBuiltin: return "在有外接屏时断开或重新连接内建显示屏"
        case .onlyExternal: return "应用“仅外接屏”场景"
        case .restoreAll: return "重新连接全部已断开的显示屏"
        }
    }

    var carbonID: UInt32 {
        switch self {
        case .toggleBuiltin: return 1
        case .onlyExternal: return 2
        case .restoreAll: return 3
        }
    }

    var defaultCombo: KeyCombo {
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        switch self {
        case .toggleBuiltin: return KeyCombo(keyCode: UInt32(kVK_ANSI_B), modifiers: modifiers)
        case .onlyExternal: return KeyCombo(keyCode: UInt32(kVK_ANSI_E), modifiers: modifiers)
        case .restoreAll: return KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: modifiers)
        }
    }
}

// MARK: - Stored preferences

/// App preferences backed by `UserDefaults`. Runtime display state (parked
/// displays, active scene, known names) lives in `StateStore` instead, because
/// it is shared with the CLI and the watchdog process.
final class AppSettings {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    private enum Key {
        static let autoDisconnect = "autoDisconnectBuiltinOnExternal"
        static let autoRestore = "autoRestoreBuiltinOnUnplug"
        static let reapplyWake = "reapplySceneAfterWake"
        static let hotKeys = "hotKeys.v1"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.autoDisconnect: false,
            Key.autoRestore: true,
            Key.reapplyWake: true,
        ])
    }

    var autoDisconnectBuiltinOnExternal: Bool {
        get { defaults.bool(forKey: Key.autoDisconnect) }
        set { defaults.set(newValue, forKey: Key.autoDisconnect) }
    }

    var autoRestoreBuiltinOnUnplug: Bool {
        get { defaults.bool(forKey: Key.autoRestore) }
        set { defaults.set(newValue, forKey: Key.autoRestore) }
    }

    var reapplySceneAfterWake: Bool {
        get { defaults.bool(forKey: Key.reapplyWake) }
        set { defaults.set(newValue, forKey: Key.reapplyWake) }
    }

    /// When no stored dictionary exists yet, every action gets its default combo.
    /// Once the user edits shortcuts the full dictionary is persisted, so clearing
    /// an action (no entry) stays cleared across launches.
    var hotKeys: [HotKeyAction: KeyCombo] {
        get {
            guard let data = defaults.data(forKey: Key.hotKeys),
                  let decoded = try? JSONDecoder().decode([String: KeyCombo].self, from: data) else {
                return Dictionary(uniqueKeysWithValues: HotKeyAction.allCases.map { ($0, $0.defaultCombo) })
            }
            var result: [HotKeyAction: KeyCombo] = [:]
            for action in HotKeyAction.allCases {
                result[action] = decoded[action.rawValue]
            }
            return result
        }
        set {
            var encoded: [String: KeyCombo] = [:]
            for (action, combo) in newValue {
                encoded[action.rawValue] = combo
            }
            if let data = try? JSONEncoder().encode(encoded) {
                defaults.set(data, forKey: Key.hotKeys)
            }
        }
    }
}
