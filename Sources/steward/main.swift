import CoreGraphics
import DisplayStewardCore
import Foundation

// MARK: - Output helpers

func writeOut(_ text: String) {
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

func writeErr(_ text: String) {
    FileHandle.standardError.write(Data((text + "\n").utf8))
}

func exitWithError(_ message: String, code: Int32 = 1) -> Never {
    writeErr("错误：\(message)")
    exit(code)
}

func exitWithUsage(_ message: String) -> Never {
    writeErr("错误：\(message)\n")
    writeErr(SelfUsage.text)
    exit(2)
}

enum SelfUsage {
    static let text = """
    用法：steward <命令> [参数]

    显示管理：
      list [--json]                     列出所有已知显示屏（含已断开的）
      status                            显示连接状态、当前场景与主屏
      on <目标>                         连接显示屏（目标：builtin | external | all | main | <ID>）
      off <目标>                        断开显示屏（目标：builtin | external | main | <ID>）
      off-builtin                       断开内建显示屏（等同 off builtin）
      off-except-main                   断开除主屏外的全部显示屏
      on-all                            恢复全部已断开的显示屏
      main <目标>                       将指定显示屏设为主屏
      modes <目标> [--all]              列出可选的分辨率 / 刷新率
      mode <目标> <宽>x<高>[@刷新率] [--hidpi|--native]
                                        切换分辨率与刷新率，例如 1920x1080@60

    场景预设：
      preset [list]                     列出场景预设
      preset <名称>                     应用场景：only-external | extend | restore

    其他：
      watchdog --token <令牌>           内部使用：应用崩溃后恢复显示屏
      help                              显示本帮助
      version                           显示版本

    目标写法：
      builtin（内建）、external（外接，仅当只有一块外接屏时可用于单屏命令）、
      main（当前主屏）、all（全部，仅用于 on）、或数字形式的显示屏 ID。
    """
}

let version = "DisplaySteward 1.0.0"

// MARK: - Argument parsing

var arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    writeOut(SelfUsage.text)
    exit(0)
}
arguments.removeFirst()

let store = StateStore()
let service = DisplayService(stateStore: store)

// MARK: - Target resolution

enum TargetKind {
    case builtin
    case external
    case main
    case all
    case id(CGDirectDisplayID)
}

struct CLIError: Error {
    let message: String
    init(_ message: String) { self.message = message }
}

func parseTarget(_ text: String) -> TargetKind? {
    let lowered = text.lowercased()
    switch lowered {
    case "builtin", "built-in", "internal", "内建":
        return .builtin
    case "external", "外接":
        return .external
    case "main", "primary", "主屏":
        return .main
    case "all", "全部":
        return .all
    default:
        if let value = UInt32(text), value != 0 {
            return .id(value)
        }
        return nil
    }
}

func singleDisplay(for target: TargetKind, in snap: DisplaySnapshot, actionName: String) -> Result<DisplayInfo, CLIError> {
    switch target {
    case .builtin:
        guard let builtin = snap.builtin else {
            return .failure(CLIError("未检测到内建显示屏"))
        }
        return .success(builtin)
    case .external:
        let externals = snap.externals
        if externals.isEmpty { return .failure(CLIError("未检测到外接显示器")) }
        if externals.count > 1 {
            let list = externals.map { "\($0.id)（\($0.name)）" }.joined(separator: "、")
            return .failure(CLIError("检测到多块外接显示器，请使用 ID 指定：\(list)"))
        }
        return .success(externals[0])
    case .main:
        guard let main = snap.mainDisplay else {
            return .failure(CLIError("未找到主显示屏"))
        }
        return .success(main)
    case .id(let id):
        guard let display = snap.display(id) else {
            return .failure(CLIError("未找到 ID 为 \(id) 的显示屏"))
        }
        return .success(display)
    case .all:
        return .failure(CLIError("\(actionName) 命令不支持目标 all"))
    }
}

