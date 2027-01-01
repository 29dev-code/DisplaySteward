import DisplayStewardCore
import SwiftUI

// MARK: - Display card

struct DisplayCard: View {
    @ObservedObject var model: AppModel
    let display: DisplayInfo
    let connectedCount: Int

    /// Both cards — connected or not — reserve the same height for their
    /// second row, so a disconnected card is exactly as tall as a live one.
    private static let secondRowHeight: CGFloat = 24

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
                Group {
                    if display.isConnected {
                        controlsRow
                    } else {
                        HStack(spacing: 0) {
                            Text("已断开")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(height: Self.secondRowHeight)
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
