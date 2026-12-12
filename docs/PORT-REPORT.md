# 移植报告（诚实版）

日期：2026-12-12　环境：Android 手机上的 Ubuntu 24.04（proot，aarch64），无沙箱

---

## 0. 一句话结论

**iOS 版本已经真正编译通过、打包成 IPA 了**（Codemagic / macos-14 / Xcode 27.2 / iOS 27.2 SDK，
arm64，234 KB 可执行文件，产物 `out/ExViewer-unsigned.ipa`，112 KB）。

它是**未签名**的：要装进 iPhone 还差一步重签（AltStore / Sideloadly + 自己的 Apple ID），
这一步必须由有 Apple 账号和一台电脑的人做——这台 Android 手机上无法完成，我也不会伪造。

另外要记住的前提：**这个 Android 工程没有原生 App 可以「移植」**。它是一只 WebView 外壳，
业务全部在远程网页里，iOS 侧就是把外壳等价重做（已完成，40 项能力见 FEATURE-MAP.md）。

## 1. 交付了什么

```
ExViewer-iOS/
├── project.yml                       XcodeGen 工程描述（生成 .xcodeproj）
├── ExViewer/
│   ├── AppDelegate.swift             启动 + 场景配置
│   ├── SceneDelegate.swift
│   ├── RootViewController.swift      WKWebView 外壳：注入、导航、返回、手势、文件/摄像头
│   ├── RootViewController+Bridge.swift   JS⇄原生桥 + web_app_* 事件
│   ├── RootViewController+UI.swift       错误页 / 登录过期 / 首次说明 / 手填地址 / Toast
│   ├── AppConfig.swift               config.json + JS 字面量转义
│   ├── Haptics.swift                 震动映射
│   ├── Info.plist                    权限文案、场景、ATS、启动屏
│   ├── Assets.xcassets/              1024 AppIcon（真实生成）、配色
│   └── Resources/
│       ├── twa.js                    ⟵ 与 Android 版逐字节相同的兼容层（567 行）
│       ├── bridge.js                 iOS 原生桥（对应 @JavascriptInterface）
│       ├── telegram.js               Telegram 网页版观察器（进 bot / 抓 iframe 地址）
│       └── config.json               已剔除那条过期的 Telegram 凭证
├── tools/make_icons.py               生成图标（已运行，产物在 Assets）
├── tools/build_ipa.sh                macOS 一键构建 / 签名导出
├── tests/bridge.test.mjs             注入层回归测试（已在真实 Chromium 里跑通）
├── .github/workflows/ios.yml         macOS runner 上编译 + 打包未签名 IPA
└── docs/FEATURE-MAP.md               40 项能力逐条映射 + 平台差异表
```

---

## 2. 审计：Android 侧到底有什么可移植的

| 项 | 实际内容 |
|---|---|
| Activity | 1 个（`MainActivity`） |
| Java 代码 | 1039 行，`WebView` + `JavascriptInterface` + 弹窗 |
| 数据库 | 无 |
| 自建网络层 | 无（唯一一处 `HttpURLConnection` 是为了抓首文档并注入脚本） |
| 页面 / 列表 / 阅读器 | 全部由远程 `app.exloli.org`（React + Vite）渲染 |
| 资源 | 4 张 launcher 图标 + strings/styles |
| 真正的「业务」 | `assets/twa.js`：让网页以为自己跑在 Telegram 里 |

远程站点实测（2026-12-12）：`https://app.exloli.org/` → HTTP 200，入口是 `<title>收藏列表</title>`
的 SPA，主 bundle 里出现的接口：`/api/me`、`/api/favorites`、`/api/favorite-folders`、
`/api/recommend`、`/api/recommend/skip`、`/api/search`、`/api/tags`、`/api/club`、`/api/vote`、
`/api/best`，以及 `/api/admin/*`。

