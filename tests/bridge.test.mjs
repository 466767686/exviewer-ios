/**
 * ExViewer iOS · 注入层回归测试（不需要 macOS）
 *
 * 验证真正会被 WKWebView 注入的那段 JS：bridge.js（原生桥）+ twa.js（Telegram 兼容层）
 * 在 mock 掉 window.webkit.messageHandlers.exv 之后，行为是否和 Android 版的
 * @JavascriptInterface 契约一致。
 *
 * 跑法：node tests/bridge.test.mjs
 * 依赖：playwright-core（工作区里已有）
 */
import http from "node:http";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const ROOT = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const RES = path.join(ROOT, "ExViewer", "Resources");

const bridgeJS = fs.readFileSync(path.join(RES, "bridge.js"), "utf8");
const twaJS = fs.readFileSync(path.join(RES, "twa.js"), "utf8");
const config = JSON.parse(fs.readFileSync(path.join(RES, "config.json"), "utf8"));

// 和 RootViewController.documentScript() 保持同一套拼装顺序
const injected = `(function(){
window.__EXV_CONFIG__=${JSON.stringify(config)};
window.__EXV_INITDATA__="";
window.__EXV_APPNAME__=${JSON.stringify(config.appName)};
window.__EXV_BOTUSER__=${JSON.stringify(config.botUser)};
${bridgeJS}
${twaJS}
})();`;

// 复刻 Telegram 的真实编码：initData 是一条 user=<编码后的 JSON>&auth_date=… 的查询串，
// 整条再被编码一次塞进 hash（和线上那条地址一模一样）。
const rawQuery =
  "user=" +
  encodeURIComponent(
    JSON.stringify({
      id: 1951611043,
      first_name: "爱吃猫娘",
      username: "Yuri_Hana",
      language_code: "zh-hans",
    })
  ) +
  "&auth_date=1796058351&hash=test";

const HASH =
  "#tgWebAppData=" + encodeURIComponent(rawQuery) + "&tgWebAppVersion=9.6&tgWebAppPlatform=android";

const PAGE = `<!doctype html><html><head><meta charset="utf-8">
<script>
window.__calls = [];
window.webkit = { messageHandlers: { exv: { postMessage: function (o) { window.__calls.push(o); } } } };
// 模拟真实网络：/api/me 返 401，其余 200。注入层的包装器要能把它报给原生。
window.__realFetch = function (u) {
  var status = String(u).indexOf("/api/me") >= 0 ? 401 : 200;
  return Promise.resolve({ status: status, url: String(u) });
};
window.fetch = window.__realFetch;
</script>
<script>${injected}</script>
</head><body><div id="root"></div></body></html>`;

const server = http.createServer((req, res) => {
  res.writeHead(200, { "content-type": "text/html; charset=utf-8" });
  res.end(PAGE);
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const port = server.address().port;

const { chromium } = require("playwright-core");
const browser = await chromium.launch();
const page = await browser.newPage();
page.on("pageerror", (e) => console.log("  [pageerror]", e.message));
await page.goto(`http://127.0.0.1:${port}/app${HASH}`);

const results = [];
const check = (name, ok, detail = "") => {
  results.push({ name, ok, detail });
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${detail ? "  · " + detail : ""}`);
};

// 1. 兼容层先于页面脚本可用
const webapp = await page.evaluate(() => !!(window.Telegram && window.Telegram.WebApp));
check("window.Telegram.WebApp 已注入", webapp);

// 2. initData 从 URL hash 解析出来
const initInfo = await page.evaluate(() => {
  const w = window.Telegram.WebApp;
  return { len: (w.initData || "").length, user: w.initDataUnsafe && w.initDataUnsafe.user && w.initDataUnsafe.user.username };
});
check("initData 来自 hash", initInfo.len > 50, `len=${initInfo.len}`);
check("initDataUnsafe 解出用户", initInfo.user === "Yuri_Hana", String(initInfo.user));

// 3. 震动走 bridge
await page.evaluate(() => window.Telegram.WebApp.HapticFeedback.impactOccurred("medium"));
let calls = await page.evaluate(() => window.__calls);
check("HapticFeedback → vibrate", calls.some((c) => c.fn === "vibrate" && c.args[0] === "medium"));

// 4. 外链
await page.evaluate(() => window.Telegram.WebApp.openLink("https://example.com/x"));
calls = await page.evaluate(() => window.__calls);
check("openLink → openLink", calls.some((c) => c.fn === "openLink" && c.args[0] === "https://example.com/x"));

// 5. 返回协议
const back = await page.evaluate(() => {
  let hit = 0;
  window.Telegram.WebApp.BackButton.onClick(() => { hit++; });
  const handled = window.__exv_back && window.__exv_back();
  return { handled, hit };
});
check("BackButton.onClick 被 __exv_back 触发", back.handled === true && back.hit === 1);

// 6. fetch 401 → httpError（注入层必须在真实 fetch 外面包一层）
const reported = await page.evaluate(async () => {
  const before = window.__calls.length;
  await window.fetch("https://app.exloli.org/api/me");
  await window.fetch("https://app.exloli.org/api/best");
  return window.__calls.slice(before).filter((c) => c.fn === "httpError");
});
check("fetch 401 → httpError 上报", reported.length === 1 && String(reported[0].args[1]) === "401", JSON.stringify(reported));

// 7. postEvent 透传
await page.evaluate(() => window.Telegram.WebApp.close());
calls = await page.evaluate(() => window.__calls);
check("close() → close", calls.some((c) => c.fn === "close"));

// 8. MainButton 是页面内元素
const mainBtn = await page.evaluate(() => {
  window.Telegram.WebApp.MainButton.setText("开始阅读");
  window.Telegram.WebApp.MainButton.show();
  return !!document.querySelector("[data-exv-main-button]");
});
check("MainButton.show 渲染出底栏按钮", mainBtn);

// 9. 主题色写进 <meta theme-color>
const meta = await page.evaluate(() => {
  const m = document.querySelector('meta[name="theme-color"]');
  return m ? m.getAttribute("content") : null;
});
check("theme-color 已设置", !!meta, String(meta));

// 10. 页面自身脚本执行顺序：注入层不破坏页面
const pageAlive = await page.evaluate(() => document.body && document.body.children.length > 0);
check("页面 DOM 正常", pageAlive);

await browser.close();
server.close();

const failed = results.filter((r) => !r.ok);
console.log(`\n${results.length - failed.length}/${results.length} 通过`);
process.exit(failed.length === 0 ? 0 : 1);
