import Foundation

/// 对应 Android 版的 assets/config.json（appName / startUrl / initData / botUser / onHomeScreen）。
struct AppConfig {
    var appName = "ExViewer"
    var startURL = ""
    var initData = ""
    var botUser = ""
    var onHomeScreen = false

    /// 打包进 Bundle 的原始 JSON，注入给 twa.js 当 window.__EXV_CONFIG__。
    static var rawJSON = "{}"

    static func load(bundle: Bundle = .main) -> AppConfig {
        guard let url = bundle.url(forResource: "config", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return AppConfig()
        }
        return parse(data)
    }

    /// 解析配置。抽出来是为了能在 Linux 上用 `swiftc` 直接跑单元测试（见 tests/config_test.swift）。
    @discardableResult
    static func parse(_ data: Data) -> AppConfig {
        var cfg = AppConfig()
        rawJSON = String(data: data, encoding: .utf8) ?? "{}"
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return cfg
        }
        if let v = obj["appName"] as? String, !v.isEmpty { cfg.appName = v }
        if let v = obj["startUrl"] as? String { cfg.startURL = v }
        if let v = obj["initData"] as? String { cfg.initData = v }
        if let v = obj["botUser"] as? String { cfg.botUser = v }
        if let v = obj["onHomeScreen"] as? Bool { cfg.onHomeScreen = v }
        return cfg
    }

    /// 把字符串编码成可以安全嵌进 JS 的字面量（含引号）。
    static func jsLiteral(_ s: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed]),
           let out = String(data: data, encoding: .utf8) {
            return out.replacingOccurrences(of: "</", with: "<\\/")
        }
        return "\"\""
    }

    static func readBundleText(_ name: String, bundle: Bundle = .main) -> String {
        guard let url = bundle.url(forResource: name, withExtension: "js"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text
    }

    /// 对应 Android 的 normalize()：没有 scheme 就补 https，空串返回 nil。
    static func normalized(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        return URL(string: "https://" + trimmed)
    }
}