func finish(_ outcome: OperationOutcome) -> Never {
    if outcome.ok {
        writeOut(outcome.message)
        exit(0)
    } else {
        exitWithError(outcome.message)
    }
}

// MARK: - Formatting

func formatListEntry(_ display: DisplayInfo) -> String {
    let marker = display.isConnected ? "●" : "○"
    var tags: [String] = [display.kindLabel]
    if display.isMain { tags.append("主屏") }
    if display.isMirrored { tags.append("镜像") }
    if !display.isConnected { tags.append("已断开") }
    var text = "\(marker) [\(display.id)] \(display.name)（\(tags.joined(separator: "，"))）"
    if let mode = display.currentMode {
        text += "\n      \(mode.fullLabel)"
    } else if display.isConnected {
        text += "\n      分辨率未知"
    }
    return text
}

struct JSONListEntry: Encodable {
    let id: UInt32
    let name: String
    let builtin: Bool
    let connected: Bool
    let active: Bool
    let main: Bool
    let mirrored: Bool
    let resolution: String?
    let refreshRate: Double?
    let hidpi: Bool?
    let modeID: Int32?
    let scene: String?
}

// MARK: - Commands

func runList(json: Bool) -> Never {
    let snap = service.snapshot()
    if json {
        let entries = snap.displays.map { d in
            JSONListEntry(
                id: d.id,
                name: d.name,
                builtin: d.isBuiltin,
                connected: d.isConnected,
                active: d.isActive,
                main: d.isMain,
                mirrored: d.isMirrored,
                resolution: d.currentMode.map { "\($0.width)x\($0.height)" },
                refreshRate: d.currentMode?.refreshRate,
                hidpi: d.currentMode?.isHiDPI,
                modeID: d.currentMode?.id,
                scene: snap.activeSceneID
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(entries), let text = String(data: data, encoding: .utf8) {
            writeOut(text)
        }
        exit(0)
    }
    if snap.displays.isEmpty {
        writeOut("未发现任何显示屏")
        exit(0)
    }
    for display in snap.displays {
        writeOut(formatListEntry(display))
    }
    exit(0)
}

func runStatus() -> Never {
    let snap = service.snapshot()
    let total = snap.displays.count
    let connected = snap.connectedDisplays.count
    writeOut("显示屏：\(connected) / \(total) 已连接")
    if let sceneID = snap.activeSceneID, let scene = BuiltinScene(rawValue: sceneID) {
        writeOut("当前场景：\(scene.title)（\(sceneID)）")
    } else {
        writeOut("当前场景：未设置")
    }
    if let main = snap.mainDisplay {
        writeOut("主屏：[\(main.id)] \(main.name)")
    } else {
        writeOut("主屏：无")
    }
    for display in snap.displays {
        let state = display.isConnected ? "已连接" : "已断开"
        writeOut("  [\(display.id)] \(display.name) · \(display.kindLabel) · \(state)")
    }
    let parked = store.load().parkedDisplays
    if !parked.isEmpty {
        writeOut("由本应用断开：\(parked.keys.sorted().joined(separator: "、"))")
    }
    if !service.canSoftDisconnect {
        writeOut("提示：当前系统未提供 CGSConfigureDisplayEnabled，无法断开或重连显示屏")
    }
    exit(0)
}

func runOn(_ targetText: String) -> Never {
    guard let target = parseTarget(targetText) else {
        exitWithUsage("无法识别的目标：\(targetText)")
    }
    switch target {
    case .all:
        finish(service.restoreAll())
    case .builtin, .external, .main, .id:
        let snap = service.snapshot()
        switch singleDisplay(for: target, in: snap, actionName: "on") {
        case .failure(let error):
            exitWithError(error.message)
        case .success(let display):
            finish(service.setEnabled(display.id, true))
        }
    }
}

func runOff(_ targetText: String) -> Never {
    guard let target = parseTarget(targetText) else {
        exitWithUsage("无法识别的目标：\(targetText)")
    }
    let snap = service.snapshot()
    switch target {
    case .all:
        exitWithError("不能一次断开全部显示屏；如需仅保留主屏，请使用 off-except-main")
    case .builtin:
        guard let builtin = snap.builtin else { exitWithError("未检测到内建显示屏") }
        if !builtin.isConnected {
            writeOut("「\(builtin.name)」已处于断开状态")
            exit(0)
        }
        finish(service.setEnabled(builtin.id, false))
    case .external:
        let externals = snap.externals
        if externals.isEmpty { exitWithError("未检测到外接显示器") }
        let targets = externals.filter(\.isConnected)
        if targets.isEmpty {
            writeOut("所有外接显示器均处于断开状态")
            exit(0)
        }
        let remaining = snap.connectedDisplays.count - targets.count
        if remaining <= 0 {
            exitWithError("最后一块亮着的屏幕不可断开")
        }
        var messages: [String] = []
        var failed: String?
        for display in targets {
            let outcome = service.setEnabled(display.id, false)
            if outcome.ok {
                messages.append(outcome.message)
            } else {
                failed = outcome.message
                break
            }
        }
        if let failed {
            for message in messages { writeOut(message) }
            exitWithError(failed)
        }
        writeOut(messages.joined(separator: "\n"))
        exit(0)
    case .main, .id:
        switch singleDisplay(for: target, in: snap, actionName: "off") {
        case .failure(let error):
            exitWithError(error.message)
        case .success(let display):
            finish(service.setEnabled(display.id, false))
        }
    }
}

func runMain(_ targetText: String) -> Never {
    guard let target = parseTarget(targetText) else {
        exitWithUsage("无法识别的目标：\(targetText)")
    }
    let snap = service.snapshot()
    switch singleDisplay(for: target, in: snap, actionName: "main") {
    case .failure(let error):
        exitWithError(error.message)
    case .success(let display):
        finish(service.setMain(display.id))
    }
}

func runModes(_ args: [String]) -> Never {
    let showAll = args.contains("--all")
    let positional = args.filter { !$0.hasPrefix("--") }
    guard let targetText = positional.first else {
        exitWithUsage("modes 需要指定目标")
    }
    guard let target = parseTarget(targetText) else {
        exitWithUsage("无法识别的目标：\(targetText)")
    }
    let snap = service.snapshot()
    let display: DisplayInfo
    switch singleDisplay(for: target, in: snap, actionName: "modes") {
    case .failure(let error):
        exitWithError(error.message)
    case .success(let value):
        display = value
    }
    guard display.isConnected else {
        exitWithError("「\(display.name)」当前处于断开状态，无法读取可用模式")
    }
    let currentID = display.currentMode?.id
    writeOut("「\(display.name)」可用模式：")
    if showAll {
        for mode in service.modes(for: display.id) {
            let mark = mode.id == currentID ? "  ← 当前" : ""
            writeOut("  \(mode.fullLabel)  [ID \(mode.id)]\(mark)")
        }
    } else {
        let groups = service.curatedModeGroups(for: display.id)
        for group in groups {
            let groupIsCurrent = group.modes.contains { $0.id == currentID }
            writeOut("  \(group.title)\(groupIsCurrent ? "  ← 当前" : "")")
            for mode in group.modes {
                let mark = mode.id == currentID ? "  ← 当前" : ""
                writeOut("    \(mode.refreshLabel)  [ID \(mode.id)]\(mark)")
            }
        }
    }
    exit(0)
}

func runMode(_ args: [String]) -> Never {
    var preferHiDPI: Bool?
    var positional: [String] = []
    for arg in args {
        switch arg {
        case "--hidpi": preferHiDPI = true
        case "--native": preferHiDPI = false
        default:
            if arg.hasPrefix("--") { exitWithUsage("未知选项：\(arg)") }
            positional.append(arg)
        }
    }
    guard positional.count == 2 else {
        exitWithUsage("用法：steward mode <目标> <宽>x<高>[@刷新率] [--hidpi|--native]")
    }
    guard let target = parseTarget(positional[0]) else {
        exitWithUsage("无法识别的目标：\(positional[0])")
    }
    guard let request = ModeCatalog.parseResolution(positional[1]) else {
        exitWithUsage("无法解析分辨率：\(positional[1])（示例：1920x1080@60）")
    }
    let snap = service.snapshot()
    let display: DisplayInfo
    switch singleDisplay(for: target, in: snap, actionName: "mode") {
    case .failure(let error):
        exitWithError(error.message)
    case .success(let value):
        display = value
    }
    finish(service.setMode(
        display.id,
        width: request.width,
        height: request.height,
        refreshRate: request.refreshRate,
        preferHiDPI: preferHiDPI
    ))
}

func runPreset(_ args: [String]) -> Never {
    let snap = service.snapshot()
    guard let name = args.first, name != "list" else {
        writeOut("场景预设：")
        for scene in BuiltinScene.allCases {
            let padded = scene.rawValue.padding(toLength: 14, withPad: " ", startingAt: 0)
            let mark = snap.activeSceneID == scene.rawValue ? "  ← 当前" : ""
            writeOut("  \(padded)\(scene.title)  \(scene.detail)\(mark)")
        }
        exit(0)
    }
    let scene: BuiltinScene
    switch name.lowercased() {
    case "only-external", "onlyexternal", "only", "仅外接屏":
        scene = .onlyExternal
    case "extend", "dual", "双屏扩展":
        scene = .extend
    case "restore", "restore-all", "all", "全部恢复":
        scene = .restore
    default:
        exitWithUsage("未知场景：\(name)（可用：only-external | extend | restore）")
    }
    finish(service.applyScene(scene))
}

func runWatchdog(_ args: [String]) -> Never {
    var token: String?
    var index = 0
    while index < args.count {
        if args[index] == "--token", index + 1 < args.count {
            token = args[index + 1]
            index += 2
        } else {
            index += 1
        }
    }
    guard let token else {
        exitWithUsage("watchdog 需要 --token 参数")
    }
    // The app holds the write end of our stdin pipe. EOF means the app exited or crashed.
    _ = FileHandle.standardInput.readDataToEndOfFile()
    let state = store.load()
    if state.watchdogToken == token {
        let watchdogService = DisplayService(stateStore: store)
        _ = watchdogService.restoreParked()
        store.mutate { state in
            if state.watchdogToken == token { state.watchdogToken = nil }
            state.activeSceneID = nil
        }
    }
    exit(0)
}

// MARK: - Dispatch

switch command {
case "help", "--help", "-h":
    writeOut(SelfUsage.text)
    exit(0)
case "version", "--version", "-v":
    writeOut(version)
    exit(0)
case "list", "ls":
    runList(json: arguments.contains("--json"))
case "status":
    runStatus()
case "on":
    guard let target = arguments.first else { exitWithUsage("on 需要指定目标") }
    runOn(target)
case "off":
    guard let target = arguments.first else { exitWithUsage("off 需要指定目标") }
    runOff(target)
case "off-builtin":
    runOff("builtin")
case "on-builtin":
    runOn("builtin")
case "on-all", "restore-all":
    finish(service.restoreAll())
case "off-except-main":
    finish(service.disconnectAllExceptMain())
case "main":
    guard let target = arguments.first else { exitWithUsage("main 需要指定目标") }
    runMain(target)
case "modes":
    runModes(arguments)
case "mode":
    runMode(arguments)
case "preset", "presets", "scene":
    runPreset(arguments)
case "watchdog":
    runWatchdog(arguments)
default:
    exitWithUsage("未知命令：\(command)")
}
