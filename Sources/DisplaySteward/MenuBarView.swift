import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Menu bar label

struct MenuBarLabel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Image(systemName: symbolName)
    }

    private var symbolName: String {
        let connected = model.displays.filter(\.isConnected).count
        return connected >= 2 ? "display.2" : "display"
    }
}

// MARK: - Popover

struct MenuBarView: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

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
        VStack(alignment: .leading, spacing: 14) {
            header

            if let message = model.message {
                StatusBanner(message: message)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            scenesSection
            displaysSection
            quickActions
            footer
        }
        .padding(16)
        .frame(width: 388)
        .background(.regularMaterial)
        .animation(.easeInOut(duration: 0.2), value: model.message)
        .animation(.easeInOut(duration: 0.22), value: model.displays)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            AppGlyph(size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("DisplaySteward")
                    .font(.system(size: 14, weight: .semibold))
                Text(headerSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            DSIconButton(systemName: "gearshape", help: "设置") {
                openSettings()
            }
            DSIconButton(systemName: "power", help: "退出 DisplaySteward") {
                NSApp.terminate(nil)
            }
        }
    }

    private var headerSubtitle: String {
        if model.displays.isEmpty {
            return "未发现显示屏"
        }
        if connectedCount == model.displays.count {
            return "\(connectedCount) 块显示屏已连接"
        }
        return "\(connectedCount) / \(model.displays.count) 块显示屏已连接"
    }

    private func openSettings() {
        openWindow(id: "settings")
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: Scenes

    private var scenesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("场景")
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
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("显示器")
            if model.displays.isEmpty {
                emptyState
            } else {
                VStack(spacing: 8) {
                    ForEach(model.displays) { display in
                        DisplayCard(model: model, display: display, connectedCount: connectedCount)
                    }
                }
            }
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

    // MARK: Quick actions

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

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Toggle("登录时启动", isOn: launchBinding)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 8)
                Text("v1.0.0")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
            if let loginItemMessage = model.loginItemMessage {
                Text(loginItemMessage)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 2)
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
                .fill(display.isConnected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.07))
                .frame(width: 18, height: 18)
            Circle()
                .fill(display.isConnected ? Color.accentColor : Color.secondary.opacity(0.5))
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
