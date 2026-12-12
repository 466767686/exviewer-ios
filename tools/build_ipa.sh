#!/bin/sh
# 在 macOS 上构建 ExViewer.ipa。
#   ./tools/build_ipa.sh            未签名（只验证能编译、能打包）
#   ./tools/build_ipa.sh signed     用钥匙串里的证书签名导出（需先配好 Team ID）
set -e
cd "$(dirname "$0")/.."

MODE="${1:-unsigned}"

command -v xcodebuild >/dev/null || { echo "需要 macOS + Xcode"; exit 1; }
command -v xcodegen  >/dev/null || { echo "先 brew install xcodegen"; exit 1; }

xcodegen generate

if [ "$MODE" = "signed" ]; then
  : "${TEAM_ID:?签名导出需要 TEAM_ID，例如 TEAM_ID=ABCDE12345 ./tools/build_ipa.sh signed}"
  xcodebuild -project ExViewer.xcodeproj -scheme ExViewer \
    -configuration Release -sdk iphoneos \
    -derivedDataPath build \
    DEVELOPMENT_TEAM="$TEAM_ID" \
    CODE_SIGN_STYLE=Automatic \
    -archivePath build/ExViewer.xcarchive archive
  cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>development</string>
  <key>signingStyle</key><string>automatic</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>stripSwiftSymbols</key><true/>
  <key>compileBitcode</key><false/>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath build/ExViewer.xcarchive \
    -exportOptionsPlist build/ExportOptions.plist \
    -exportPath out
  ls -lh out/*.ipa
else
  xcodebuild -project ExViewer.xcodeproj -scheme ExViewer \
    -configuration Release -sdk iphoneos -derivedDataPath build \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
  APP="build/Build/Products/Release-iphoneos/ExViewer.app"
  [ -d "$APP" ] || { echo "没找到 $APP"; exit 1; }
  rm -rf Payload out
  mkdir -p Payload out
  cp -R "$APP" Payload/
  zip -qry out/ExViewer-unsigned.ipa Payload
  rm -rf Payload
  ls -lh out/ExViewer-unsigned.ipa
  echo "未签名 IPA 需要 AltStore / Sideloadly / 自己的证书重签才能装到真机"
fi
