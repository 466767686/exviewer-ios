import UIKit
import WebKit

/// 外壳自己的 UI：错误页、登录过期、首次说明、手填网址、Toast、学到地址后的确认。
/// 对应 Android 版 showError / showExpired / showIntro / askForUrl / Toast / onLearnedUrl。
extension RootViewController {

    // MARK: - 学到直连地址

    func onLearnedURL(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 12, text.lowercased().hasPrefix("http") else { return }
        let low = text.lowercased()
        if low.contains("web.telegram.org") || low.contains("t.me/") || low.contains("telegram.org/") {
            return
        }
        guard let url = URL(string: text) else { return }

        if renewMode {
            guard low.contains("tgwebappdata") else { return }
            renewMode = false
            expiredShown = false
            defaults.set(false, forKey: PrefKey.renewMode)
            defaults.set(text, forKey: PrefKey.startURL)
            hideProgress()
            showToast("登录信息已刷新")
            webView.load(URLRequest(url: url))
            return
        }

        if text == learnShown { return }
        learnShown = text
        defaults.set(text, forKey: PrefKey.learnedURL)
        guard presentedViewController == nil else { return }

        let shown = text.count > 150 ? String(text.prefix(150)) + "…" : text
        let alert = UIAlertController(
            title: "拿到应用的直连地址了",
            message: shown + "\n\n以后可以不用经过 Telegram 网页版，直接用这个地址启动。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "直接启动试试", style: .default) { [weak self] _ in
            self?.defaults.set(text, forKey: PrefKey.startURL)
            self?.webView.load(URLRequest(url: url))
        })
        alert.addAction(UIAlertAction(title: "复制完整链接", style: .default) { _ in
            UIPasteboard.general.string = text
        })
        alert.addAction(UIAlertAction(title: "先不用", style: .cancel))
        presentWhenReady(alert)
    }

    // MARK: - 错误页

    func showError() {
        guard errorView == nil else { return }

        let box = UIView()
        box.backgroundColor = .systemBackground
        box.translatesAutoresizingMaskIntoConstraints = false

        let title = UILabel()
        title.text = "打不开这个页面"
        title.font = .systemFont(ofSize: 18, weight: .semibold)
        title.textAlignment = .center

        let subtitle = UILabel()
        subtitle.text = "检查网络后重试，或换一个链接"
        subtitle.font = .systemFont(ofSize: 13)
        subtitle.textColor = .secondaryLabel
        subtitle.textAlignment = .center
        subtitle.numberOfLines = 0

        let retry = UIButton(type: .system)
        retry.setTitle("重试", for: .normal)
        retry.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        retry.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)

        let change = UIButton(type: .system)
        change.setTitle("更换链接", for: .normal)
        change.titleLabel?.font = .systemFont(ofSize: 16)
        change.addTarget(self, action: #selector(changeURLTapped), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [title, subtitle, retry, change])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 8
        stack.setCustomSpacing(20, after: subtitle)
        stack.setCustomSpacing(6, after: retry)
        stack.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(stack)

        view.addSubview(box)
        NSLayoutConstraint.activate([
            box.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            box.topAnchor.constraint(equalTo: view.topAnchor),
            box.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: box.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: box.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: box.trailingAnchor, constant: -28)
        ])

        box.alpha = 0
        UIView.animate(withDuration: 0.18) { box.alpha = 1 }
        errorView = box
    }

    @objc func retryTapped() {
        hideError()
        webView.reload()
    }

    @objc func changeURLTapped() {
        hideError()
        askForURL()
    }

    func hideError() {
        errorView?.removeFromSuperview()
        errorView = nil
    }

    // MARK: - 登录过期 / 续期

    func showExpired() {
        // 不再问用户：直接自动续期。失败会在超时后弹手动粘贴作为兜底。
        beginAutoRenew()
    }

    func showExpiredDialogManually() {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "登录信息过期了",
            message: "这个应用用 Telegram 签发的登录信息鉴权，一般 24 小时有效。\n\n"
                + "「自动续期」会在应用内打开 Telegram 官方网页版：登录一次（如果还没登录）→ "
                + "打开这个 bot 的聊天 → 点「打开应用」，App 会自动抓取新的登录信息，然后回到秒开模式。\n\n"
                + "也可以手动「更新链接」，粘贴一条新的应用地址。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "自动续期", style: .default) { [weak self] _ in
            self?.afterDismiss { $0.startRenew() }
        })
        alert.addAction(UIAlertAction(title: "更新链接", style: .default) { [weak self] _ in
            self?.afterDismiss { $0.askForURL() }
        })
        alert.addAction(UIAlertAction(title: "稍后", style: .cancel) { [weak self] _ in
            self?.expiredShown = false
        })
        presentWhenReady(alert)
    }

    func startRenew() {
        renewMode = true
        expiredShown = false
        defaults.set(true, forKey: PrefKey.renewMode)
        hideError()
        if let url = URL(string: Self.renewURLString) {
            webView.load(URLRequest(url: url))
        }
        showToast("登录后在聊天里点「打开应用」，打开后会自动刷新登录信息", long: true)
    }

    // MARK: - 首次说明

    func showIntro(url: URL) {
        let bot = config.botUser.isEmpty ? "" : "@" + config.botUser
        let alert = UIAlertController(
            title: "第一次使用",
            message: "这个应用把 Telegram 官方网页版封装成了独立 App。\n\n"
                + "首次需要在这里登录一次你的 Telegram 账号（手机号 + 验证码，验证码只填在 telegram.org 的页面里，"
                + "App 本身不读取、不保存）。登录状态会留在本机，之后打开就直接进入 " + bot + " 的应用。\n\n"
                + "如果你已经有应用的直接网址，也可以跳过登录直接填。",
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "开始登录", style: .default) { [weak self] _ in
            self?.afterDismiss { vc in
                vc.defaults.set(true, forKey: PrefKey.introDone)
                vc.webView.load(URLRequest(url: url))
            }
        })
        alert.addAction(UIAlertAction(title: "我有网址", style: .default) { [weak self] _ in
            self?.afterDismiss { vc in
                vc.defaults.set(true, forKey: PrefKey.introDone)
                vc.askForURL()
            }
        })
        presentWhenReady(alert)
    }

    // MARK: - 手填网址

    func askForURL() {
        var prefill = config.startURL
        if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           clip.lowercased().hasPrefix("http://") || clip.lowercased().hasPrefix("https://") {
            prefill = clip
        }

        let alert = UIAlertController(
            title: "打开哪个应用",
            message: "第一次用可以点「用 Telegram 登录获取」：在 App 内登录一次 Telegram → 进 @"
                + (config.botUser.isEmpty ? "bot" : config.botUser)
                + " → 点「打开应用」，地址会自动记下来。\n\n已经有一条带登录信息的网址，也可以直接粘贴。",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "https://…"
            field.text = prefill
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "用 Telegram 登录获取", style: .default) { [weak self] _ in
            self?.afterDismiss { $0.startRenew() }
        })
        alert.addAction(UIAlertAction(title: "打开", style: .default) { [weak self, weak alert] _ in
            guard let self = self else { return }
            let raw = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, let url = AppConfig.normalized(raw) else { return }
            self.defaults.set(raw, forKey: PrefKey.startURL)
            self.config.startURL = raw
            self.expiredShown = false
            self.hideError()
            self.webView.load(URLRequest(url: url))
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        presentWhenReady(alert)
    }


    /// viewDidLoad 里、或第一个导航回调里弹窗时，VC 还没进窗口层级，直接 present 会失败。
    /// 这里等它进窗口再弹，最多重试 20 次（≈7 秒）。
    func presentWhenReady(_ vc: UIViewController, attempt: Int = 0) {
        guard attempt < 20 else { return }
        if view.window == nil || presentedViewController != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.presentWhenReady(vc, attempt: attempt + 1)
            }
            return
        }
        present(vc, animated: true)
    }

    // MARK: - 进度层（自动续期时盖在 WebView 上）

    func showProgress(_ text: String) {
        hideProgress()
        // 同一个页面重复调用时只更新文案


        let box = UIView()
        box.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        box.translatesAutoresizingMaskIntoConstraints = false

        let spinner = UIActivityIndicatorView(style: .large)
        spinner.color = .white
        spinner.startAnimating()
        spinner.translatesAutoresizingMaskIntoConstraints = false

        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = .systemFont(ofSize: 14)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.tag = 7
        label.translatesAutoresizingMaskIntoConstraints = false

        box.addSubview(spinner)
        box.addSubview(label)
        view.addSubview(box)

        NSLayoutConstraint.activate([
            box.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            box.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            box.topAnchor.constraint(equalTo: view.topAnchor),
            box.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            spinner.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: box.centerYAnchor, constant: -30),
            label.topAnchor.constraint(equalTo: spinner.bottomAnchor, constant: 18),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -32)
        ])
        progressBox = box
    }

    func updateProgress(_ text: String) {
        guard let box = progressBox else { return }
        for sub in box.subviews where sub.tag == 7 {
            (sub as? UILabel)?.text = text
        }
    }

    func hideProgress() {
        progressBox?.removeFromSuperview()
        progressBox = nil
    }

    // MARK: - Toast

    /// UIAlertController 的 action 回调发生在 dismiss 完成之前，
    /// 里面直接 present 下一个控制器会失败，所以延后一拍。
    func afterDismiss(_ block: @escaping (RootViewController) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self = self else { return }
            block(self)
        }
    }

    func showToast(_ text: String, long: Bool = false) {
        toastBox?.removeFromSuperview()
        toastBox = nil
        guard !text.isEmpty else { return }

        let box = UIView()
        box.backgroundColor = UIColor.black.withAlphaComponent(0.82)
        box.layer.cornerRadius = 12
        box.translatesAutoresizingMaskIntoConstraints = false
        box.alpha = 0

        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = .systemFont(ofSize: 14)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(label)

        view.addSubview(box)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 16),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -16),
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
            box.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            box.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -56),
            box.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            box.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32)
        ])

        toastBox = box
        UIView.animate(withDuration: 0.2) { box.alpha = 1 }
        let seconds: TimeInterval = long ? 3.6 : 2.0
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self, weak box] in
            guard let box = box else { return }
            UIView.animate(withDuration: 0.25, animations: { box.alpha = 0 }) { _ in
                box.removeFromSuperview()
                if self?.toastBox === box { self?.toastBox = nil }
            }
        }
    }
}
