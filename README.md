<div align="center">
  <img src="icon.png" width="112" alt="DisplaySteward 图标">
  <h1>DisplaySteward</h1>
  <p><b>把不用的屏幕收起来，只留下正在用的那一块。</b></p>
  <p>单窗口应用 · 分辨率与刷新率分开选 · 内置守护 · 关窗后驻留后台</p>
  <p>
    <b>简体中文</b> ｜ <a href="README.en.md">English</a>
  </p>
  <p>
    macOS 13+ · Apple Silicon · MIT ·
    <a href="https://github.com/29dev-code/DisplaySteward/releases/latest">v2.3.0</a>
  </p>
</div>

<p align="center">
  <img src="docs/screenshot-main-light.png" width="300" alt="主窗口 · 浅色">
  &nbsp;&nbsp;
  <img src="docs/screenshot-main-dark.png" width="300" alt="主窗口 · 深色">
</p>

<p align="center"><sub>卡片开关即断开 / 重连，已断开的屏幕灰显保留；关窗后驻留后台，<kbd>⌘</kbd><kbd>Q</kbd> 退出。</sub></p>

## 安装

```bash
curl -fsSL https://cdn.jsdelivr.net/gh/29dev-code/DisplaySteward@main/scripts/install.sh | bash
```

从源码构建：`./build.sh`（需完整 Xcode）。

## 注意

- 软断开仅在当前登录会话有效，注销或重启后恢复。
- 依赖私有接口 `CGSConfigureDisplayEnabled`，请勿与 BetterDisplay 等工具同时使用。
- 仅支持 Apple Silicon。

## 许可

[MIT](LICENSE) · 代码由 AI 编码助手（WorkBuddy）生成。
