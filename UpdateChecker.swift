import Foundation

struct UpdateInfo {
    let version: String       // 去掉 v 前缀，如 "1.2.4"
    let tag: String           // 原始 tag，如 "v1.2.4"
    let releaseURL: URL       // Release 页面
    let downloadURL: URL?     // .dmg 资产地址
    let notes: String         // Release 更新说明（已转纯文本）
}

/// 轻量更新检查：请求 GitHub Releases 最新正式版，与当前 Bundle 版本比较。
/// 不引入 Sparkle 等第三方依赖，仅做「弹窗/横幅提醒 + 打开下载」，安装仍走 DMG 拖拽覆盖。
enum UpdateChecker {
    static let repo = "WuEcho/ScreenRec"
    private static let lastCheckKey = "lastUpdateCheckAt"
    private static let notifiedVersionKey = "notifiedUpdateVersion"
    private static let checkInterval: TimeInterval = 24 * 3600

    static var currentVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "0.0.0"
    }

    /// 该版本是否已主动弹窗提醒过（同一版本只打扰一次）
    static func hasNotified(_ version: String) -> Bool {
        UserDefaults.standard.string(forKey: notifiedVersionKey) == stripV(version)
    }

    static func markNotified(_ version: String) {
        UserDefaults.standard.set(stripV(version), forKey: notifiedVersionKey)
    }

    /// 把 Release 的 Markdown 粗略转为纯文本，适配弹窗展示
    static func plainText(_ md: String) -> String {
        var s = md.replacingOccurrences(of: "\r\n", with: "\n")
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "__", with: "")
        s = s.replacingOccurrences(of: "`", with: "")
        let cleaned = s.components(separatedBy: "\n").map { raw -> String in
            var l = raw
            while l.hasPrefix("#") { l.removeFirst() }
            if l.hasPrefix(" ") { l.removeFirst() }
            return l
        }.joined(separator: "\n")
        var collapsed = cleaned
        while collapsed.contains("\n\n\n") {
            collapsed = collapsed.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        return collapsed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func stripV(_ s: String) -> String {
        var v = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if v.hasPrefix("v") || v.hasPrefix("V") { v.removeFirst() }
        return v
    }

    /// a 是否比 b 新（按数字段比较，如 1.2.10 > 1.2.9）
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = stripV(a).split(separator: ".").map { Int($0) ?? 0 }
        let y = stripV(b).split(separator: ".").map { Int($0) ?? 0 }
        let n = max(x.count, y.count)
        for i in 0..<n {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    static func shouldCheckOnLaunch() -> Bool {
        let last = UserDefaults.standard.double(forKey: lastCheckKey)
        return Date().timeIntervalSince1970 - last > checkInterval
    }

    static func markChecked() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastCheckKey)
    }

    /// 请求最新 Release；completion 在主线程回调，失败（断网/限流/无 Release）回调 nil。
    static func check(completion: @escaping (UpdateInfo?) -> Void) {
        guard let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("ScreenRec/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 8
        req.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: req) { data, response, error in
            guard error == nil,
                  let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let data = data,
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tag = obj["tag_name"] as? String else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let html = (obj["html_url"] as? String).flatMap(URL.init(string:))
            var dmg: URL?
            if let assets = obj["assets"] as? [[String: Any]] {
                for a in assets {
                    if let name = a["name"] as? String, name.lowercased().hasSuffix(".dmg"),
                       let u = (a["browser_download_url"] as? String).flatMap(URL.init(string:)) {
                        dmg = u
                        break
                    }
                }
            }
            let info = UpdateInfo(
                version: stripV(tag),
                tag: tag,
                releaseURL: html ?? URL(string: "https://github.com/\(repo)/releases")!,
                downloadURL: dmg,
                notes: plainText((obj["body"] as? String) ?? "")
            )
            DispatchQueue.main.async { completion(info) }
        }.resume()
    }
}
