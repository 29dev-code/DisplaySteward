import AppKit
import Combine
import CoreGraphics
import DisplayStewardCore
import Foundation

/// Application state and orchestration: display refresh, user actions,
/// optional background automation rules, launch-at-login and the crash watchdog.
/// All members are used from the main thread.
final class AppModel: ObservableObject {
    static let shared = AppModel()

    struct StatusMessage: Equatable {
        let text: String
        let isError: Bool
    }

    // MARK: - Published UI state

    @Published private(set) var displays: [DisplayInfo] = []
    @Published private(set) var activeSceneID: String?
    @Published private(set) var message: StatusMessage?
    @Published private(set) var modeGroupsByDisplay: [CGDirectDisplayID: [DisplayModeGroup]] = [:]
    @Published private(set) var launchAtLogin = false
    @Published private(set) var loginItemMessage: String?

    /// Automation is opt-in. Each rule only runs while the app is alive, so
    /// turning any of them on is what keeps the app resident after its window
    /// is closed.
    @Published var autoDisconnectBuiltinOnExternal: Bool {
        didSet {
            guard oldValue != autoDisconnectBuiltinOnExternal else { return }
            settings.autoDisconnectBuiltinOnExternal = autoDisconnectBuiltinOnExternal
            guard !isShuttingDown else { return }
            if autoDisconnectBuiltinOnExternal {
                forceAutoDisconnectCheck = true
                scheduleEvaluation(after: 0.25)
            } else {
                forceAutoDisconnectCheck = false
            }
        }
    }

    @Published var autoRestoreBuiltinOnUnplug: Bool {
        didSet {
            guard oldValue != autoRestoreBuiltinOnUnplug else { return }
            settings.autoRestoreBuiltinOnUnplug = autoRestoreBuiltinOnUnplug
            guard !isShuttingDown else { return }
            if autoRestoreBuiltinOnUnplug {
                scheduleEvaluation(after: 0.25)
            }
        }
    }

    @Published var reapplySceneAfterWake: Bool {
        didSet {
            guard oldValue != reapplySceneAfterWake else { return }
            settings.reapplySceneAfterWake = reapplySceneAfterWake
        }
    }

    /// True when at least one automation rule is enabled. The app only stays
    /// alive after its window closes in that case; otherwise closing the window
    /// quits it and the display configuration simply persists.
    var requiresBackgroundResident: Bool {
        autoDisconnectBuiltinOnExternal || autoRestoreBuiltinOnUnplug || reapplySceneAfterWake
    }

    // MARK: - Private state

    private let settings = AppSettings.shared
    private let service = DisplayService()
    private var started = false
    private var previewOnly = false
    private var isShuttingDown = false

    private var lastExternalIDs: Set<CGDirectDisplayID>?
    private var forceAutoDisconnectCheck = false

    private var refreshWork: DispatchWorkItem?
    private var evaluateWork: DispatchWorkItem?
    private var wakeWork: DispatchWorkItem?
    private var messageWork: DispatchWorkItem?

    private var workspaceObservers: [NSObjectProtocol] = []

    private var watchdogProcess: Process?
    private var watchdogPipe: Pipe?
    private var watchdogToken: String?

    private init() {
        autoDisconnectBuiltinOnExternal = settings.autoDisconnectBuiltinOnExternal
        autoRestoreBuiltinOnUnplug = settings.autoRestoreBuiltinOnUnplug
        reapplySceneAfterWake = settings.reapplySceneAfterWake
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        refreshDisplays()
        lastExternalIDs = currentExternalIDs()
        forceAutoDisconnectCheck = autoDisconnectBuiltinOnExternal && !currentExternalIDs().isEmpty

        registerReconfigurationCallback()
        installWorkspaceObservers()
        refreshLaunchAtLoginState()
        startWatchdog()

        // Apply launch-time rules once things have settled.
        scheduleEvaluation(after: 1.0)
    }

    /// Visual preview mode used during development (`DISPLAYSTEWARD_PREVIEW`):
    /// loads display state without starting automation or the watchdog.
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
        messageWork?.cancel()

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
        let snap = validatedScene(service.snapshot())

