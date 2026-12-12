#!/bin/sh
# 在任意机器上跑能跑的那部分验证（Linux 也行）：
#   1) 配置层：真编译 + 真运行（只需要 Swift 工具链）
#   2) Swift 语法：逐文件 parse（UIKit 无 Linux 实现，只做语法检查）
#   3) 注入层：真实 Chromium 跑 bridge.js + twa.js
set -e
cd "$(dirname "$0")/.."

SWIFTC="${SWIFTC:-swiftc}"

echo "== 1. 配置层单元测试 =="
if command -v "$SWIFTC" >/dev/null 2>&1; then
  "$SWIFTC" -o /tmp/exviewer_config_test ExViewer/AppConfig.swift tests/config/main.swift
  /tmp/exviewer_config_test
else
  echo "   跳过：没有 swiftc"
fi

echo
echo "== 2. Swift 语法检查 =="
if command -v "$SWIFTC" >/dev/null 2>&1; then
  fail=0
  for f in ExViewer/*.swift; do
    if "$SWIFTC" -parse "$f" >/dev/null 2>&1; then
      echo "   OK   $f"
    else
      echo "   FAIL $f"
      "$SWIFTC" -parse "$f" 2>&1 | head -5
      fail=1
    fi
  done
  [ "$fail" = "0" ] || exit 1
else
  echo "   跳过：没有 swiftc"
fi

echo
echo "== 3. 注入层回归测试 =="
NODE_PATH="${NODE_PATH:-/root/workspace/sitecheck/node_modules}" node tests/bridge.test.mjs

echo
echo "全部可本地验证的项目通过（UIKit 编译仍需 macOS/Xcode）"
