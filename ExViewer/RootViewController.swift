import UIKit
import UniformTypeIdentifiers
import WebKit

/// ExViewer 的 iOS 主界面。
///
/// 对应 Android 的 MainActivity：一个全屏 WKWebView + 注入的 Telegram WebApp 兼容层。
/// 所有业务界面都由远程 Mini App 自己渲染；这一层负责「让它以为跑在 Telegram 里」，
/// 以及外壳能力（外链、震动、剪贴板、Toast、返回、登录续期、错误页）。
final class RootViewController: UIViewController {

    /// 与 Android 的 SharedPreferences 键一一对应，保证迁移时能对上。
    enum PrefKey {
        static let startURL = "start_url"
        static let renewMode = "renew_mode"
        static let introDone = "intro_done"
        static let learnedURL = "learned_url"
    }

    static let renewURLString = "https://web.telegram.org/k/"

    var config = AppConfig()
    var configJSON = "{}"

    var webView: WKWebView!
    var errorView: UIView?
    var toastBox: UIView?
    var progressBox: UIView?
    var autoRenewCount = 0
    var filePickerCompletion: (([URL]?) -> Void)?

    var backButtonVisible = false
    var expiredShown = false
    var renewMode = false
    var learnShown = ""

    // MARK: - 生命周期

    override func viewDidLoad() {
        super.viewDidLoad()

        config = AppConfig.load()
        configJSON = AppConfig.rawJSON.replacingOccurrences(of: "</", with: "<\\/")
        view.backgroundColor = .systemBackground

        buildWebView()
        installEdgeSwipe()

        if defaults.bool(forKey: PrefKey.renewMode) {
            beginAutoRenew()
            return
        }

        let saved = (defaults.string(forKey: PrefKey.startURL) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let start = saved.isEmpty
            ? config.startURL.trimmingCharacters(in: .whitespacesAndNewlines)
            : saved

        guard !start.isEmpty, let url = AppConfig.normalized(start) else {
            beginAutoRenew()
            return
        }

        if start.contains("web.telegram.org") && !defaults.bool(forKey: PrefKey.introDone) {
            showIntro(url: url)
        } else {
            webView.load(URLRequest(url: url))
        }
    }

    deinit {
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "exv")
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        traitCollection.userInterfaceStyle == .dark ? .lightContent : .darkContent
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        setNeedsStatusBarAppearanceUpdate()
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            view.backgroundColor = .systemBackground
        }
    }

    var defaults: UserDefaults { UserDefaults.standard }

    // MARK: - WebView

    private func buildWebView() {
        let content = WKUserContentController()
        content.add(self, name: "exv")
        if let script = documentScript() {
            content.addUserScript(WKUserScript(source: script,
                                              injectionTime: .atDocumentStart,
                                              forMainFrameOnly: true))
        }
        content.addUserScript(WKUserScript(source: telegramWatcherScript(),
                                           injectionTime: .atDocumentStart,
                                           forMainFrameOnly: true))

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()          // 对应 DOM storage + cookie 持久化
        cfg.userContentController = content
        cfg.allowsInlineMediaPlayback = true       // 视频内联播放
        cfg.mediaTypesRequiringUserActionForPlayback = []   // 对应 setMediaPlaybackRequiresUserGesture(false)
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.defaultWebpagePreferences.preferredContentMode = .mobile

        let web = WKWebView(frame: .zero, configuration: cfg)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = false   // 返回统一走 goBackSmartly()
        web.backgroundColor = .clear
        web.isOpaque = false
        web.scrollView.showsVerticalScrollIndicator = false
        web.scrollView.showsHorizontalScrollIndicator = false
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        webView = web
    }

    /// 主文档注入：config → 原生桥 → twa.js。Telegram 官方网页版里不注入。
    private func documentScript() -> String? {
        let bridge = AppConfig.readBundleText("bridge")
        let shim = AppConfig.readBundleText("twa")
        guard !shim.isEmpty else { return nil }

        let preamble = """
        window.__EXV_CONFIG__=\(configJSON);\
        window.__EXV_INITDATA__=\(AppConfig.jsLiteral(config.initData));\
        window.__EXV_APPNAME__=\(AppConfig.jsLiteral(config.appName));\
        window.__EXV_BOTUSER__=\(AppConfig.jsLiteral(config.botUser));
        """

        return """
        (function(){
        try{var __h=location.hostname;if(__h==='web.telegram.org'||__h==='web.telegram.dog'){return;}}catch(e){}
        \(preamble)
        \(bridge)
        \(shim)
        })();
        """
    }

    /// 只在 Telegram 网页版里生效：自动进 bot 聊天 + 抓 mini app 的 iframe 地址。
    private func telegramWatcherScript() -> String {
        let watch = AppConfig.readBundleText("autopilot")
        return """
        (function(){
        try{var __h=location.hostname;if(__h!=='web.telegram.org'&&__h!=='web.telegram.dog'){return;}}catch(e){return;}
        window.__EXV_BOTUSER__=\(AppConfig.jsLiteral(config.botUser));
        \(watch)
        })();
        """
    }

    // MARK: - 返回

    /// 对应 Android 的 onBackPressed：页面要了返回键就交给页面，
    /// 否则问页面能不能自己退，最后才回退历史（跳过带登录参数的那条）。
    /// 根页面上 Android 退到后台；iOS 不允许程序退出，这里什么都不做。
    func goBackSmartly() {
        if backButtonVisible {
            webView.evaluateJavaScript(
                "window.Telegram&&window.Telegram.WebView&&window.Telegram.WebView.receiveEvent('back_button_pressed','')",
                completionHandler: nil)
            return
        }
        let js = "(function(){try{return window.__exv_back&&window.__exv_back()===true}catch(e){return false}})()"
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            if let handled = result as? Bool, handled { return }
            if let handled = result as? NSNumber, handled.boolValue { return }
            let backItem = self.webView.backForwardList.backItem
            if let backURL = backItem?.url.absoluteString, !backURL.contains("tgWebAppData") {
                self.webView.goBack()
            }
        }
    }

    private func installEdgeSwipe() {
        let pan = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(handleEdgeSwipe(_:)))
        pan.edges = .left
        pan.delegate = self
        pan.cancelsTouchesInView = false
        webView.addGestureRecognizer(pan)
    }

    @objc private func handleEdgeSwipe(_ recognizer: UIScreenEdgePanGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        goBackSmartly()
    }

    // MARK: - 自动续期（不需要用户点）

    /// 打开 Telegram 官方网页版，由 autopilot.js 自动进 bot 聊天、点「打开应用」、抓地址。
    /// 45 秒还拿不到就退回手动粘贴，避免把人困在登录页。
    func beginAutoRenew() {
        // 防止「抓到地址 → 还 401 → 又续期」死循环
        autoRenewCount += 1
        if autoRenewCount > 2 {
            hideProgress()
            askForURL()
            return
        }
        renewMode = true
        expiredShown = false
        defaults.set(true, forKey: PrefKey.renewMode)
        hideError()
        showProgress("正在通过 Telegram 自动获取登录信息…")
        if let url = URL(string: Self.renewURLString) {
            webView.load(URLRequest(url: url))
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 45) { [weak self] in
            guard let self = self, self.renewMode else { return }
            self.renewMode = false
            self.defaults.set(false, forKey: PrefKey.renewMode)
            self.hideProgress()
            self.askForURL()
        }
    }

    // MARK: - 外链 / 工具

    /// 对应 Android 的 openExternal。
    func openExternal(_ url: URL) {
        UIApplication.shared.open(url, options: [:]) { [weak self] ok in
            if !ok { self?.showToast("打不开这个链接") }
        }
    }

    func dismissSelf() {
        // Android 是 finish()。iOS 不允许程序主动退出，只能回到桌面由用户操作；
        // 页面主动 close 时不做任何破坏性动作，避免用户「被退出」。
        view.endEditing(true)
    }
}