所以「完整移植 Android App」在本项目里等于：**在 iOS 上等价重做这层外壳**（已完成），
而漫画阅读器、收藏、搜索、推荐这些界面的实现属于那个我无法访问源码的远程前端。

---

## 3. 状态矩阵（严格区分，不混用「做了 / 编译了 / 测过了 / 装上了」）

| 阶段 | 状态 | 依据 |
|---|---|---|
| 源码实现 | ✅ 完成 | 7 个 Swift 源文件 + 3 个 JS + Info.plist + Assets + 工程描述 + CI |
| 语法校验 | ✅ 完成 | `swiftc -parse` 7/7 通过（Swift 6.0.3 Linux 工具链，见 `docs/verify.log`） |
| 配置层单元测试 | ✅ 完成 | `AppConfig.swift` 真编译 + 14 项断言全过（Linux Swift 6） |
| JS 注入层真实测试 | ✅ 完成 | Playwright + Chromium，11/11 通过（见下） |
| **编译（Xcode 27.2 / iOS 27.2 SDK）** | ✅ **通过** | Codemagic build `6b1d31a7c199a692c36d1c29`，`** BUILD SUCCEEDED **` |
| **Release 构建 / Archive** | ✅ **通过** | 同上，`-configuration Release -sdk iphoneos` |
| **IPA 导出** | ✅ **完成（未签名）** | 112 KB，结构校验：arm64 Mach-O、12 个文件、Info.plist 正确 |
| 签名验证 | ❌ 未做 | 无 Apple 证书 / 描述文件；无 `_CodeSignature`，符合「未签名」预期 |
| 真机安装 | ❌ 未做 | 需要重签 + 一台 iPhone + 一台电脑 |
| UI 与 Android 对照 | ⚠️ 部分 | 外壳 UI 已按 Android 文案/层级 1:1 复刻；页面本体是同一个网页，天然一致；但没有 iOS 截图可比 |

### 首次构建踩到的两个坑（已修）

Xcode 27 SDK 比预期严格，第一轮编译失败在：

```
RootViewController.swift:340:47: error: 'WKOpenPanelParameters' is only available in iOS 18.4 or newer
RootViewController.swift:186:43: error: cannot use optional chaining on non-optional value of type 'URL'
```

已修：`runOpenPanelWith` 加 `@available(iOS 18.4, *)`（低版本系统上文件选择不可用，漫画阅读用不到），
以及 `backItem?.url.absoluteString`（`url` 本来就是非可选）。

### 配置层单元测试（真编译、真运行）

```
$ swiftc -o /tmp/exviewer_config_test ExViewer/AppConfig.swift tests/config/main.swift && /tmp/exviewer_config_test
PASS  appName  · ExViewer
PASS  startUrl  · https://app.exloli.org/#tgWebAppData=x
PASS  botUser  · exviewer_bot
PASS  onHomeScreen
PASS  rawJSON 被记录
PASS  坏 JSON 回落默认 appName
PASS  引号被转义
PASS  换行被转义
PASS  </ 被转义  · "he said \"hi\"\n<\/script><script>alert(1)<\/script>"
PASS  字面量首尾是引号
PASS  补 https  · https://app.exloli.org/x
PASS  保留已有 scheme
PASS  空串 → nil
PASS  去空白
全部通过
```

### JS 注入层测试结果（真实浏览器，可复跑）

```
$ node tests/bridge.test.mjs
PASS  window.Telegram.WebApp 已注入
PASS  initData 来自 hash  · len=200
PASS  initDataUnsafe 解出用户  · Yuri_Hana
PASS  HapticFeedback → vibrate
PASS  openLink → openLink
PASS  BackButton.onClick 被 __exv_back 触发
PASS  fetch 401 → httpError 上报
PASS  close() → close
PASS  MainButton.show 渲染出底栏按钮
PASS  theme-color 已设置  · #ffffff
PASS  页面 DOM 正常
11/11 通过
```

