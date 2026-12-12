# 功能映射表（Android → iOS）

审计对象：`/root/workspace/exviewer-apk`
- `java/com/exviewer/app/MainActivity.java` 1039 行（唯一 Activity）
- `assets/twa.js` 567 行（Telegram WebApp 兼容层，纯 JS）
- `assets/config.json`（appName / startUrl / initData / botUser / onHomeScreen）
- `assets/` 其余：无
- 数据库：无。网络层：无（只有一次 `HttpURLConnection` 抓首文档用于注入）。资源：图标 + strings/styles。

> 结论先说：**这个 Android 工程没有原生业务层可搬**。页面、列表、阅读器、搜索、收藏、
> 动画全部由远程 Mini App（`app.exloli.org`，React + Vite）渲染，Android 侧只有一个
> WebView 外壳 + 注入脚本。因此「功能移植」= 把这层外壳能力在 iOS 上等价重做。

| # | Android 能力 | 位置 | iOS 实现 | 状态 |
|---|---|---|---|---|
| 1 | 读配置（appName/startUrl/initData/botUser） | `loadConfig()` | `AppConfig.load()` | 已实现 |
| 2 | 启动地址决议：已存地址 > config > 手填 | `onCreate()` | `RootViewController.viewDidLoad()` | 已实现 |
| 3 | 续期模式：先开 telegram.org | `renewMode` + `RENEW_URL` | 同（`renewURLString`） | 已实现 |
| 4 | 首次说明弹窗 | `showIntro()` | `+UI.showIntro` | 已实现 |
| 5 | 手填地址（剪贴板预填） | `askForUrl()` | `+UI.askForURL` | 已实现 |
| 6 | 注入兼容层（早于页面脚本） | `shouldInterceptRequest` + `injectShim` | `WKUserScript(.atDocumentStart)` | 已实现 + 已测试 |
| 7 | Telegram 官方网页版不注入 | `isTelegramWeb` | 脚本内 hostname 判断 | 已实现 + 已测试 |
| 8 | 注入配置与 JS 桥 | `__EXV_CONFIG__` | 同 + `__EXV_INITDATA__/APPNAME/BOTUSER` | 已实现 + 已测试 |
| 9 | 外链交给系统（http 留在内） | `handleUrl()` / `openExternal()` | `decidePolicyFor navigationAction` | 已实现 |
| 10 | `target=_blank` / `window.open` | `onCreateWindow` | `targetFrame == nil` 分支 | 已实现 |
| 11 | Telegram 登录后自动进 bot 聊天 | `maybeOpenBot()` | `telegram.js` | 已实现 |
| 12 | 抓 mini app iframe 地址 | `watchIframes()` | `telegram.js` | 已实现 |
| 13 | 学到地址 → 弹窗确认 | `onLearnedUrl()` | `+UI.onLearnedURL` | 已实现 |
| 14 | 续期完成后自动回到应用 | `onLearnedUrl` renew 分支 | 同 | 已实现 |
| 15 | 主文档失败 → 错误页 | `showError()/hideError()` | `+UI.showError` | 已实现 |
| 16 | HTTP ≥400 主文档 → 错误页 | `onReceivedHttpError` | `decidePolicyFor navigationResponse` | 已实现 |
| 17 | `/api/` 401/403 → 登录过期 | `onReceivedHttpError` | 导航响应 + `bridge.js` 包 fetch/XHR | 已实现 + 已测试（fetch） |
| 18 | 过期弹窗（续期/改链接/稍后） | `showExpired()` | `+UI.showExpired` | 已实现 |
| 19 | 桥：openLink / openTelegram | `Bridge` | `+Bridge.dispatch` | 已实现 + 已测试 |
| 20 | 桥：close / toast / copy / vibrate | `Bridge` | `dismissSelf` / `showToast` / `UIPasteboard` / `Haptics` | 已实现 + 已测试 |
| 21 | 桥：initData / appName（同步返回） | `Bridge` | 预注入常量 + `bridge.js` 同步返回 | 已实现 + 已测试 |
| 22 | 桥：gotUrl | `Bridge` | `dispatch` → `onLearnedURL` | 已实现 |
| 23 | postEvent：close / open_link / open_tg_link | `Bridge.postEvent` | `handleWebAppEvent` | 已实现 |
| 24 | postEvent：setup_back_button | 同上 | 同上 | 已实现 + 已测试 |
| 25 | postEvent：header/bg/bottom 颜色 | 同上 | `applyBarColor` | 已实现 |
| 26 | 返回：页面返回键 > 页面自退 > 历史 > 退后台 | `onBackPressed()` | `goBackSmartly()`（左边缘滑动手势） | 已实现（末档差异见下） |
| 27 | 摄像头/麦克风授权 | `onPermissionRequest` | `requestMediaCapturePermissionFor`（iOS 15+） | 已实现 |
| 28 | 文件选择上传 | `REQ_FILE` + `onActivityResult` | `runOpenPanel` + `UIDocumentPicker` | 已实现 |
| 29 | 下载（不可显示的类型） | `DownloadListener` | `canShowMIMEType == false` | 已实现 |
| 30 | 状态栏/导航栏配色、夜间模式 | `applyBars()` | `preferredStatusBarStyle` + `traitCollectionDidChange` | 已实现 |
| 31 | 数据持久化（地址/登录态） | `SharedPreferences` + WebView storage | `UserDefaults` + `WKWebsiteDataStore.default()` | 已实现 |
| 32 | 生命周期保活（onPause/onResume） | `onPause/onResume` | iOS 由系统挂起，无需对应 | 平台差异 |
| 33 | `moveTaskToBack`（根页面返回=退后台） | `onBackPressed` 末档 | iOS 不允许程序退到后台 | **平台差异**：根页面滑动无动作 |
| 34 | `finish()`（页面 close） | `Bridge.close` | iOS 不允许自杀式退出 | **平台差异**：只收键盘，不退出 |
| 35 | 深链 `onNewIntent` | `onNewIntent` | 无 intent-filter，Android 也没注册，跳过 | 不需要 |
| 36 | 硬件返回键 | 系统 | iOS 无该键，改为左边缘滑动 | 平台差异 |
| 37 | 多窗口 `setSupportMultipleWindows` | WebView 设置 | iOS 无此开关，`window.open` 走 `targetFrame == nil` | 平台差异 |
| 38 | 缩放禁用 / 滚动条隐藏 | WebSettings | `scrollView.shows* = false`，viewport 由页面控制 | 已实现 |
| 39 | UA 去掉 `; wv` | `buildUserAgent()` | iOS UA 无该标记，保持系统 UA | 不需对应 |
| 40 | 算法暗黑（Android 12+ WebView） | `setAlgorithmicDarkeningAllowed` | iOS 无对应；页面自带暗色主题（`prefers-color-scheme`） | 平台差异 |