// MARK: - 手势代理

extension RootViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

// MARK: - 导航代理

extension RootViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {

        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = (url.scheme ?? "").lowercased()

        // 非 http(s)：交给系统（tg:// / mailto / tel / sms / itms-apps …）
        if scheme != "http" && scheme != "https" {
            if scheme == "about" || scheme == "data" {
                decisionHandler(.allow)
                return
            }
            openExternal(url)
            decisionHandler(.cancel)
            return
        }

        // 回退到带登录参数的那条历史 = 整个应用重新加载，和 Android 一样拦掉
        if navigationAction.navigationType == .backForward,
           url.absoluteString.contains("tgWebAppData") {
            decisionHandler(.cancel)
            return
        }

        // 新窗口（target=_blank / window.open）：普通网页留在本 WebView，其它交给系统
        if navigationAction.targetFrame == nil {
            decisionHandler(.cancel)
            if navigationAction.navigationType == .linkActivated {
                openExternal(url)
            } else {
                webView.load(URLRequest(url: url))
            }
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {

        if let http = navigationResponse.response as? HTTPURLResponse {
            let text = http.url?.absoluteString ?? ""
            // 对应 Android 的 onReceivedHttpError：接口 401/403 → 登录过期
            if !navigationResponse.isForMainFrame,
               text.contains("/api/"),
               http.statusCode == 401 || http.statusCode == 403,
               !expiredShown {
                expiredShown = true
                DispatchQueue.main.async { [weak self] in self?.showExpired() }
            }
            if navigationResponse.isForMainFrame && http.statusCode >= 400 {
                DispatchQueue.main.async { [weak self] in self?.showError() }
            }
        }

        // 不能直接显示的类型（zip / apk / 未知二进制）→ 交系统下载，和 Android 的 DownloadListener 等价
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.cancel)
            if let url = navigationResponse.response.url {
                openExternal(url)
            }
            return
        }

        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        backButtonVisible = false
        hideError()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        showError()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled { return }
        showError()
    }
}

// MARK: - UI 代理（文件选择 / 摄像头麦克风）

extension RootViewController: WKUIDelegate {

    @available(iOS 15.0, *)
    func webView(_ webView: WKWebView,
                 requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType,
                 decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        // 对应 Android 的 onPermissionRequest：交给系统弹窗，用户拒绝就不给
        decisionHandler(.prompt)
    }

    @available(iOS 18.4, *)
    func webView(_ webView: WKWebView,
                 runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        filePickerCompletion = completionHandler
        var types: [UTType] = [.image, .movie]
        if parameters.allowsMultipleSelection {
            // 多选在文档选择器里天然支持
            types.append(.pdf)
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = parameters.allowsMultipleSelection
        picker.delegate = self
        present(picker, animated: true)
    }
}

extension RootViewController: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        filePickerCompletion?(urls)
        filePickerCompletion = nil
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        filePickerCompletion?(nil)
        filePickerCompletion = nil
    }
}
