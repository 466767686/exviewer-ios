/* ExViewer · Telegram 网页版自动驾驶（只在 web.telegram.org 里生效）
 *
 * 目标：让「续期」这件事不需要用户点。
 *   1. 登录态还在（cookie）→ 自动进 @exviewer_bot 的聊天
 *   2. 自动点机器人菜单里的「打开应用 / START」按钮
 *   3. 抓到 mini app 的 iframe 地址 → 交给原生存下来
 *
 * 任何一步失败都不死循环：原生那边有超时，超时会退回手动粘贴。
 */
(function () {
  if (window.__EXV_AUTOPILOT__) return;
  window.__EXV_AUTOPILOT__ = true;

  var botUser = window.__EXV_BOTUSER__ || '';
  var started = Date.now();

  function post(fn, text) {
    try {
      var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.exv;
      if (h) h.postMessage({ fn: fn, args: [String(text || '')] });
    } catch (e) {}
  }

  function bridge() {
    return window.ExViewerBridge || null;
  }

  function visible(el) {
    if (!el) return false;
    var r = el.getBoundingClientRect();
    return r.width > 0 && r.height > 0;
  }

  /* 1. 进 bot 聊天 ------------------------------------------------------ */
  var wentToBot = false;
  function goToBot() {
    if (wentToBot || !botUser) return;
    if (!document.querySelector('.chatlist-chat,.chat-item,.chatlist')) return;
    if (location.hash.indexOf('@') >= 0) {
      wentToBot = true;
      return;
    }
    wentToBot = true;
    post('progress', '已进入 Telegram，正在打开 @' + botUser);
    location.href = 'https://web.telegram.org/k/#@' + botUser;
  }

  /* 2. 点「打开应用」 -------------------------------------------------- */
  var APP_BUTTON = /打开应用|开启应用|打开小程序|open\s*app|launch|开始|start/i;

  function findAppButton() {
    var nodes = document.querySelectorAll('button,a,div[role="button"],.btn');
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      var text = (el.innerText || el.textContent || '').trim();
      if (!text || text.length > 24) continue;
      if (!APP_BUTTON.test(text)) continue;
      if (!visible(el)) continue;
      // 排除「开始登录」这类无关按钮
      if (/登录|login|设置|settings|注销/i.test(text)) continue;
      return el;
    }
    return null;
  }

  function openApp() {
    var btn = findAppButton();
    if (!btn) return false;
    post('progress', '正在点「' + (btn.innerText || btn.textContent || '').trim().slice(0, 12) + '」');
    try {
      btn.click();
      return true;
    } catch (e) {
      try {
        btn.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));
        return true;
      } catch (e2) {}
    }
    return false;
  }

  /* 3. 盯 iframe / window.open ---------------------------------------- */
  var sent = '';
  function reportUrl(u) {
    if (!u || u.indexOf('http') !== 0) return;
    if (u.indexOf('web.telegram.org') >= 0 || u.indexOf('telegram.org') >= 0) return;
    if (u === sent) return;
    sent = u;
    var br = bridge();
    if (br && br.gotUrl) br.gotUrl(u);
  }

  function scanFrames() {
    var frames = document.querySelectorAll('iframe');
    for (var i = 0; i < frames.length; i++) reportUrl(frames[i].src || '');
    // Telegram Web K 也会在 .popup 里塞 iframe
    var popups = document.querySelectorAll('.popup .popup-container iframe');
    for (var j = 0; j < popups.length; j++) reportUrl(popups[j].src || '');
  }

  var nativeOpen = window.open;
  window.open = function (url) {
    try { reportUrl(String(url || '')); } catch (e) {}
    return nativeOpen ? nativeOpen.apply(window, arguments) : null;
  };

  /* 4. 主循环 ---------------------------------------------------------- */
  var clicks = 0;
  var timer = setInterval(function () {
    try {
      goToBot();
      scanFrames();
      var elapsed = (Date.now() - started) / 1000;
      if (elapsed > 40) {
        clearInterval(timer);
        return;
      }
      // 进入聊天后每 2 秒尝试点一次，最多 8 次
      if (location.hash.indexOf('@') >= 0 && clicks < 8) {
        if (openApp()) clicks++;
      }
    } catch (e) {}
  }, 2000);

  post('progress', '正在连接 Telegram…');
})();
