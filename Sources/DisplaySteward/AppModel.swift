import AppKit
import Combine
import CoreGraphics
import DisplayStewardCore
import Foundation

/// Application state and orchestration: display refresh, user actions,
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
    private var started = false
    private var previewOnly = false
    private var isShuttingDown = false

    private var refreshWork: DispatchWorkItem?
    private var evaluateWork: DispatchWorkItem?
    private var wakeWork: DispatchWorkItem?

    private var workspaceObservers: [NSObjectProtocol] = []

    private var watchdogProcess: Process?
    private var watchdogPipe: Pipe?
    private var watchdogToken: String?

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        refreshDisplays()
        rememberDesiredLayout()

        registerReconfigurationCallback()
        installWorkspaceObservers()
        refreshLaunchAtLoginState()
        startWatchdog()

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

        refreshWork?.cancel()
        evaluateWork?.cancel()
        wakeWork?.cancel()

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            workspaceCenter.removeObserver(observer)
        }
        workspaceObservers.removeAll()

        guard started, !previewOnly else { return }

        // Closing the app or quitting keeps displays exactly as configured —
        // parked screens stay parked. Only release the watchdog: clearing the
        // token before closing the pipe makes the helper exit without touching
        // the displays.
        let token = watchdogToken
        service.stateStore.mutate { state in
            if let token, state.watchdogToken == token {
                state.watchdogToken = nil
            }
        }
        watchdogToken = nil

        if let watchdogPipe {
            try? watchdogPipe.fileHandleForWriting.close()
        }
        watchdogPipe = nil
        watchdogProcess = nil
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
        if target.id != display.currentMode?.id {
            performUserAction {
                service.setMode(display.id, modeID: target.id)
            }
        }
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
        if target.id != current.id {
            performUserAction {
                service.setMode(display.id, modeID: target.id)
            }
        }
    }

    private func performUserAction(_ action: () -> OperationOutcome) {
        guard !isShuttingDown else { return }

        // A deliberate user action overrides any pending automatic evaluation.
        evaluateWork?.cancel()

        let outcome = action()
        if outcome.ok {
            errorMessage = nil
        } else {
            NSSound.beep()
            errorMessage = outcome.message
        }
        refreshDisplays()
        rememberDesiredLayout()
    }

    /// Restores the app to a clean default: every display lit, login item
    /// removed, and the remembered layout cleared.
    func resetConfiguration() {
        guard !isShuttingDown else { return }
        evaluateWork?.cancel()

        if launchAtLogin {
            setLaunchAtLogin(false)
        }

        let outcome = service.restoreAll()
        refreshDisplays()
        settings.desiredParkedDisplayIDs = []

        if outcome.ok {
            errorMessage = nil
        } else {
            NSSound.beep()
            errorMessage = outcome.message
        }
    }

    /// Records which displays are currently switched off, so the wake rule can
    /// re-apply the same choice later.
    private func rememberDesiredLayout() {
        let parked = displays.filter { !$0.isConnected }.map { String($0.id) }.sorted()
        if settings.desiredParkedDisplayIDs != parked {
            settings.desiredParkedDisplayIDs = parked
        }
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

        refreshWork?.cancel()
        let refresh = DispatchWorkItem { [weak self] in
            self?.refreshDisplays()
        }
        refreshWork = refresh
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: refresh)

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
        wakeWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reapplyAfterWake()
        }
        wakeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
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
        evaluateWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.evaluateAutomation(blackoutAttempt: blackoutAttempt)
        }
        evaluateWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func evaluateAutomation(blackoutAttempt: Int) {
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
            NSSound.beep()
            errorMessage = "没有亮着的显示屏，且无法自动恢复：\(result.outcome.message)"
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
                if LaunchAtLogin.requiresApproval {
                    errorMessage = "请在“系统设置 → 通用 → 登录项”中允许 DisplaySteward"
                } else {
                    errorMessage = "登录项未能启用（\(LaunchAtLogin.currentDescription)）"
                }
            } else {
                errorMessage = nil
            }
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            NSSound.beep()
            errorMessage = "无法更新登录项：\(error.localizedDescription)"
        }
    }

    // MARK: - Crash watchdog

    private func startWatchdog() {
        let token = UUID().uuidString
        watchdogToken = token
        service.stateStore.mutate { $0.watchdogToken = token }

        // The same executable doubles as the watchdog: `--watchdog <token>` makes
        // it block on stdin without starting AppKit/SwiftUI. It inherits `-psn_…`
        // style arguments from LaunchServices, so the flag is looked up by name.
        guard let executable = Bundle.main.executableURL else {
            service.stateStore.mutate { state in
                if state.watchdogToken == token { state.watchdogToken = nil }
            }
            watchdogToken = nil
            return
        }

        let process = Process()
        process.executableURL = executable
        process.arguments = ["--watchdog", token]
        let pipe = Pipe()
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            watchdogProcess = process
            watchdogPipe = pipe
        } catch {
            service.stateStore.mutate { state in
                if state.watchdogToken == token { state.watchdogToken = nil }
            }
            watchdogToken = nil
        }
    }
}
