import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Window metrics

enum WindowMetrics {
    static let windowWidth: CGFloat = 520
    static let columnWidth: CGFloat = 432
}

// MARK: - Shared visual language

enum AppInfo {
    /// Marketing version from Info.plist (falls back to the source default when
    /// running outside a bundle, e.g. during development snapshots).
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.3.0"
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

struct DSCapsuleButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 11 : 11.5, weight: .medium))
            .foregroundStyle(prominent ? Color.primary : Color.primary.opacity(0.82))
            .padding(.horizontal, compact ? 8 : 9)
            .padding(.vertical, compact ? 3.5 : 4.5)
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
    var subtitle: String = ""
    @Binding var isOn: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, subtitle.isEmpty ? 9.5 : 7)
    }
}
