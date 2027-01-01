<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward 图标">
  <h1>DisplaySteward</h1>
  <p><b>把不用的屏幕收起来，只留下正在用的那一块。</b></p>
  <p>
    <b>简体中文</b> ｜ <a href="README.en.md">English</a>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v1.0.1</a>
  </p>
</div>

## 为什么用它

想只留外接屏、让内建屏彻底不亮 —— macOS 并没有这个开关。能做的只有调低亮度、镜像，或者去改私有配置。

DisplaySteward 做的是「软断开」：用 CoreGraphics 的会话级显示配置让系统认为某块屏暂时不在了 —— 窗口不再落到上面，背光熄灭，鼠标也不会跑过去。想用的时候随手接回来，不重启、不改系统设置。

## 它好在哪

- **任意屏幕，随手开关** —— 内建屏、外接屏一视同仁，菜单栏点一下就断开或重连。
- **场景预设** —— 「仅外接屏」「双屏扩展」「全部恢复」三张卡片，一键切换。
- **自动规则** —— 接入外接屏时自动断开内建屏；外接屏全拔掉时自动恢复内建屏；睡眠唤醒后重新应用当前场景。
- **全局快捷键** —— 默认 <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>B</kbd> / <kbd>E</kbd> / <kbd>R</kbd>，可在设置里重录，无需辅助功能权限。
- **不会黑屏** —— 最后一块亮着的屏幕不可断开；退出、强退、崩溃都会自动恢复。
- **纯界面操作** —— 图标常驻菜单栏，同时出现在程序坞；所有功能都在面板和设置窗口里点选完成，不需要打开终端。

## 预览

| 菜单栏面板（深色） | 设置（浅色） |
|---|---|
| <img src="docs/screenshot-menu.png" width="330" alt="菜单栏面板"> | <img src="docs/screenshot-settings.png" width="330" alt="设置窗口"> |

## 安装

一行安装（发布版，自动装到「应用程序」）：

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/29dev-code/DisplaySteward@main/scripts/install.sh | bash
```

或者自己从源码构建（需要完整 Xcode，`build.sh` 会自动指向 `/Applications/Xcode.app`）：

```bash
./build.sh
open ~/Library/Caches/DisplaySteward/DisplaySteward.app
```

构建产物在 `~/Library/Caches/DisplaySteward/DisplaySteward.app`（Spotlight 不索引，避免出现两份 App），整个 App 只有一个可执行文件。

要把 App 放进 `/Applications` 才能使用「登录时启动」（需要系统登记登录项）。运行测试：

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --disable-sandbox
```

## 用起来

### 菜单栏面板

点菜单栏图标（或程序坞里的图标，或再次双击 App）弹出面板；启动时面板也会自动出现一次。

- **场景**：`仅外接屏` / `双屏扩展` / `全部恢复`。当前场景会高亮。
- **显示器卡片**：每块屏一行 —— 右上角开关即断开/重连；下方菜单可切换分辨率与刷新率；非主屏的已连接屏幕会出现「设为主屏」。
- **断开其余屏幕**：只保留主屏亮着（最后一块亮屏保护仍然生效）。
- **重新扫描**：手动刷新列表（一般不需要，热插拔会自动更新）。
- **登录时启动**：以系统登录项方式在后台运行；右上角齿轮打开设置，电源按钮退出。

已断开的屏幕仍留在列表里（灰显），随时可以把开关拨回来。

### 全局快捷键

| 动作 | 默认快捷键 | 说明 |
|---|---|---|
| 切换内建屏 | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>B</kbd> | 有外接屏时断开或重连内建显示屏 |
| 仅外接屏 | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>E</kbd> | 应用「仅外接屏」场景 |
| 全部恢复 | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd><kbd>R</kbd> | 重新连接全部已断开的显示屏 |

在 设置 → 全局快捷键 里点一下按键再按新的组合即可重录；<kbd>Delete</kbd> 清除，<kbd>Esc</kbd> 取消。若组合已被系统或其他应用占用，该行会提示注册失败。

