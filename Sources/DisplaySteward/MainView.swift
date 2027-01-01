import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Window metrics

enum WindowMetrics {
    static let windowWidth: CGFloat = 520
    static let columnWidth: CGFloat = 432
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

    @State private var isCheckingUpdates = false
    @State private var rescanFeedback = false
    @State private var rescanResetWork: DispatchWorkItem?

    private var connectedCount: Int {
        model.displays.filter(\.isConnected).count
    }

    private var launchBinding: Binding<Bool> {
        Binding(
            get: { model.launchAtLogin },
            set: { model.setLaunchAtLogin($0) }
        )
    }

    private var errorPresented: Binding<Bool> {
        Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )
    }

    var body: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                header
                    .padding(.top, 22)
                    .padding(.bottom, 18)

                VStack(alignment: .leading, spacing: 20) {
                    displaysSection
                    generalSection
                }
                .frame(width: WindowMetrics.columnWidth, alignment: .leading)
                .animation(.easeInOut(duration: 0.22), value: model.displays)

                footer
                    .padding(.top, 22)
                    .padding(.bottom, 18)
            }
            Spacer(minLength: 0)
        }
        .onAppear {
            model.refreshLaunchAtLoginState()
        }
        .alert("操作未完成", isPresented: errorPresented) {
            Button("好", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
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
            HStack(alignment: .center, spacing: 8) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 22)
            .padding(.bottom, 2)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Displays

    private var displaysSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                SectionLabel("显示器")
                Spacer(minLength: 0)
                Button {
                    triggerRescan()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: rescanFeedback ? "checkmark" : "arrow.clockwise")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(rescanFeedback ? "已刷新" : "重新扫描")
                    }
                    .frame(minWidth: 50)
                }
                .buttonStyle(DSCapsuleButtonStyle(compact: true))
                .help("重新读取显示屏与分辨率信息，并重新检查屏幕状态")
            }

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
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .dsCard(connected: false)
    }

    // MARK: General

    private var generalSection: some View {
        section("通用") {
            SettingToggleRow(title: "登录时自动启动", isOn: launchBinding)
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Text("版本 \(AppInfo.version) · MIT 许可")
                .foregroundStyle(.tertiary)
            Text("·")
                .foregroundStyle(.tertiary)
            FooterLinkButton(title: "检查更新", isEnabled: !isCheckingUpdates) {
                checkForUpdates()
            }
            .help("到 GitHub 查看是否有新版本")
            Text("·")
                .foregroundStyle(.tertiary)
            FooterLinkButton(title: "重置配置") {
                confirmReset()
            }
            .help("重新连接所有屏幕并关闭登录时自动启动")
        }
        .font(.system(size: 11))
    }

    // MARK: Actions

    /// Re-reads displays and gives immediate feedback on the button itself,
    /// then rests back to "重新扫描" after a moment.
    private func triggerRescan() {
        model.rescan()
        rescanResetWork?.cancel()
        withAnimation(.easeOut(duration: 0.12)) {
            rescanFeedback = true
        }
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.2)) {
                rescanFeedback = false
            }
        }
        rescanResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
    }

    private func checkForUpdates() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        UpdateChecker.check { result in
            isCheckingUpdates = false
            presentUpdateResult(result)
        }
    }

    private func presentUpdateResult(_ result: UpdateCheckResult) {
        let alert = NSAlert()
        switch result {
        case .upToDate(let current):
            alert.messageText = "已是最新版本"
            alert.informativeText = "当前安装的是 DisplaySteward \(current)，已是最新版本。"
            alert.addButton(withTitle: "好")
            alert.runModal()
        case .updateAvailable(let info):
            alert.messageText = "发现新版本 \(info.version)"
            alert.informativeText = "当前版本 \(AppInfo.version)，最新版本 \(info.version)。点击“前往下载”打开发布页面。"
            alert.addButton(withTitle: "前往下载")
            alert.addButton(withTitle: "稍后")
            if alert.runModal() == .alertFirstButtonReturn {
                NSWorkspace.shared.open(info.releaseURL)
            }
        case .failure(let reason):
            alert.messageText = "检查更新失败"
            alert.informativeText = "\(reason)\n\n请检查网络连接后重试。"
            alert.addButton(withTitle: "好")
            alert.runModal()
        }
    }

    private func confirmReset() {
        let alert = NSAlert()
        alert.messageText = "恢复默认配置？"
        alert.informativeText = "将重新连接所有已断开的屏幕，并关闭登录时自动启动。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "重置")
        if alert.runModal() == .alertSecondButtonReturn {
            model.resetConfiguration()
        }
    }
}

