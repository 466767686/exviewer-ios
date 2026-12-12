# 构建与交付

## 需要什么

- macOS 13+，Xcode 15+
- `xcodegen`：`brew install xcodegen`
- 真机安装另需 Apple ID（免费个人签名即可，7 天有效期）或付费开发者账号

## 一键构建（macOS）

```sh
git clone <这个目录>
cd ExViewer-iOS
brew install xcodegen
./tools/build_ipa.sh              # 未签名 IPA → out/ExViewer-unsigned.ipa
TEAM_ID=ABCDE12345 ./tools/build_ipa.sh signed   # 签名导出（需钥匙串里已有证书）
```

## 用 Xcode 打开

```sh
xcodegen generate
open ExViewer.xcodeproj
```

首次打开要在 target → Signing & Capabilities 里选自己的 Team。

## 没有 Mac：用 GitHub Actions

`.github/workflows/ios.yml` 会在 `macos-14` 上执行
`xcodegen → xcodebuild (CODE_SIGNING_ALLOWED=NO) → zip Payload → artifact`。
产物是**未签名 IPA**，只能证明代码编译通过；要装进 iPhone 还得重签：

- AltStore / Sidekiq … 任一自签工具，用你的 Apple ID 重签后安装
- 或者把 `.p12` + 描述文件放进 Secrets，改走签名导出

## 未签名 IPA 的验证边界

| 能证明 | 不能证明 |
|---|---|
| Swift 能编译、能链接、能打包 | 能装到 iPhone |
| Info.plist / 资源 / 图标合法 | 真机功能正常 |
| — | App Store 可提交 |

## 跑注入层测试（任何平台都行）

```sh
cd ExViewer-iOS
NODE_PATH=<有 playwright-core 的目录> node tests/bridge.test.mjs
```

它会用真实 Chromium 加载 `bridge.js + twa.js`，mock 掉 `window.webkit.messageHandlers.exv`，
逐条核对和 Android `@JavascriptInterface` 一致的行为契约。
