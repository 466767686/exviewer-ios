// ExViewer iOS · 配置层单元测试
//
// AppConfig.swift 只依赖 Foundation，所以在 Linux 上也能真编译、真运行：
//   swiftc -o /tmp/config_test ExViewer/AppConfig.swift tests/config/main.swift && /tmp/config_test
//
// 覆盖：config.json 解析、JS 字面量转义（防注入）、URL 归一化。
import Foundation

var failures = 0

func check(_ name: String, _ ok: Bool, _ detail: String = "") {
    print((ok ? "PASS  " : "FAIL  ") + name + (detail.isEmpty ? "" : "  · " + detail))
    if !ok { failures += 1 }
}

// 1. 解析一份和 Android 版同结构的配置
let json = """
{"appName":"ExViewer","startUrl":"https://app.exloli.org/#tgWebAppData=x","initData":"","botUser":"exviewer_bot","onHomeScreen":false}
"""
let cfg = AppConfig.parse(Data(json.utf8))
check("appName", cfg.appName == "ExViewer", cfg.appName)
check("startUrl", cfg.startURL == "https://app.exloli.org/#tgWebAppData=x", cfg.startURL)
check("botUser", cfg.botUser == "exviewer_bot", cfg.botUser)
check("onHomeScreen", cfg.onHomeScreen == false)
check("rawJSON 被记录", AppConfig.rawJSON.contains("exviewer_bot"))

// 2. 空/坏 JSON 不崩，回落默认值
let empty = AppConfig.parse(Data("not json".utf8))
check("坏 JSON 回落默认 appName", empty.appName == "ExViewer")

// 3. JS 字面量转义：引号、换行、</script> 注入
let tricky = "he said \"hi\"\n</script><script>alert(1)</script>"
let lit = AppConfig.jsLiteral(tricky)
check("引号被转义", lit.contains("\\\""))
check("换行被转义", !lit.contains("\n"))
check("</ 被转义", !lit.contains("</"), lit)
check("字面量首尾是引号", lit.hasPrefix("\"") && lit.hasSuffix("\""))

// 4. URL 归一化（对应 Android normalize()）
check("补 https", AppConfig.normalized("app.exloli.org/x")?.absoluteString == "https://app.exloli.org/x",
      AppConfig.normalized("app.exloli.org/x")?.absoluteString ?? "nil")
check("保留已有 scheme", AppConfig.normalized("http://a.b/c")?.absoluteString == "http://a.b/c")
check("空串 → nil", AppConfig.normalized("   ") == nil)
check("去空白", AppConfig.normalized("  https://a.b  ")?.absoluteString == "https://a.b")

print(failures == 0 ? "\n全部通过" : "\n\(failures) 项失败")
exit(failures == 0 ? 0 : 1)