## 自动规则

在 设置 → 自动化 中控制：

| 开关 | 默认 | 行为 |
|---|---|---|
| 连接外接屏时自动断开内建屏 | 关 | 检测到新的外接屏接入时断开内建屏；打开开关的当下若已有外接屏也会立即生效 |
| 外接屏全部断开时恢复内建屏 | 开 | 外接屏全被拔掉后，重新点亮内建屏 |
| 睡眠唤醒后重新应用场景 | 开 | 唤醒后重新应用最近一次的场景（如「仅外接屏」），必要时重试 |

在面板或快捷键里手动做的操作（比如手动把内建屏接回来）不会再次触发「自动断开」。

## 安全保护

- **最后一块亮着的屏不可断开** —— 最后一块亮着的屏幕的开关会置灰并给出提示，点不动。
- **退出即恢复** —— 正常退出（面板右上角的电源按钮）会把本 App 断开的屏幕全部接回来。
- **崩溃 / 强退看门狗** —— App 启动时会用同一个可执行文件再拉起一个带 `--watchdog` 参数的自身进程（不显示界面）并持有它的管道；App 无论怎么消失（崩溃、`kill -9`、强制退出），这个子进程读到管道关闭后立即把屏幕恢复并清理状态。
- **无亮屏自愈** —— 一旦检测到没有任何亮着的屏幕，自动点亮内建屏（不行再试被断开的屏和其他屏），并重试几次。
- **状态文件** —— 被断开的屏幕、当前场景、屏幕名称缓存都写在 `~/Library/Application Support/DisplaySteward/state.json`（可用环境变量 `DISPLAYSTEWARD_STATE_FILE` 覆盖），菜单栏应用与看门狗子进程共享。

## 已知限制

- **只对当前登录会话生效** —— 软断开不会被持久化：重启、注销后系统会重新点亮所有屏幕；登录界面与开机早期仍然会显示内建屏（本项目不做登录前驱动级关闭）。
- **依赖系统私有接口** —— 断开/重连走 `CGSConfigureDisplayEnabled`（运行时 `dlsym` 解析，接口不存在时给出明确报错而不是崩溃）。因此不适合提交 Mac App Store。
- **不要与同类工具同时开自动规则** —— 若 BetterDisplay 等工具也在自动断开内建屏，两边可能互相抢；请只保留一个。
- **仅在 Apple Silicon 上构建与测试**（macOS 13+），未提供 Intel 构建；从源码构建需要完整 Xcode（SwiftUI 宏只随 Xcode 提供）。
- 分辨率列表来自系统；能否选到带 HiDPI 的档位取决于显示器本身支持的模式。

## 开发

- `Sources/DisplayStewardCore` —— 核心：显示服务（枚举、断开/重连、主屏、模式、场景）、模式目录、状态存储、私有接口桥、看门狗逻辑；
- `Sources/DisplaySteward` —— AppKit 应用（`NSStatusItem` + `NSPopover` 承载 SwiftUI 面板、Carbon 热键、登录项）。App 包里只有一个可执行文件：正常启动是菜单栏 / 程序坞应用，带 `--watchdog <令牌>` 参数启动时充当崩溃看门狗子进程；
- `Tools/make_icon.swift` —— 生成 `icon.png` 与 `Resources/AppIcon.icns`；
- `Tests/DisplayStewardCoreTests` —— 单元测试。

界面自查：`DISPLAYSTEWARD_PREVIEW=menu|settings` 会以普通窗口打开对应界面（不启用自动化、热键与看门狗），配合 `DISPLAYSTEWARD_PREVIEW_SNAPSHOT=/tmp/x.png`、`DISPLAYSTEWARD_PREVIEW_APPEARANCE=dark|light`、`DISPLAYSTEWARD_PREVIEW_EXIT=1` 可把渲染结果存成 PNG。

## 许可

[MIT](LICENSE)。

> 本项目的代码由 AI 编码助手（WorkBuddy）生成。