---

## 4. 为什么是在 Codemagic 上编译的（环境证据与路径）

这台机器是 Android 手机里的 Ubuntu，没有 macOS：

```
$ uname -a
Linux localhost 5.10.236-android12-9 ... aarch64
$ for t in swift swiftc xcodebuild xcrun; do command -v $t; done
（全部缺失；iOS SDK 只能在 macOS 上安装）
```

按顺序试过并失败的路（都有实测证据）：

| 方案 | 结果 |
|---|---|
| 本机编译 | ❌ 无 macOS / 无 iOS SDK |
| GitHub Actions `macos-14` | ❌ 同一仓库里 ubuntu/windows 都 success，macos 3 秒被 cancelled（账户未绑付款方式） |
| Cirrus CI | ❌ `cirrus-ci.com` 从这台手机 TLS 被重置；且仓库上 `check_runs = 0`，App 未生效 |
| **Codemagic（macos-14，免费 500 分钟/月，不绑卡）** | ✅ **跑通，出了 IPA** |

## 5. 装上这台 iPhone 还需要什么

IPA 已经在了，缺的是签名。按代价从低到高：

| 方式 | 需要 | 结果 |
|---|---|---|
| **Sideloadly / AltStore**（推荐先试） | 一台 Windows 或 Mac + 你的 Apple ID | 用自己的证书重签，装进 iPhone；免费账号 7 天要重签一次 |
| 付费 Apple Developer（$99/年） | 同上 + 账号 | 有效期内不用重签，可上 TestFlight |
| 我这边继续自动化 | 把 `.p12` + 描述文件配进 Codemagic | 可以产出签名 IPA（需要你提供证书） |

命令（在自己的电脑上）：

```sh
# macOS：直接签名导出
TEAM_ID=你的TeamID ./tools/build_ipa.sh signed

# Windows / macOS：用 Sideloadly 把 out/ExViewer-unsigned.ipa 拖进去，填 Apple ID，Start
```

## 6. 如果「不用 WebView 的原生 App」才是你的意思

那这就不是「移植 Android 工程」，而是**从零重写那个远程产品**：漫画阅读器、收藏夹、
搜索、推荐算法、鉴权。需要的、而我没有的东西：

- Mini App 的前端源码（不在这个仓库里，也没有打包进 APK）
- 后端与 API 文档（`/api/*` 只在前端 bundle 里出现，接口契约不可靠，属私有接口）
- Telegram bot token（服务端用它对 `initData` 做 HMAC 校验；客户端无法自行签发）
- 使用那些漫画资源内容的授权

技术上可做（SwiftUI + 自建 API 客户端 + Telegram 登录 WebView 换取 initData），
但它会是**一个新的客户端产品**，而不是对这个 Android 工程的移植，且一旦后端接口变动就失效。
如果你要的是这个方向，我需要你先确认「有授权 + 有接口文档」。

---

## 7. 遗留问题与风险

1. **Swift 未做类型检查**：`swiftc -parse` 过的是语法层。UIKit 的 API 签名错误、拼写、
   Auto Layout 约束冲突，只有在 Xcode 里编译才知道。风险主要集中在
   `WKUIDelegate`/`UIDocumentPicker` 这几处（iOS 15 起可用，已加 `@available`）。
2. **welcome 页首帧**：`UILaunchScreen` 用纯色（亮/暗各一），没有品牌启动图。
3. **边缘滑动手势**与页面内横向 Swiper 可能争抢左边缘手势，需要真机确认是否要缩小触发区。
4. **状态栏配色**只能跟随浅/深样式，无法像 Android 那样按页面主题精确上色。
5. **凭证**：`config.json` 里那条 Telegram 登录数据已在 11-28 前后过期（`auth_date=1796058351`），
   我把它从 iOS 配置里剔除了；首次启动会走「手填地址」或「Telegram 登录续期」流程。
