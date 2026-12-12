/* ExViewer · Telegram 网页版观察器（只在 web.telegram.org 里生效）
 *
 * 对应 Android 版的 maybeOpenBot() + watchIframes()：
 *   1. 登录完停在会话列表时，自动跳到目标 bot 的聊天（只跳一次）
 *   2. 盯住 mini app 弹出的 iframe，把真实地址抓下来交给原生（原生会记住它）
 *
 * botUser 由原生拼进脚本；为空时不跳转。
 */
(function () {
  if (window.__EXV_TG_WATCH__) return;
  window.__EXV_TG_WATCH__ = true;

  var botUser = window.__EXV_BOTUSER__ || '';

  function bridge() {
    return window.ExViewerBridge || null;
  }

  /* ---------------------------------------------------------- 1. 跳到 bot */
  if (botUser) {
    var ticks = 0;
    var timer = setInterval(function () {
      if (++ticks > 40) {
        clearInterval(timer);
        return;
      }
      try {
        if (location.hash.indexOf('@') >= 0) {
          clearInterval(timer);
          return;
        }
        if (document.querySelector('.chatlist-chat,.chat-item')) {
          clearInterval(timer);
          location.href = 'https://web.telegram.org/k/#@' + botUser;
        }
      } catch (e) {}
    }, 1500);
  }

  /* ------------------------------------------------- 2. 抓 mini app 地址 */
  setInterval(function () {
    try {
      var frames = document.querySelectorAll('iframe');
      for (var i = 0; i < frames.length; i++) {
        var src = frames[i].src || '';
        if (src.indexOf('http') !== 0) continue;
        if (src.indexOf('web.telegram.org') >= 0) continue;
        if (src.indexOf('telegram.org') >= 0) continue;
        var br = bridge();
        if (br && br.gotUrl) br.gotUrl(src);
      }
    } catch (e) {}
  }, 2000);
})();