        if displays != snap.displays {
            displays = snap.displays
        }
        if activeSceneID != snap.activeSceneID {
            activeSceneID = snap.activeSceneID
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

    /// Drops a remembered scene once the actual display layout no longer
    /// matches it (for example after a reboot restored every display).
    private func validatedScene(_ snap: DisplaySnapshot) -> DisplaySnapshot {
        guard let sceneID = snap.activeSceneID, let scene = BuiltinScene(rawValue: sceneID) else {
            return snap
        }
        if Self.scene(scene, matches: snap.displays) {
            return snap
        }
        service.stateStore.mutate { state in
            if state.activeSceneID == sceneID {
                state.activeSceneID = nil
            }
        }
        return DisplaySnapshot(displays: snap.displays, activeSceneID: nil)
    }

    private static func scene(_ scene: BuiltinScene, matches displays: [DisplayInfo]) -> Bool {
        let builtin = displays.first(where: \.isBuiltin)
        let hasExternal = displays.contains { !$0.isBuiltin && $0.isConnected }
        switch scene {
        case .onlyExternal:
            return builtin.map { !$0.isConnected } == true && hasExternal
        case .extend:
            return builtin?.isConnected == true && hasExternal
        case .restore:
            return !displays.isEmpty && displays.allSatisfy(\.isConnected)
        }
    }

    func rescan() {
        refreshDisplays()
        showMessage("已重新扫描显示屏", isError: false)
    }

    // MARK: - User actions

    func toggleDisplay(_ display: DisplayInfo) {
        performUserAction {
            service.setEnabled(display.id, !display.isConnected)
        }
    }

    func applyScene(_ scene: BuiltinScene) {
        performUserAction {
            service.applyScene(scene)
        }
    }

    func setMain(_ display: DisplayInfo) {
        performUserAction {
            service.setMain(display.id)
        }
    }

    func setMode(_ display: DisplayInfo, modeID: Int32) {
        performUserAction {
            service.setMode(display.id, modeID: modeID)
        }
    }

    func disconnectOthers() {
        performUserAction {
            service.disconnectAllExceptMain()
        }
    }

    private func performUserAction(_ action: () -> OperationOutcome) {
        guard !isShuttingDown else { return }

        // A deliberate user action overrides any pending automatic evaluation.
        evaluateWork?.cancel()
        forceAutoDisconnectCheck = false

        let outcome = action()
        if !outcome.ok {
            NSSound.beep()
        }
        showMessage(outcome.message, isError: !outcome.ok)
        refreshDisplays()
        lastExternalIDs = currentExternalIDs()
    }

    private func showMessage(_ text: String, isError: Bool) {
        let newMessage = StatusMessage(text: text, isError: isError)
        message = newMessage
        messageWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.message == newMessage else { return }
            self.message = nil
        }
        messageWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 5.5 : 3.5), execute: work)
    }

    private func currentExternalIDs() -> Set<CGDirectDisplayID> {
        Set(displays.filter { !$0.isBuiltin && $0.isConnected }.map(\.id))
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
            self?.reapplyAfterWake(attempt: 0)
        }
        wakeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    private func reapplyAfterWake(attempt: Int) {
        guard !isShuttingDown else { return }
        let snap = refreshDisplays()

        if reapplySceneAfterWake,
           let sceneID = snap.activeSceneID,
           let scene = BuiltinScene(rawValue: sceneID) {
            let outcome = service.applyScene(scene)
            if outcome.ok {
                refreshDisplays()
                lastExternalIDs = currentExternalIDs()
                forceAutoDisconnectCheck = false
                showMessage("唤醒后已重新应用「\(scene.title)」", isError: false)
                return
            }
            // Displays often take a moment to come back after wake; retry .onlyExternal.
            if scene == .onlyExternal && attempt < 2 {
                wakeWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    self?.reapplyAfterWake(attempt: attempt + 1)
                }
                wakeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
                return
            }
        }

        if autoDisconnectBuiltinOnExternal {
            forceAutoDisconnectCheck = true
        }
        scheduleEvaluation(after: 0.4)
    }

    // MARK: - Automation rules & blackout guard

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
            if let restored = result.display {
                forceAutoDisconnectCheck = false
                refreshDisplays()
                lastExternalIDs = currentExternalIDs()
                showMessage("没有亮着的显示屏，已自动点亮「\(restored.name)」", isError: false)
                return
            }
            if blackoutAttempt < 5 {
                scheduleEvaluation(after: 0.8, blackoutAttempt: blackoutAttempt + 1)
                return
            }
            forceAutoDisconnectCheck = false
            showMessage("没有亮着的显示屏，且无法自动恢复：\(result.outcome.message)", isError: true)
            return
        }

        let externalIDs = Set(snap.externals.filter(\.isConnected).map(\.id))

        // 2. When every external display is gone, bring the built-in display back.
        if let builtin = snap.builtin, !builtin.isConnected, externalIDs.isEmpty, autoRestoreBuiltinOnUnplug {
            let outcome = service.setEnabled(builtin.id, true)
            if outcome.ok {
                forceAutoDisconnectCheck = false
                refreshDisplays()
                lastExternalIDs = currentExternalIDs()
                showMessage("外接屏已全部断开，已自动恢复内建屏", isError: false)
                return
            }
        }

        guard let builtin = snap.builtin else {
            lastExternalIDs = externalIDs
            forceAutoDisconnectCheck = false
            return
        }

        let previous = lastExternalIDs
        let newlyConnectedExternals = previous.map { externalIDs.subtracting($0) } ?? externalIDs
        let shouldAutoDisconnect = autoDisconnectBuiltinOnExternal
            && builtin.isConnected
            && !externalIDs.isEmpty
            && (forceAutoDisconnectCheck || !newlyConnectedExternals.isEmpty)

        forceAutoDisconnectCheck = false
        lastExternalIDs = externalIDs

        // 3. A new external display arrived: disconnect the built-in display.
        if shouldAutoDisconnect {
            let outcome = service.setEnabled(builtin.id, false)
            if outcome.ok {
                refreshDisplays()
                lastExternalIDs = currentExternalIDs()
                showMessage("检测到外接显示器，已按自动规则断开内建屏", isError: false)
            } else {
                showMessage(outcome.message, isError: true)
            }
        }
    }

    // MARK: - Launch at login

    func refreshLaunchAtLoginState() {
        let enabled = LaunchAtLogin.isEnabled
        if launchAtLogin != enabled {
            launchAtLogin = enabled
        }
        if LaunchAtLogin.requiresApproval {
            loginItemMessage = "请在“系统设置 → 通用 → 登录项”中允许 DisplaySteward"
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LaunchAtLogin.setEnabled(enabled)
            let actual = LaunchAtLogin.isEnabled
            launchAtLogin = actual
            if enabled && !actual {
                if LaunchAtLogin.requiresApproval {
                    loginItemMessage = "请在“系统设置 → 通用 → 登录项”中允许 DisplaySteward"
                } else {
                    loginItemMessage = "登录项未能启用（\(LaunchAtLogin.currentDescription)）"
                }
            } else {
                loginItemMessage = nil
            }
        } catch {
            launchAtLogin = LaunchAtLogin.isEnabled
            loginItemMessage = "无法更新登录项：\(error.localizedDescription)"
            NSSound.beep()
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
