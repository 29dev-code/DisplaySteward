import DisplayStewardCore
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { model.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                header

                SettingsCard("通用") {
                    SettingToggleRow(
                        title: "登录时自动启动",
                        subtitle: "登录 macOS 后在后台运行 DisplaySteward。应用需位于“应用程序”文件夹。",
                        isOn: launchBinding
                    )
                    if let loginItemMessage = model.loginItemMessage {
                        Text(loginItemMessage)
                            .font(.system(size: 11))
                            .foregroundStyle(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 9)
                    }
                }

                SettingsCard("自动化") {
                    SettingToggleRow(
                        title: "连接外接屏时自动断开内建屏",
                        subtitle: "当新的外接显示器接入时，自动断开内建显示屏，仅保留外接屏。",
                        isOn: $model.autoDisconnectBuiltinOnExternal
                    )
                    SettingToggleRow(
                        title: "外接屏全部断开时恢复内建屏",
                        subtitle: "拔掉所有外接显示器后，自动点亮内建显示屏。",
                        isOn: $model.autoRestoreBuiltinOnUnplug
                    )
                    SettingToggleRow(
                        title: "睡眠唤醒后重新应用场景",
                        subtitle: "唤醒后重新应用最近一次使用的场景预设，例如“仅外接屏”。",
                        isOn: $model.reapplySceneAfterWake
                    )
                }

                SettingsCard("全局快捷键") {
                    ForEach(HotKeyAction.allCases, id: \.self) { action in
                        HotKeyRow(model: model, action: action)
                    }
                    Text("点击按键后按下新组合键；Delete 清除，Esc 取消。快捷键全局生效，无需辅助功能权限。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 1)
                        .padding(.bottom, 9)
                }

                SettingsCard("关于") {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Text("DisplaySteward")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.primary)
                            Badge(text: "1.0.0")
                            Badge(text: "MIT")
                            Spacer(minLength: 0)
                        }
                        Text("免费、开源的 macOS 菜单栏显示器管家：软断开与重连、场景预设、自动化规则、快捷键与命令行工具。")
                        Text("断开仅对当前登录会话生效，重启或注销后自动恢复；登录界面与开机早期仍会显示内建屏。显示管理使用系统私有接口 CGSConfigureDisplayEnabled，不适用于 Mac App Store。")
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 9)
                }
            }
            .padding(16)
        }
        .frame(width: 540, height: 700)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            model.refreshLaunchAtLoginState()
        }
        .onDisappear {
            if model.recordingAction != nil {
                model.cancelHotKeyRecording()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            AppGlyph(size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("DisplaySteward")
                    .font(.system(size: 18, weight: .semibold))
                Text("显示器管家 · 设置")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 2)
    }
}

// MARK: - Hot key row

private struct HotKeyRow: View {
    @ObservedObject var model: AppModel
    let action: HotKeyAction

    @State private var hovering = false

    private var isRecording: Bool {
        model.recordingAction == action
    }

    private var isFailed: Bool {
        model.failedHotKeys.contains(action)
    }

    private var buttonTitle: String {
        if isRecording { return "请按下快捷键…" }
        if let combo = model.hotKeys[action] { return combo.displayString }
        return "未设置"
    }

    private var buttonForeground: Color {
        if isRecording { return .accentColor }
        if isFailed { return .orange }
        if model.hotKeys[action] == nil { return .secondary }
        return Color.primary.opacity(0.85)
    }

    private var buttonBackground: Color {
        if isRecording { return Color.accentColor.opacity(0.15) }
        if isFailed { return Color.orange.opacity(0.10) }
        return Color.primary.opacity(hovering ? 0.09 : 0.055)
    }

    private var buttonBorder: Color {
        if isRecording { return Color.accentColor.opacity(0.55) }
        if isFailed { return Color.orange.opacity(0.45) }
        return Color.primary.opacity(0.08)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.system(size: 13, weight: .medium))
                if isFailed && !isRecording {
                    Text("注册失败，可能已被其他应用或系统快捷键占用")
                        .font(.system(size: 11))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(action.subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            Button {
                if isRecording {
                    model.cancelHotKeyRecording()
                } else {
                    model.recordingAction = action
                }
            } label: {
                Text(buttonTitle)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(buttonForeground)
                    .lineLimit(1)
                    .frame(width: 132)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(buttonBackground)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(buttonBorder, lineWidth: 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
            .animation(.easeOut(duration: 0.12), value: isRecording)
            .help(isRecording ? "按下新的组合键，Delete 清除，Esc 取消" : "点击后按下新的组合键")
        }
        .padding(.vertical, 7.5)
    }
}
