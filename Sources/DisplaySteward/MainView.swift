import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Window metrics

enum WindowMetrics {
    static let windowWidth: CGFloat = 480
    static let columnWidth: CGFloat = 392
}

// MARK: - Main window

/// Root of the main window: a vertically scrollable, centered single column in
/// the same quiet style as Spacedown's settings screen. The window is the app
/// — there is no menu bar item or popover.
struct MainWindowView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView(.vertical) {
            MainContentView(model: model)
        }
    }
}

struct MainContentView: View {
    @ObservedObject var model: AppModel

    private var connectedCount: Int {
        model.displays.filter(\.isConnected).count
    }

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { model.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                header
                    .padding(.top, 20)
                    .padding(.bottom, 16)

                VStack(alignment: .leading, spacing: 17) {
                    if let message = model.message {
                        StatusBanner(message: message)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }

                    scenesSection
                    displaysSection
                    automationSection
                    generalSection
                }
                .frame(width: WindowMetrics.columnWidth, alignment: .leading)
                .animation(.easeInOut(duration: 0.2), value: model.message)
                .animation(.easeInOut(duration: 0.22), value: model.displays)

                footer
                    .padding(.top, 18)
                    .padding(.bottom, 16)
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            model.refreshLaunchAtLoginState()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 0) {
            AppGlyph(size: 64)
            Text("DisplaySteward")
                .font(.system(size: 22, weight: .semibold))
                .padding(.top, 8)
            Text("显示器管家 · 把不用的屏幕收起来，只留下正在用的那一块")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 3)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Scenes

    private var scenesSection: some View {
        section("场景") {
            HStack(spacing: 8) {
                ForEach(BuiltinScene.allCases, id: \.rawValue) { scene in
                    SceneTile(scene: scene, isActive: model.activeSceneID == scene.rawValue) {
                        model.applyScene(scene)
                    }
                }
            }
        }
    }

    // MARK: Displays

    private var displaysSection: some View {
        section("显示器") {
            if model.displays.isEmpty {
                emptyState
            } else {
                VStack(spacing: 8) {
                    ForEach(model.displays) { display in
                        DisplayCard(model: model, display: display, connectedCount: connectedCount)
                    }
                }
            }
            quickActions
                .padding(.top, 6)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "display")
                .font(.system(size: 22, weight: .regular))
                .foregroundStyle(.secondary)
            Text("未发现显示屏")
                .font(.system(size: 13, weight: .medium))
            Text("请检查显示器连接后重新扫描")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            Button("重新扫描") {
                model.rescan()
            }
            .buttonStyle(DSCapsuleButtonStyle())
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .dsCard(connected: false)
    }

    private var quickActions: some View {
        HStack(spacing: 8) {
            Button("断开其余屏幕") {
                model.disconnectOthers()
            }
            .buttonStyle(DSCapsuleButtonStyle())
            .disabled(connectedCount <= 1)
            .opacity(connectedCount <= 1 ? 0.42 : 1)
            .help(connectedCount <= 1 ? "只有一块屏幕亮着时无法继续断开" : "断开除主屏外的全部显示屏")

            Spacer(minLength: 0)

            Button("重新扫描") {
                model.rescan()
            }
            .buttonStyle(DSCapsuleButtonStyle())
            .help("重新读取显示屏与分辨率信息")
        }
    }

    // MARK: Automation

    private var automationSection: some View {
        section("自动化") {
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
            residencyNote
                .padding(.top, 4)
        }
    }

    private var residencyNote: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: model.requiresBackgroundResident ? "circle.fill" : "circle")
                .font(.system(size: 5.5, weight: .semibold))
                .foregroundStyle(model.requiresBackgroundResident ? Color.primary.opacity(0.72) : Color.secondary.opacity(0.7))
                .padding(.top, 4.5)
            Text(model.requiresBackgroundResident
                 ? "已开启自动规则：关闭窗口后应用会留在程序坞继续在后台运行，再次点击程序坞图标即可重新打开本窗口。"
                 : "自动规则均未开启：关闭窗口即退出应用。已设置的屏幕状态会被保留，直到注销或重启。")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    // MARK: General

    private var generalSection: some View {
        section("通用") {
            SettingToggleRow(
                title: "登录时自动启动",
                subtitle: "登录 macOS 后自动启动 DisplaySteward；应用需位于“应用程序”文件夹。",
                isOn: launchBinding
            )
            if let loginItemMessage = model.loginItemMessage {
                Text(loginItemMessage)
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 4)
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            Text("版本 \(AppInfo.version) · MIT 许可")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Text("免费开源。断开仅对当前登录会话生效，重启或注销后自动恢复；关闭应用不会恢复已断开的屏幕。显示管理使用系统私有接口 CGSConfigureDisplayEnabled，不适用于 Mac App Store。")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: WindowMetrics.columnWidth)
        }
    }
}

