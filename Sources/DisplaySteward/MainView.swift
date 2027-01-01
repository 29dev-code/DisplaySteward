import AppKit
import DisplayStewardCore
import SwiftUI

// MARK: - Main window

/// Root of the main window: a vertically scrollable, centered single column.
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
        }
    }

    // MARK: Displays

    private var displaysSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                SectionLabel("显示器")
                Spacer(minLength: 0)
                RescanButton {
                    model.rescan()
                }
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
        SettingToggleRow(title: "登录时自动启动", isOn: launchBinding)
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
        }
        .font(.system(size: 11))
    }

    // MARK: Actions

    private func checkForUpdates() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        UpdateChecker.check { result in
            isCheckingUpdates = false
            UpdateAlertPresenter.present(result)
        }
    }
}

// MARK: - Rescan button

/// "重新扫描" capsule button that briefly shows "✓ 已刷新" (and disables
/// itself) after being pressed, giving immediate feedback without moving the
/// surrounding layout.
private struct RescanButton: View {
    let action: () -> Void

    @State private var showingFeedback = false
    @State private var resetWork: DispatchWorkItem?

    var body: some View {
        Button(action: trigger) {
            HStack(spacing: 4) {
                Image(systemName: showingFeedback ? "checkmark" : "arrow.clockwise")
                    .font(.system(size: 9.5, weight: .semibold))
                Text(showingFeedback ? "已刷新" : "重新扫描")
            }
            .frame(minWidth: 50)
        }
        .buttonStyle(DSCapsuleButtonStyle(compact: true))
        .disabled(showingFeedback)
        .help("重新读取显示屏与分辨率信息，并重新检查屏幕状态")
    }

    private func trigger() {
        action()
        resetWork?.cancel()
        withAnimation(.easeOut(duration: 0.12)) {
            showingFeedback = true
        }
        let work = DispatchWorkItem {
            withAnimation(.easeOut(duration: 0.2)) {
                showingFeedback = false
            }
        }
        resetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: work)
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