## 属于远程网页、不在本次移植范围的能力

这些在 `twa.js` 里以兼容层形式存在，真正实现都在 Mini App 的 JS 里，iOS 侧原样复用同一份
`twa.js`，因此行为一致：

- 收藏 / 推荐 / 搜索 / 标签 / 俱乐部 / 投票 / 评论（对应 `/api/favorites`、`/api/recommend`、
  `/api/search`、`/api/tags`、`/api/club`、`/api/vote`、`/api/best`、`/api/favorite-folders`）
- 漫画阅读器、分页、图片懒加载和缩放
- 页面转场、Swiper 轮播、Motion 动画（React 侧）
- Telegram 的 MainButton / BackButton / CloudStorage / Haptic / Popup 等 API 表面

## 已知视觉差异（必须说明，不能算「已还原」）

| 项 | Android | iOS | 原因 |
|---|---|---|---|
| 状态栏颜色 | 可按 `setHeaderColor` 改 | 只能选浅/深两种样式，底色跟页面背景 | iOS 没有 `setStatusBarColor` |
| 返回手势 | 系统返回键 / 手势 | 左边缘滑动 | 平台交互差异 |
| Toast | 系统 Toast | 自绘悬浮条 | iOS 无 Toast |
| 震动 | `Vibrator` 毫秒 | `UIFeedbackGenerator` 档位 | API 不同，强度不可精确对齐 |
| 启动页 | 无（直接白/深底） | `UILaunchScreen` 纯色 | 无 Android 启动图可对照 |