// MARK: - Footer link

private struct FooterLinkButton: View {
    let title: String
    var isEnabled = true
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(hovering && isEnabled ? Color.primary.opacity(0.85) : Color.secondary)
                .opacity(isEnabled ? 1 : 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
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
            VStack(alignment: .leading, spacing: 6) {
                nameRow
                if display.isConnected {
                    controlsRow
                } else {
                    Text("已断开")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Text("打开右侧开关即可重新连接")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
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
            ResolutionMenu(model: model, display: display)
            RefreshRateMenu(model: model, display: display)
            if !display.isMain {
                Button("设为主屏") {
                    model.setMain(display)
                }
                .buttonStyle(DSCapsuleButtonStyle())
                .help("将「\(display.name)」设为主屏，并把其他屏幕移到它的右侧")
            }
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Resolution & refresh rate menus

private struct ResolutionMenu: View {
    @ObservedObject var model: AppModel
    let display: DisplayInfo

    var body: some View {
        let groups = model.modeGroupsByDisplay[display.id] ?? []
        let currentID = display.currentMode?.id
        let currentGroup = groups.first { group in group.modes.contains { $0.id == currentID } }
        let title = currentGroup?.title ?? display.currentMode?.resolutionLabel ?? "分辨率"

        ChoiceMenuButton(title: title, systemImage: "aspectratio", isEnabled: !groups.isEmpty) {
            groups.map { group in
                ChoiceMenuButton.Item(title: group.title, isSelected: group.id == currentGroup?.id) {
                    model.selectResolution(display, groupID: group.id)
                }
            }
        }
        .help("选择分辨率")
    }
}

private struct RefreshRateMenu: View {
    @ObservedObject var model: AppModel
    let display: DisplayInfo

    var body: some View {
        let current = display.currentMode
        let groups = model.modeGroupsByDisplay[display.id] ?? []
        let currentGroup = groups.first { group in group.modes.contains { $0.id == current?.id } }
        let modes = currentGroup?.modes ?? (current.map { [$0] } ?? [])
        let title = current?.refreshLabel ?? "刷新率"

        ChoiceMenuButton(title: title, systemImage: "clock", isEnabled: modes.count > 0) {
            modes.map { mode in
                ChoiceMenuButton.Item(title: mode.refreshLabel, isSelected: mode.id == current?.id) {
                    model.selectRefreshRate(display, refreshRate: mode.refreshRate)
                }
            }
        }
        .help("选择刷新率")
    }
}

// MARK: - Capsule popup menu button

private struct ChoiceMenuButton: View {
    struct Item {
        let title: String
        let isSelected: Bool
        let action: () -> Void
    }

    let title: String
    var systemImage: String? = nil
    var isEnabled = true
    let items: () -> [Item]

    @State private var hovering = false
    @State private var anchorBox = ViewAnchorBox()
    @State private var handler = ChoiceMenuHandler()

    var body: some View {
        Button {
            showMenu()
        } label: {
            HStack(spacing: 4) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 7, weight: .semibold))
                    .opacity(0.55)
            }
            .foregroundStyle(Color.primary.opacity(isEnabled ? (hovering ? 0.95 : 0.8) : 0.4))
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.primary.opacity(hovering && isEnabled ? 0.10 : 0.065))
            )
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .background(ViewAnchor { view in anchorBox.view = view })
    }

    private func showMenu() {
        guard let view = anchorBox.view else { return }
        let choices = items()
        guard !choices.isEmpty else { return }

        let menu = NSMenu()
        menu.autoenablesItems = false
        handler.actions = choices.map(\.action)
        for (index, choice) in choices.enumerated() {
            let item = NSMenuItem(
                title: choice.title,
                action: #selector(ChoiceMenuHandler.select(_:)),
                keyEquivalent: ""
            )
            item.target = handler
            item.tag = index
            item.state = choice.isSelected ? .on : .off
            menu.addItem(item)
        }
        // Top-left of the menu is placed at the bottom-left of the button.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: 0), in: view)
    }
}

private final class ChoiceMenuHandler: NSObject {
    var actions: [() -> Void] = []

    @objc func select(_ sender: NSMenuItem) {
        guard sender.tag >= 0, sender.tag < actions.count else { return }
        actions[sender.tag]()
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
