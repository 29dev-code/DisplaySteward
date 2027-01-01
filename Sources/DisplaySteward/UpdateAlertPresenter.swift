import AppKit

/// Presents the outcome of a manual update check in a modal alert.
enum UpdateAlertPresenter {
    static func present(_ result: UpdateCheckResult) {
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
}
