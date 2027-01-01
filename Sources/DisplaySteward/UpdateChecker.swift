import DisplayStewardCore
import Foundation

struct UpdateInfo {
    let version: String
    let releaseURL: URL
}

enum UpdateCheckResult {
    case upToDate(current: String)
    case updateAvailable(UpdateInfo)
    case failure(String)
}

/// Checks the project's GitHub Releases for a version newer than this build.
enum UpdateChecker {
    static let repository = "29dev-code/DisplaySteward"

    static func check(
        currentVersion: String = AppInfo.version,
        completion: @escaping (UpdateCheckResult) -> Void
    ) {
        guard let url = URL(string: "https://api.github.com/repos/\(repository)/releases/latest") else {
            completion(.failure("无效的更新地址"))
            return
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("DisplaySteward/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let result = parse(data: data, response: response, error: error, currentVersion: currentVersion)
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func parse(
        data: Data?,
        response: URLResponse?,
        error: Error?,
        currentVersion: String
    ) -> UpdateCheckResult {
        if let error {
            return .failure(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 404 {
                return .failure("还没有已发布的版本")
            }
            if http.statusCode == 403 {
                return .failure("请求过于频繁，请稍后再试")
            }
            return .failure("服务器返回错误 \(http.statusCode)")
        }
        guard let data,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = object["tag_name"] as? String,
              let htmlURL = object["html_url"] as? String,
              let releaseURL = URL(string: htmlURL) else {
            return .failure("无法解析更新信息")
        }
        let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        if SemanticVersion.isNewer(latest, than: currentVersion) {
            return .updateAvailable(UpdateInfo(version: latest, releaseURL: releaseURL))
        }
        return .upToDate(current: currentVersion)
    }
}
