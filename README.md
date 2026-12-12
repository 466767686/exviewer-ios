# ExViewer for iOS

把 Telegram Mini App「ExViewer」（漫画站 `app.exloli.org`）装成独立 iOS App。

这不是一个「原生重写」的 App —— 和 Android 版一样，它是**外壳**：一个 `WKWebView` 加载
Mini App 的正式地址，并在页面脚本执行之前注入 Telegram WebApp 兼容层，让网页以为自己跑在
Telegram 客户端里。页面、动画、业务全在网页里，两端因此天然一致。

```
┌──────────────────────────────┐
│ RootViewController           │
│  ├─ WKWebView (全屏)          │
│  │    ├─ 注入 bridge.js       │  ← JS ⇄ 原生
│  │    ├─ 注入 twa.js          │  ← Telegram.WebApp 兼容层（与 Android 同一份）
│  │    └─ 远程 Mini App        │
│  ├─ 错误页 / 登录过期 / Toast │
│  └─ 左边缘滑动 = 返回         │
└──────────────────────────────┘
```

## 构建状态

- ✅ 编译通过：Codemagic / macos-14 / Xcode 27.2 / iOS 27.2 SDK，arm64
- ✅ IPA 已产出：`out/ExViewer-unsigned.ipa`（112 KB，**未签名**）
- ❌ 未做：签名、真机安装、真机运行验证（需要 Apple ID + 一台电脑）

详细的实测记录、踩过的坑和还差的步骤见 [docs/PORT-REPORT.md](docs/PORT-REPORT.md)。

## 和 Android 版的关系

| | Android | iOS |
|---|---|---|
| 外壳 | `MainActivity` (1039 行 Java) | `RootViewController` + 2 个扩展 |
| 注入 | 抓 HTML 再插 `<head>` | `WKUserScript(.atDocumentStart)` |
| 桥 | `@JavascriptInterface` | `WKScriptMessageHandler` |
| 兼容层 | `assets/twa.js` | 同一份文件，原样复用 |
| 存储 | SharedPreferences + DOM storage | UserDefaults + WKWebsiteDataStore |

能力对照见 [docs/FEATURE-MAP.md](docs/FEATURE-MAP.md)，运行状态和阻塞项见
[docs/PORT-REPORT.md](docs/PORT-REPORT.md)，构建步骤见 [BUILD.md](BUILD.md)。

## 首次启动

`config.json` 里**没有**内置登录地址（Android 版那条凭证是 Telegram 签发的，24 小时有效，
已于 11-28 过期，不应进仓库）。所以第一次打开会：

1. 弹「打开哪个应用」，粘贴一条 Mini App 地址；或
2. 走「自动续期」：在 App 内打开 Telegram 网页版登录一次 → 进 `@exviewer_bot` →
   点「打开应用」→ App 自动抓到带签名的地址并记住。

之后每次打开直连，凭证过期时（接口 401/403）再提示续期。

## 目录

```
ExViewer/            源码（Swift + 资源）
tools/               图标生成、macOS 构建脚本
tests/               注入层回归测试（Chromium）
.github/workflows/   macOS 编译流水线
docs/                功能映射表、移植报告
```
