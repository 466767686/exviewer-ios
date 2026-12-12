import UIKit
import WebKit

/// 原生桥：对应 Android 的 @JavascriptInterface Bridge + 所有 web_app_* 事件。
extension RootViewController: WKScriptMessageHandler {

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "exv",
              let body = message.body as? [String: Any],
              let fn = body["fn"] as? String else { return }
        let args = body["args"] as? [Any] ?? []
        DispatchQueue.main.async { [weak self] in
            self?.dispatch(fn: fn, args: args)
        }
    }

    func dispatch(fn: String, args: [Any]) {
        func str(_ index: Int) -> String {
            guard index < args.count else { return "" }
            if let s = args[index] as? String { return s }
            if let n = args[index] as? NSNumber { return n.stringValue }
            return ""
        }

        switch fn {
        case "openLink":
            let raw = str(0)
            if let url = AppConfig.normalized(raw) { openExternal(url) }

        case "openTelegram":
            let raw = str(0)
            if let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
               scheme != "http" && scheme != "https" {
                openExternal(url)
            } else if let url = AppConfig.normalized(raw) {
                webView.load(URLRequest(url: url))
            }

        case "close":
            dismissSelf()

        case "toast":
            showToast(str(0))

        case "copy":
            UIPasteboard.general.string = str(0)

        case "vibrate":
            Haptics.fire(str(0))

        case "gotUrl":
            onLearnedURL(str(0))

        case "progress":
            updateProgress(str(0))

        case "httpError":
            // 接口 401/403：登录信息过期（Android 在 onReceivedHttpError 里做同一件事）
            if !expiredShown, str(0).contains("/api/") {
                expiredShown = true
                showExpired()
            }

        case "postEvent":
            handleWebAppEvent(type: str(0), data: str(1))

        default:
            break
        }
    }

    /// 页面通过 Telegram.WebView.postEvent 发来的事件。
    func handleWebAppEvent(type: String, data: String) {
        if type.hasPrefix("web_app_close") {
            dismissSelf()
            return
        }

        if type.hasPrefix("web_app_open_link") || type.hasPrefix("web_app_open_tg_link") {
            if let url = jsonURL(data) { openExternal(url) }
            return
        }

        if type.hasPrefix("web_app_setup_back_button") {
            let obj = jsonObject(data)
            if let flag = obj?["is_visible"] {
                if let b = flag as? Bool {
                    backButtonVisible = b
                } else if let n = flag as? NSNumber {
                    backButtonVisible = n.boolValue
                } else if let s = flag as? String {
                    backButtonVisible = (s == "true")
                }
            }
            return
        }

        if type.hasPrefix("web_app_set_header_color") ||
            type.hasPrefix("web_app_set_background_color") ||
            type.hasPrefix("web_app_set_bottom_bar_color") {
            let obj = jsonObject(data)
            var hex = (obj?["color"] as? String) ?? ""
            if hex.isEmpty, (obj?["color_key"] as? String) == "bg_color" {
                hex = "#ffffff"
            }
            if hex.hasPrefix("#") { applyBarColor(hex) }
            return
        }

        // 其余事件（expand / ready / enable_closing_confirmation …）外壳无需处理：
        // 页面本身已经拿到 result，动画和布局都在页面里完成。
    }

    // MARK: - 小工具

    func jsonObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8), !text.isEmpty else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func jsonURL(_ text: String) -> URL? {
        guard let raw = jsonObject(text)?["url"] as? String, !raw.isEmpty else { return nil }
        return URL(string: raw)
    }

    /// 对应 Android：页面要求主题色时同步状态栏 / 底巴 / WebView 背景。
    func applyBarColor(_ hex: String) {
        guard let color = UIColor(hexString: hex) else { return }
        view.backgroundColor = color
        webView.underPageBackgroundColor = color
        webView.scrollView.backgroundColor = color
        setNeedsStatusBarAppearanceUpdate()
    }
}

extension UIColor {
    convenience init?(hexString: String) {
        var text = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        if text.count == 3 {
            // #abc → #aabbcc
            var expanded = ""
            for ch in text { expanded.append(contentsOf: [ch, ch]) }
            text = expanded
        }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255.0,
                  green: CGFloat((value >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(value & 0xFF) / 255.0,
                  alpha: 1.0)
    }
}