// MARK: - Display card

private struct DisplayCard: View {
    @ObservedObject var model: AppModel
    let display: DisplayInfo
    let connectedCount: Int

    private var isLastConnected: Bool {
        display.isConnected && connectedCount <= 1
    }

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { display.isConnected },
            set: { newValue in
                if newValue != display.isConnected {
                    model.toggleDisplay(display)
                }
            }
        )
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            statusDot
            VStack(alignment: .leading, spacing: 5) {
                nameRow
                Text(display.isConnected ? display.currentModeLabel : "已断开")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if display.isConnected {
                    controlsRow
                } else {
                    Text("打开右侧开关即可重新连接")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 1)
                }
            }
            Spacer(minLength: 6)
            Toggle("", isOn: toggleBinding)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)
                .disabled(isLastConnected)
                .help(toggleHelp)
                .padding(.top, 1)
        }
        .padding(12)
        .dsCard(connected: display.isConnected)
        .opacity(display.isConnected ? 1 : 0.72)
    }

    private var toggleHelp: String {
        if isLastConnected { return "最后一块亮着的屏幕不可断开" }
        return display.isConnected ? "断开「\(display.name)」" : "重新连接「\(display.name)」"
    }

    private var statusDot: some View {
        ZStack {
            Circle()
                .fill(Color.primary.opacity(display.isConnected ? 0.16 : 0.07))
                .frame(width: 18, height: 18)
            Circle()
                .fill(display.isConnected ? Color.primary.opacity(0.85) : Color.secondary.opacity(0.45))
                .frame(width: 7, height: 7)
        }
        .padding(.top, 1)
    }

    private var nameRow: some View {
        HStack(spacing: 5) {
            Text(display.name)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.middle)
            if display.isMain && display.isConnected {
                Badge(text: "主屏", prominent: true)
            }
            Badge(text: display.kindLabel)
            if display.isMirrored {
                Badge(text: "镜像")
            }
            Spacer(minLength: 0)
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 6) {
            ModeMenu(model: model, display: display)
            if !display.isMain {
                Button("设为主屏") {
                    model.setMain(display)
                }
                .buttonStyle(DSCapsuleButtonStyle())
                .help("将「\(display.name)」设为主屏，并把其他屏幕移到它的右侧")
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 1)
    }
}

// MARK: - Mode menu

private struct ModeMenu: View {
    @ObservedObject var model: AppModel
    let display: DisplayInfo

    @State private var hovering = false
    @State private var anchorBox = ViewAnchorBox()
    @State private var actionHandler = ModeMenuActionHandler()

    var body: some View {
        Button {
            showMenu()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(display.currentMode?.shortLabel ?? "分辨率")
                    .font(.system(size: 11.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .opacity(0.55)
            }
            .foregroundStyle(Color.primary.opacity(0.8))
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(hovering ? 0.10 : 0.065))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .background(ViewAnchor { view in anchorBox.view = view })
        .help("切换分辨率与刷新率")
    }

    private func showMenu() {
        guard let view = anchorBox.view else { return }
        let groups = model.modeGroupsByDisplay[display.id] ?? []
        let currentID = display.currentMode?.id

        let menu = NSMenu()
        menu.autoenablesItems = false

        if groups.isEmpty {
            let item = NSMenuItem(title: "暂无可用模式", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            actionHandler.onSelect = { [weak model, display] modeID in
                model?.setMode(display, modeID: modeID)
            }
            for group in groups {
                let isCurrentGroup = group.modes.contains { $0.id == currentID }
                let groupItem = NSMenuItem(
                    title: isCurrentGroup ? "\(group.title)  ✓" : group.title,
                    action: nil,
                    keyEquivalent: ""
                )
                let submenu = NSMenu()
                submenu.autoenablesItems = false
                for mode in group.modes {
                    let item = NSMenuItem(
                        title: mode.refreshLabel,
                        action: #selector(ModeMenuActionHandler.selectMode(_:)),
                        keyEquivalent: ""
                    )
                    item.target = actionHandler
                    item.representedObject = NSNumber(value: mode.id)
                    item.state = (mode.id == currentID) ? .on : .off
                    submenu.addItem(item)
                }
                groupItem.submenu = submenu
                menu.addItem(groupItem)
            }
        }

        // Top-left of the menu is placed at the bottom-left of the button.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: view)
    }
}

private final class ViewAnchorBox {
    weak var view: NSView?
}

private struct ViewAnchor: NSViewRepresentable {
    let onMake: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        onMake(view)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        onMake(nsView)
    }
}

private final class ModeMenuActionHandler: NSObject {
    var onSelect: ((Int32) -> Void)?

    @objc func selectMode(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        onSelect?(number.int32Value)
    }
}
