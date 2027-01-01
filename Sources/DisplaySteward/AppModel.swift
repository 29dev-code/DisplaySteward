import AppKit
import Combine
import CoreGraphics
import DisplayStewardCore
import Foundation

/// Application state and orchestration: display refresh, user actions, the
/// built-in safeguards, launch-at-login and the crash watchdog.
/// All members are used from the main thread.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    // MARK: - Published UI state

    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var modeGroupsByDisplay: [CGDirectDisplayID: [DisplayModeGroup]] = [:]
    @Published private(set) var launchAtLogin = false
    /// Set when an operation fails; the UI shows it as a modal alert so the
    /// window layout never shifts.
    @Published var errorMessage: String?

    // MARK: - Private state

    private let settings = AppSettings.shared
    private let service = DisplayService()
    private lazy var watchdog = WatchdogController(stateStore: service.stateStore)

    private let refreshTask = DelayedTask()
    private let evaluateTask = DelayedTask()
    private let wakeTask = DelayedTask()

    private var started = false
    private var previewOnly = false
    private var isShuttingDown = false
    private var workspaceObservers: [NSObjectProtocol] = []

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        refreshDisplays()
        rememberDesiredLayout()

        registerReconfigurationCallback()
        installWorkspaceObservers()
        refreshLaunchAtLoginState()
        watchdog.start()

        // Run the safeguards once things have settled after launch.
        scheduleEvaluation(after: 1.0)
    }

    /// Visual preview mode used during development (`DISPLAYSTEWARD_PREVIEW`):
    /// loads display state without starting safeguards or the watchdog.
    func startPreview() {
        guard !started else { return }
        started = true
        previewOnly = true
        refreshDisplays()
        refreshLaunchAtLoginState()
    }

    func shutdown() {
        guard !isShuttingDown else { return }
        isShuttingDown = true

        refreshTask.cancel()
        evaluateTask.cancel()
        wakeTask.cancel()

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            workspaceCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        guard started, !previewOnly else { return }

        // Closing the app or quitting keeps displays exactly as configured —
        // parked screens stay parked. Only release the watchdog, which exits
        // without touching the displays.
        watchdog.release()
    }

    // MARK: - Refresh

    @discardableResult
    func refreshDisplays() -> DisplaySnapshot {
        let snap = service.snapshot()

        if displays != snap.displays {
            displays = snap.displays
        }

        var groups: [CGDirectDisplayID: [DisplayModeGroup]] = [:]
        for display in snap.connectedDisplays {
            groups[display.id] = service.curatedModeGroups(for: display.id)
        }
        if groups != modeGroupsByDisplay {
            modeGroupsByDisplay = groups
        }
        return snap
    }

    /// Re-reads displays and their mode lists, then re-runs the safeguards
    /// (e.g. restores the built-in display if every external one is gone).
    func rescan() {
        refreshDisplays()
        scheduleEvaluation(after: 0.05)
    }

    // MARK: - User actions

    func toggleDisplay(_ display: DisplayInfo) {
        performUserAction {
            service.setEnabled(display.id, !display.isConnected)
        }
    }

    func setMain(_ display: DisplayInfo) {
        performUserAction {
            service.setMain(display.id)
        }
    }

    /// Switches the display to another resolution, keeping the current refresh
    /// rate when the new resolution offers it.
    func selectResolution(_ display: DisplayInfo, groupID: String) {
        guard let groups = modeGroupsByDisplay[display.id],
              let group = groups.first(where: { $0.id == groupID }),
              !group.modes.isEmpty else { return }
        let target: DisplayModeInfo?
        if let currentRate = display.currentMode?.refreshRate,
           let sameRate = group.modes.min(by: { abs($0.refreshRate - currentRate) < abs($1.refreshRate - currentRate) }) {
            target = sameRate
        } else {
            target = group.modes.first
        }
        guard let target else { return }
        selectMode(target, for: display)
    }

    /// Switches the display to another refresh rate within the current resolution.
    func selectRefreshRate(_ display: DisplayInfo, refreshRate: Double) {
        guard let current = display.currentMode else { return }
        let groups = modeGroupsByDisplay[display.id] ?? []
        let group = groups.first { group in group.modes.contains { $0.id == current.id } }
            ?? groups.first {
                $0.width == current.width && $0.height == current.height
                    && $0.pixelWidth == current.pixelWidth && $0.pixelHeight == current.pixelHeight
            }
        let modes = group?.modes ?? [current]
        guard let target = modes.first(where: { abs($0.refreshRate - refreshRate) < 0.6 }) else { return }
        selectMode(target, for: display)
    }

    private func selectMode(_ mode: DisplayModeInfo, for display: DisplayInfo) {
        guard mode.id != display.currentMode?.id else { return }
        performUserAction {
            service.setMode(display.id, modeID: mode.id)
        }
    }

    private func performUserAction(_ action: () -> OperationOutcome) {
        guard !isShuttingDown else { return }

        // A deliberate user action overrides any pending automatic evaluation.
        evaluateTask.cancel()

        presentOutcome(action())
        refreshDisplays()
        rememberDesiredLayout()
    }

    /// Records which displays are currently switched off, so the wake behaviour
    /// can re-apply the same choice later.
    private func rememberDesiredLayout() {
        let parked = displays.filter { !$0.isConnected }.map { String($0.id) }.sorted()
        if settings.desiredParkedDisplayIDs != parked {
            settings.desiredParkedDisplayIDs = parked
        }
    }

    private func presentOutcome(_ outcome: OperationOutcome) {
        if outcome.ok {
            errorMessage = nil
        } else {
            presentError(outcome.message)
        }
    }

    private func presentError(_ message: String) {
        NSSound.beep()
        errorMessage = message
    }

    // MARK: - Reconfiguration & wake

    private func registerReconfigurationCallback() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        CGDisplayRegisterReconfigurationCallback({ _, flags, userInfo in
            guard !flags.contains(.beginConfigurationFlag), let userInfo else { return }
            let model = Unmanaged<AppModel>.fromOpaque(userInfo).takeUnretainedValue()
            DispatchQueue.main.async {
                model.handleDisplayReconfiguration()
            }
        }, context)
    }

    private func handleDisplayReconfiguration() {
        guard !isShuttingDown else { return }

        refreshTask.schedule(after: 0.15) { [weak self] in
            self?.refreshDisplays()
        }
        scheduleEvaluation(after: 0.9)
    }

    private func installWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let handler: (Notification) -> Void = { [weak self] _ in
            self?.handleWake()
        }
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: handler))
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: handler))
    }

    private func handleWake() {
        guard !isShuttingDown else { return }
        wakeTask.schedule(after: 2.0) { [weak self] in
            self?.reapplyAfterWake()
        }
    }

    private func reapplyAfterWake() {
        guard !isShuttingDown else { return }
        let snap = refreshDisplays()

        // Re-park every display the user had switched off that the system may
        // have switched back on across sleep. `setEnabled` keeps the last-lit
        // guard, so this can never turn everything dark.
        let desired = Set(settings.desiredParkedDisplayIDs.compactMap { CGDirectDisplayID($0) })
        let toPark = snap.displays.filter { $0.isConnected && desired.contains($0.id) }
        for display in toPark where service.setEnabled(display.id, false).ok {
            refreshDisplays()
        }

        scheduleEvaluation(after: 0.4)
    }

    // MARK: - Safeguards

    private func scheduleEvaluation(after delay: TimeInterval, blackoutAttempt: Int = 0) {
        evaluateTask.schedule(after: delay) { [weak self] in
            self?.evaluateSafeguards(blackoutAttempt: blackoutAttempt)
        }
    }

    private func evaluateSafeguards(blackoutAttempt: Int) {
        guard !isShuttingDown else { return }
        let snap = refreshDisplays()

        // 1. Safety: never leave every real display dark.
        if snap.connectedDisplays.isEmpty {
            let result = service.restoreAnyDisplay()
            if result.display != nil {
                refreshDisplays()
                rememberDesiredLayout()
                return
            }
            if blackoutAttempt < 5 {
                scheduleEvaluation(after: 0.8, blackoutAttempt: blackoutAttempt + 1)
                return
            }
            presentError("没有亮着的显示屏，且无法自动恢复：\(result.outcome.message)")
            return
        }

        // 2. With every external display gone, the built-in display must come
        //    back on — otherwise the Mac would be left without a usable screen.
        let hasExternal = snap.externals.contains(where: \.isConnected)
        if !hasExternal, let builtin = snap.builtin, !builtin.isConnected {
            if service.setEnabled(builtin.id, true).ok {
                refreshDisplays()
                rememberDesiredLayout()
            }
        }
    }

    // MARK: - Launch at login

    func refreshLaunchAtLoginState() {
        let enabled = LaunchAtLogin.isEnabled
        if launchAtLogin != enabled {
            launchAtLogin = enabled
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            let actual = LaunchAtLogin.isEnabled
            launchAtLogin = actual
            if enabled && !actual {
                errorMessage = LaunchAtLogin.requiresApproval
                    ? "请在“系统设置 → 通用 → 登录项”中允许 DisplaySteward"
                    : "登录项未能启用（\(LaunchAtLogin.currentDescription)）"
            } else {
                errorMessage = nil
            }
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            presentError("无法更新登录项：\(error.localizedDescription)")
        }
    }
}
