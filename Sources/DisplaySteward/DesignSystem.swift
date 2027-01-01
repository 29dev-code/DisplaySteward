import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Shared visual language

enum AppInfo {
    /// Marketing version from Info.plist (falls back to the source default when
    /// running outside a bundle, e.g. during development snapshots).
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0.1"
    }
}

extension BuiltinScene {
    var symbolName: String {
        switch self {
        case .onlyExternal: return "display"
        case .extend: return "rectangle.split.2x1"
        case .restore: return "arrow.counterclockwise"
        }
    }
}

struct SectionLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

struct Badge: View {
    let text: String
    var prominent = false

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(prominent ? Color.primary.opacity(0.9) : Color.secondary)
            .padding(.horizontal, 5.5)
            .padding(.vertical, 2)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(prominent ? 0.11 : 0.06))
            )
            .fixedSize()
    }
}

struct StatusBanner: View {
    let message: AppModel.StatusMessage

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(message.isError ? Color.orange : Color.primary.opacity(0.72))
                .padding(.top, 0.5)
            Text(message.text)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(message.isError ? Color.orange.opacity(0.11) : Color.primary.opacity(0.06))
        )
    }
}

struct DSIconButton: View {
    let systemName: String
    var help: String = ""
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovering ? Color.primary : Color.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(hovering ? 0.08 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(help)
    }
}

struct DSCapsuleButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(prominent ? Color.primary : Color.primary.opacity(0.82))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(prominent
                          ? (configuration.isPressed ? 0.20 : 0.12)
                          : (configuration.isPressed ? 0.11 : 0.065)))
            )
            .contentShape(Capsule(style: .continuous))
            .opacity(configuration.isPressed ? 0.86 : 1)
    }
}

struct SceneTile: View {
    let scene: BuiltinScene
    let isActive: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: scene.symbolName)
                    .font(.system(size: 15, weight: .medium))
                Text(scene.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(isActive ? Color.primary : Color.primary.opacity(hovering ? 0.95 : 0.72))
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(isActive ? 0.12 : (hovering ? 0.075 : 0.045)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(Color.primary.opacity(isActive ? 0.24 : 0), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.18), value: isActive)
        .help(scene.detail)
    }
}

struct CardBackground: ViewModifier {
    var connected = true

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(Color.primary.opacity(connected ? 0.055 : 0.028))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Color.primary.opacity(connected ? 0.075 : 0.05), lineWidth: 1)
            )
    }
}

extension View {
    func dsCard(connected: Bool = true) -> some View {
        modifier(CardBackground(connected: connected))
    }
}

/// The app icon itself (charcoal squircle, white display glyph from
/// `Tools/make_icon.swift`) — keeps in-app branding identical to the Dock icon.
struct AppGlyph: View {
    var size: CGFloat = 32

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

// MARK: - Settings building blocks

struct SettingToggleRow: View {
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 8.5)
    }
}
