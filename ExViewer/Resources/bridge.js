/* ExViewer · iOS 原生桥
 *
 * 对应 Android 版的 @JavascriptInterface Bridge：
 *   openLink / openTelegram / close / toast / copy / vibrate /
 *   initData / appName / gotUrl / postEvent
 *
 * 同步能力（initData、appName）无法走消息通道，改由原生预注入的常量提供：
 *   window.__EXV_INITDATA__ / window.__EXV_APPNAME__
 *
 * twa.js 在它的第一行读 window.ExViewerBridge，所以本文件必须比 twa.js 先执行。
 */
(function () {
  if (window.__EXV_IOS_BRIDGE__) return;
  window.__EXV_IOS_BRIDGE__ = true;

  function handler() {
    try {
      var w = window.webkit;
      return (w && w.messageHandlers && w.messageHandlers.exv) || null;
    } catch (e) {
      return null;
    }
  }

  function post(fn, args) {
    var h = handler();
    if (!h) return;
    try {
      h.postMessage({ fn: fn, args: args || [] });
    } catch (e) {}
  }

  window.ExViewerBridge = {
    openLink: function (u) {
      if (u) post('openLink', [String(u)]);
    },
    openTelegram: function (u) {
      if (u) post('openTelegram', [String(u)]);
    },
    close: function () {
      post('close', []);
    },
    toast: function (t) {
      post('toast', [String(t == null ? '' : t)]);
    },
    copy: function (t) {
      if (t != null) post('copy', [String(t)]);
    },
    vibrate: function (k) {
      post('vibrate', [String(k == null ? 'light' : k)]);
    },
    initData: function () {
      return window.__EXV_INITDATA__ || '';
    },
    appName: function () {
      return window.__EXV_APPNAME__ || 'ExViewer';
    },
    gotUrl: function (u) {
      if (u) post('gotUrl', [String(u)]);
    },
    postEvent: function (t, d) {
      if (t) post('postEvent', [String(t), d == null ? '' : String(d)]);
    }
  };

  /* ---------------------------------------------------------------- 401/403
   * WKWebView 的 WKNavigationResponse 只看得到导航请求，看不到 XHR/fetch 的状态码。
   * Android 版靠 shouldInterceptRequest 拿到所有请求的响应码；iOS 没有等价物，
   * 所以在这里包一层 fetch / XMLHttpRequest，只把 /api/ 的 401、403 报给原生，
   * 由原生决定是否弹「登录信息过期」。其余状态码一律不管，避免误报。
   */
  function reportStatus(url, status) {
    if (status !== 401 && status !== 403) return;
    if (!url || String(url).indexOf('/api/') < 0) return;
    post('httpError', [String(url), Number(status)]);
  }

  try {
    var nativeFetch = window.fetch;
    if (typeof nativeFetch === 'function') {
      window.fetch = function (input, init) {
        var url = typeof input === 'string' ? input : (input && input.url) || '';
        var p = nativeFetch.apply(this, arguments);
        try {
          return p.then(function (res) {
            try { reportStatus(url, res.status); } catch (e) {}
            return res;
          });
        } catch (e) {
          return p;
        }
      };
    }
  } catch (e) {}

  try {
    var nativeOpen = XMLHttpRequest.prototype.open;
    XMLHttpRequest.prototype.open = function (method, url) {
      var self = this;
      var u = String(url);
      try {
        self.addEventListener('loadend', function () {
          try { reportStatus(u, self.status); } catch (e) {}
        });
      } catch (e) {}
      return nativeOpen.apply(self, arguments);
    };
  } catch (e) {}
})();
