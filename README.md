<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward 图标">
  <h1>DisplaySteward</h1>
  <p><b>把不用的屏幕收起来，只留下正在用的那一块。</b></p>
  <p>
    <b>简体中文</b> ｜ <a href="README.en.md">English</a>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v2.3.0</a>
  </p>
</div>

## 简介

macOS 没有彻底关闭某块屏幕的开关。DisplaySteward 用 CoreGraphics 会话级配置做「软断开」：屏幕熄灭、窗口不再落到上面，随时可以接回来，无需重启或修改系统设置。

## 特性

- **单窗口应用**：打开即是设置，内建屏与外接屏一视同仁，开关即断开/重连，非主屏可一键设为主屏。
- **分辨率、刷新率分开选**：两个一级下拉菜单，无二级菜单。
- **内置守护，无需配置**：外接屏全部拔掉时自动恢复内建屏；睡眠唤醒后恢复之前关闭的屏幕；不会自动断开内建屏。
- **不会黑屏**：最后一块亮屏不可断开；没有任何亮屏时自动点亮；崩溃或强退时看门狗恢复屏幕。
- **轻量**：关闭窗口后退到后台并隐去程序坞与菜单栏；页脚可检查 GitHub 最新版本。

## 预览

<p align="center">
  <img src="docs/screenshot-main-light.png" width="300" alt="主窗口 · 浅色">
  &nbsp;&nbsp;
  <img src="docs/screenshot-main-dark.png" width="300" alt="主窗口 · 深色">
</p>

## 安装

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/29dev-code/DisplaySteward@main/scripts/install.sh | bash
```

从源码构建（需要完整 Xcode）：

```bash
./build.sh
open ~/Library/Caches/DisplaySteward/DisplaySteward.app
```

测试：`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --disable-sandbox`

## 使用

- **显示器**：卡片右侧开关即断开/重连；已连接时可选分辨率与刷新率，非主屏可「设为主屏」；已断开的屏幕灰显保留在列表中。
- **重新扫描**：重读显示屏与分辨率并立即重查屏幕状态，按钮短暂显示「✓ 已刷新」。
- **登录时自动启动**：以系统登录项随登录启动（应用需位于「应用程序」）。
- 出错时以系统弹窗提示；<kbd>⌘</kbd><kbd>W</kbd> 或关闭按钮收起窗口（进程转入后台静默守护，不再占用程序坞与菜单栏），再次打开应用回到窗口；要退出请在窗口打开时按 <kbd>⌘</kbd><kbd>Q</kbd>。

## 注意

- 软断开只在当前登录会话有效，注销或重启后屏幕都会恢复；关闭窗口或退出应用不会改变已断开的屏幕，要恢复请拨回卡片开关。
- 依赖私有接口 `CGSConfigureDisplayEnabled`（运行时解析），不适合 Mac App Store；请勿与 BetterDisplay 等自动断开工具同时使用。
- 仅在 Apple Silicon（macOS 13+）上构建与测试，分辨率与 HiDPI 档位取决于显示器本身。

## 开发

- `Sources/DisplayStewardCore`：显示查询、开关/恢复、主屏/模式/布局、状态存储、看门狗、版本比较。
- `Sources/DisplaySteward`：单窗口界面、窗口/菜单/预览控制、登录项、检查更新、后台守护。
- `Tools/make_icon.swift` 生成图标；`Tests/DisplayStewardCoreTests` 为单元测试。

## 许可

[MIT](LICENSE)。

> 本项目的代码由 AI 编码助手（WorkBuddy）生成。
