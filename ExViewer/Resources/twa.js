/* ExViewer · Telegram WebApp 兼容层
 * 在页面任何脚本之前执行，让 mini app 以为自己跑在 Telegram 客户端里。
 */
(function () {
  if (window.__EXV_SHIM__) return;
  window.__EXV_SHIM__ = true;

  var CFG = window.__EXV_CONFIG__ || {};
  var BR = window.ExViewerBridge || null;

  function call(name) {
    var args = Array.prototype.slice.call(arguments, 1);
    try {
      if (BR && typeof BR[name] === 'function') return BR[name].apply(BR, args);
    } catch (e) {}
    return null;
  }

  function parseInitData(s) {
    var out = {};
    if (!s) return out;
    try {
      s.split('&').forEach(function (kv) {
        var i = kv.indexOf('=');
        if (i < 0) return;
        var k = decodeURIComponent(kv.slice(0, i).replace(/\+/g, ' '));
        var v = decodeURIComponent(kv.slice(i + 1).replace(/\+/g, ' '));
        try { out[k] = JSON.parse(v); } catch (e) { out[k] = v; }
      });
    } catch (e) {}
    return out;
  }

  // Telegram 客户端把启动参数放在 URL 的 hash（或 query）里
  var urlParams = (function () {
    var out = {};
    function eat(str) {
      if (!str) return;
      str.replace(/^[?#]/, '').split('&').forEach(function (kv) {
        if (!kv) return;
        var i = kv.indexOf('=');
        if (i < 0) return;
        try {
          out[decodeURIComponent(kv.slice(0, i))] = decodeURIComponent(kv.slice(i + 1).replace(/\+/g, ' '));
        } catch (e) {}
      });
    }
    eat(location.search);
    eat(location.hash);
    return out;
  })();

  var initData = CFG.initData || urlParams.tgWebAppData || (call('initData') || '');
  var unsafe = parseInitData(initData);
  if (!unsafe.start_param) {
    var sp = urlParams.tgWebAppStartParam || urlParams.startapp;
    if (sp) unsafe.start_param = sp;
  }
  if (!unsafe.user && CFG.user) unsafe.user = CFG.user;
  if (!unsafe.user && CFG.initDataUnsafe && CFG.initDataUnsafe.user) unsafe.user = CFG.initDataUnsafe.user;

  // ---------------------------------------------------------------- theme
  var mql = window.matchMedia ? window.matchMedia('(prefers-color-scheme: dark)') : null;
  var isDark = !!(mql && mql.matches);

  function themeFor(dark) {
    return dark ? {
      bg_color: '#17212b', secondary_bg_color: '#232e3c', text_color: '#f5f5f5',
      hint_color: '#708499', link_color: '#62bcf9', button_color: '#5288c1',
      button_text_color: '#ffffff', header_bg_color: '#17212b', accent_text_color: '#6ab2f2',
      section_bg_color: '#17212b', section_header_text_color: '#6ab2f2',
      section_separator_color: '#101418', bottom_bar_bg_color: '#232e3c',
      subtitle_text_color: '#708499', destructive_text_color: '#ec3942'
    } : {
      bg_color: '#ffffff', secondary_bg_color: '#f1f1f1', text_color: '#000000',
      hint_color: '#999999', link_color: '#168acd', button_color: '#40a7e3',
      button_text_color: '#ffffff', header_bg_color: '#ffffff', accent_text_color: '#168acd',
      section_bg_color: '#ffffff', section_header_text_color: '#168acd',
      section_separator_color: '#e7e7e7', bottom_bar_bg_color: '#f4f4f5',
      subtitle_text_color: '#999999', destructive_text_color: '#d14e4e'
    };
  }

  var themeParams = themeFor(isDark);
  if (urlParams.tgWebAppThemeParams) {
    try {
      var parsedTheme = JSON.parse(urlParams.tgWebAppThemeParams);
      if (parsedTheme && parsedTheme.bg_color) {
        var mergedTheme = {}, kk;
        for (kk in themeParams) mergedTheme[kk] = themeParams[kk];
        for (kk in parsedTheme) mergedTheme[kk] = parsedTheme[kk];
        if (!mergedTheme.bottom_bar_bg_color) {
          mergedTheme.bottom_bar_bg_color = mergedTheme.secondary_bg_color || '#f4f4f5';
        }
        if (!mergedTheme.section_separator_color) {
          mergedTheme.section_separator_color = isDark ? '#101418' : '#e7e7e7';
        }
        themeParams = mergedTheme;
        // 让页面的 SDK 从 URL 初始化时也拿到完整主题
        try {
          if (location.hash && location.hash.indexOf('tgWebAppData') >= 0) {
            var enc = encodeURIComponent(JSON.stringify(mergedTheme));
            var h = location.hash.slice(1).replace(/(^|&)tgWebAppThemeParams=[^&]*/, function (m0, p1) {
              return p1 + 'tgWebAppThemeParams=' + enc;
            });
            if (h.indexOf('tgWebAppThemeParams=') < 0) h += '&tgWebAppThemeParams=' + enc;
            history.replaceState(null, '', location.pathname + location.search + '#' + h);
            urlParams.tgWebAppThemeParams = JSON.stringify(mergedTheme);
          }
        } catch (e) {}
      }
    } catch (e) {}
  }

  // ---------------------------------------------------------------- events
  var listeners = {};
  function onEvent(type, cb) {
    if (typeof cb !== 'function') return;
    (listeners[type] = listeners[type] || []).push(cb);
  }
  function offEvent(type, cb) {
    var a = listeners[type];
    if (!a) return;
    if (!cb) { listeners[type] = []; return; }
    var i = a.indexOf(cb);
    if (i >= 0) a.splice(i, 1);
  }
  function emit(type, payload) {
    var a = listeners[type];
    if (!a) return;
    a.slice().forEach(function (cb) {
      try { cb(payload); } catch (e) {}
    });
  }

  // ------------------------------------------------------- telegram webview
  var version = urlParams.tgWebAppVersion || '7.10';
  function versionAtLeast(v) {
    try {
      var a = String(version).split('.').map(Number);
      var b = String(v).split('.').map(Number);
      for (var i = 0; i < Math.max(a.length, b.length); i++) {
        var x = a[i] || 0, y = b[i] || 0;
        if (x > y) return true;
        if (x < y) return false;
      }
      return true;
    } catch (e) { return true; }
  }

  function postEvent(eventType, eventData) {
    call('postEvent', String(eventType), eventData == null ? '' : String(eventData));
  }

  window.TelegramWebviewProxy = window.TelegramWebviewProxy || {
    postEvent: function (type, data) { postEvent(type, data); }
  };

  var Telegram = window.Telegram = window.Telegram || {};
  Telegram.WebView = {
    initParams: { tgWebAppPlatform: 'android', tgWebAppVersion: '7.10', tgWebAppThemeParams: themeParams },
    postEvent: postEvent,
    receiveEvent: function () {}
  };

  // -------------------------------------------------------------- back btn
  var backHandlers = [];
  function runBack() {
    if (!backHandlers.length) return false;
    try {
      backHandlers.slice().reverse().forEach(function (cb) { cb(); });
    } catch (e) {}
    return true;
  }
  window.__exv_back = runBack;

  // ------------------------------------------------------------ main button
  var MB = {
    _text: '', _visible: false, _enabled: true, _loading: false, _handlers: [],
    _color: null, _textColor: null, _haptic: false, _params: {}
  };
  var mbEl = null, mbBtn = null;

  function mbSync() {
    if (!MB._visible) {
      if (mbEl && mbEl.parentNode) mbEl.parentNode.removeChild(mbEl);
      return;
    }
    if (!mbEl) {
      mbEl = document.createElement('div');
      mbEl.setAttribute('data-exv-main-button', '');
      mbEl.style.cssText = 'position:fixed;left:0;right:0;bottom:0;z-index:2147483001;' +
        'padding:8px 12px calc(8px + env(safe-area-inset-bottom,0px));' +
        'background:transparent;pointer-events:none;';
      mbBtn = document.createElement('button');
      mbBtn.style.cssText = 'pointer-events:auto;display:block;width:100%;height:48px;border:0;' +
        'border-radius:10px;font:600 16px/48px -apple-system,Roboto,"Segoe UI",sans-serif;' +
        'color:#fff;background:#40a7e3;box-shadow:0 6px 18px rgba(0,0,0,.16);';
      mbBtn.addEventListener('click', function () {
        MB._handlers.slice().forEach(function (cb) { try { cb(); } catch (e) {} });
      });
      mbEl.appendChild(mbBtn);
    }
    mbBtn.textContent = MB._loading ? '…' : MB._text;
    mbBtn.style.background = MB._color || themeParams.button_color;
    mbBtn.style.color = MB._textColor || themeParams.button_text_color;
    mbBtn.style.opacity = MB._enabled && !MB._loading ? '1' : '.6';
    mbBtn.disabled = !MB._enabled || MB._loading;
    if (!mbEl.parentNode) (document.body || document.documentElement).appendChild(mbEl);
  }

  function makeButton(target, isMain) {
    return {
      setText: function (t) { target._text = t == null ? '' : String(t); if (isMain) mbSync(); return this; },
      onClick: function (cb) { if (typeof cb === 'function') target._handlers.push(cb); return this; },
      offClick: function (cb) {
        var i = target._handlers.indexOf(cb);
        if (i >= 0) target._handlers.splice(i, 1);
        return this;
      },
      show: function () { target._visible = true; if (isMain) mbSync(); return this; },
      hide: function () { target._visible = false; if (isMain) mbSync(); return this; },
      enable: function () { target._enabled = true; if (isMain) mbSync(); return this; },
      disable: function () { target._enabled = false; if (isMain) mbSync(); return this; },
      showProgress: function (leaveActive) {
        target._loading = true; target._enabled = !leaveActive; if (isMain) mbSync(); return this;
      },
      hideProgress: function () { target._loading = false; target._enabled = true; if (isMain) mbSync(); return this; },
      setParams: function (p) {
        p = p || {};
        if (p.text != null) target._text = p.text;
        if (p.color) target._color = p.color;
        if (p.text_color) target._textColor = p.text_color;
        if (p.is_active != null) target._enabled = !!p.is_active;
        if (p.is_visible != null) target._visible = !!p.is_visible;
        if (isMain) mbSync();
        return this;
      },
      setBackgroundColor: function (c) { target._color = c; if (isMain) mbSync(); return this; },
      setTextColor: function (c) { target._textColor = c; if (isMain) mbSync(); return this; },
      get text() { return target._text; },
      get isVisible() { return target._visible; },
      get isActive() { return target._enabled; },
      get isProgressVisible() { return target._loading; }
    };
  }

  // ---------------------------------------------------------------- popup
  function showPopup(params) {
    params = params || {};
    return new Promise(function (resolve) {
      var mask = document.createElement('div');
      mask.style.cssText = 'position:fixed;inset:0;z-index:2147483002;background:rgba(0,0,0,.45);' +
        'display:flex;align-items:center;justify-content:center;padding:24px;';
      var box = document.createElement('div');
      box.style.cssText = 'width:100%;max-width:320px;border-radius:14px;padding:20px 18px;' +
        'background:' + themeParams.bg_color + ';color:' + themeParams.text_color + ';' +
        'font:14px/1.45 -apple-system,Roboto,"Segoe UI",sans-serif;';
      var msg = document.createElement('div');
      msg.textContent = params.message || '';
      msg.style.cssText = 'white-space:pre-wrap;text-align:center;margin-bottom:14px;';
      box.appendChild(msg);
      var row = document.createElement('div');
      row.style.cssText = 'display:flex;gap:8px;';
      (params.buttons || [{ id: 'ok', type: 'default', text: 'OK' }]).forEach(function (b) {
        var btn = document.createElement('button');
        btn.textContent = b.text || 'OK';
        btn.style.cssText = 'flex:1;height:40px;border:0;border-radius:9px;font:600 14px sans-serif;' +
          'background:' + (b.type === 'destructive' ? '#ec3942' : themeParams.button_color) + ';color:#fff;';
        btn.addEventListener('click', function () {
          document.body.removeChild(mask);
          resolve(b.id);
        });
        row.appendChild(btn);
      });
      box.appendChild(row);
      mask.appendChild(box);
      (document.body || document.documentElement).appendChild(mask);
    });
  }

  // ---------------------------------------------------------- cloud storage
  var CS_PREFIX = '__exv_cs__';
  function csKey(k) { return CS_PREFIX + k; }
  var CloudStorage = {
    setItem: function (k, v, cb) {
      try { localStorage.setItem(csKey(k), v); } catch (e) {}
      if (cb) cb(null, true);
    },
    getItem: function (k, cb) {
      var v = null;
      try { v = localStorage.getItem(csKey(k)); } catch (e) {}
      if (cb) cb(null, v);
    },
    getItems: function (keys, cb) {
      var out = {};
      (keys || []).forEach(function (k) {
        try { out[k] = localStorage.getItem(csKey(k)); } catch (e) {}
      });
      if (cb) cb(null, out);
    },
    removeItem: function (k, cb) {
      try { localStorage.removeItem(csKey(k)); } catch (e) {}
      if (cb) cb(null, true);
    },
    removeItems: function (keys, cb) {
      (keys || []).forEach(function (k) {
        try { localStorage.removeItem(csKey(k)); } catch (e) {}
      });
      if (cb) cb(null, true);
    },
    getKeys: function (cb) {
      var out = [];
      try {
        for (var i = 0; i < localStorage.length; i++) {
          var k = localStorage.key(i);
          if (k && k.indexOf(CS_PREFIX) === 0) out.push(k.slice(CS_PREFIX.length));
        }
      } catch (e) {}
      if (cb) cb(null, out);
    }
  };

  // ------------------------------------------------------------- viewport
  function vh() { return window.innerHeight || document.documentElement.clientHeight || 0; }
  var viewportHeight = vh();

  var Wa = {
    initData: initData,
    initDataUnsafe: unsafe,
    version: version,
    platform: urlParams.tgWebAppPlatform || 'android',
    colorScheme: isDark ? 'dark' : 'light',
    themeParams: themeParams,
    isExpanded: true,
    viewportHeight: viewportHeight,
    viewportStableHeight: viewportHeight,
    headerColor: themeParams.header_bg_color,
    backgroundColor: themeParams.bg_color,
    isClosingConfirmationEnabled: false,
    isVerticalSwipesEnabled: true,
    isFullscreen: false,

    ready: function () { postEvent('web_app_ready'); setBg(); rb(); },
    expand: function () {
      Wa.isExpanded = true;
      postEvent('web_app_expand');
      hideScrollChrome();
      window.scrollTo(0, window.scrollY);
    },
    close: function () { call('close'); },
    sendData: function (data) { postEvent('web_app_data_send', typeof data === 'string' ? data : JSON.stringify(data)); },
    enableClosingConfirmation: function () { Wa.isClosingConfirmationEnabled = true; },
    disableClosingConfirmation: function () { Wa.isClosingConfirmationEnabled = false; },
    enableVerticalSwipes: function () { Wa.isVerticalSwipesEnabled = true; },
    disableVerticalSwipes: function () { Wa.isVerticalSwipesEnabled = false; },
    isVersionAtLeast: versionAtLeast,
    onEvent: onEvent,
    offEvent: offEvent,

    openLink: function (url, opts) {
      if (!url) return;
      if (opts && opts.try_instant_view) { /* 忽略 */ }
      call('openLink', String(url));
    },
    openTelegramLink: function (url) {
      if (!url) return;
      var u = String(url);
      if (u.indexOf('http') !== 0) u = 'https://' + u.replace(/^\/+/, '');
      call('openTelegram', u);
    },
    openInvoice: function (url, cb) { if (cb) cb('unsupported'); },
    shareToStory: function () {},
    requestContact: function (cb) { if (cb) cb(false, null); },
    readTextFromClipboard: function (cb) {
      var done = false;
      function fin(t) { if (done) return; done = true; if (cb) cb(t); }
      try {
        if (navigator.clipboard && navigator.clipboard.readText) {
          navigator.clipboard.readText().then(fin).catch(function () { fin(null); });
          setTimeout(function () { fin(null); }, 1200);
          return;
        }
      } catch (e) {}
      fin(null);
    },
    showPopup: showPopup,
    showAlert: function (msg, cb) {
      try { alert(msg); } catch (e) {}
      if (cb) cb();
    },
    showConfirm: function (msg, cb) {
      var ok = false;
      try { ok = confirm(msg); } catch (e) {}
      if (cb) cb(ok);
    },
    showScanQrPopup: function (params, cb) { if (cb) { /* 不支持 */ } },
    closeScanQrPopup: function () {},
    setHeaderColor: function (c) { Wa.headerColor = c; postEvent('web_app_set_header_color', c); },
    setBackgroundColor: function (c) { Wa.backgroundColor = c; setBg(c); },
    setBottomBarColor: function (c) { Wa.bottomBarColor = c; setBg(c); },
    switchInlineQuery: function () {},
    CloudStorage: CloudStorage,
    HapticFeedback: {
      impactOccurred: function (s) { call('vibrate', s || 'light'); },
      notificationOccurred: function (t) { call('vibrate', t || 'success'); },
      selectionChanged: function () { call('vibrate', 'light'); }
    },
    BackButton: {
      isVisible: false,
      show: function () { this.isVisible = true; },
      hide: function () { this.isVisible = false; backHandlers.length = 0; },
      onClick: function (cb) { if (typeof cb === 'function') backHandlers.push(cb); },
      offClick: function (cb) {
        var i = backHandlers.indexOf(cb);
        if (i >= 0) backHandlers.splice(i, 1);
      }
    },
    SettingsButton: {
      isVisible: false,
      show: function () { this.isVisible = true; },
      hide: function () { this.isVisible = false; },
      onClick: function () {},
      offClick: function () {}
    },
    MainButton: makeButton(MB, true),
    SecondaryButton: makeButton({ _text: '', _visible: false, _enabled: true, _loading: false, _handlers: [] }, false),
    BiometricManager: {
      isInited: true,
      isBiometricAvailable: false,
      biometricType: 'unknown',
      isAccessRequested: false,
      isAccessGranted: false,
      isBiometricTokenSaved: false,
      deviceId: '',
      init: function (cb) { if (cb) cb(); },
      requestAccess: function (p, cb) { if (cb) cb(false); },
      authenticate: function (p, cb) { if (cb) cb(false); },
      updateBiometricToken: function (t, cb) { if (cb) cb(false); },
      openSettings: function () {}
    },
    LocationManager: {
      isInited: true,
      isLocationAvailable: false,
      isAccessRequested: false,
      isAccessGranted: false,
      init: function (cb) { if (cb) cb(); },
      getLocation: function (cb) { if (cb) cb(null); },
      openSettings: function () {}
    },
    Accelerometer: {
      isStarted: false,
      x: 0, y: 0, z: 0,
      start: function () {},
      stop: function () {}
    },
    DeviceStorage: {
      setItem: function (k, v, cb) { CloudStorage.setItem(k, v, cb); },
      getItem: function (k, cb) { CloudStorage.getItem(k, cb); },
      removeItem: function (k, cb) { CloudStorage.removeItem(k, cb); },
      clear: function (cb) { if (cb) cb(null, true); }
    },
    SecureStorage: {
      setItem: function (k, v, cb) { if (cb) cb('unsupported'); },
      getItem: function (k, cb) { if (cb) cb('unsupported', null); },
      removeItem: function (k, cb) { if (cb) cb('unsupported'); },
      clear: function (cb) { if (cb) cb('unsupported'); },
      restoreItem: function (k, cb) { if (cb) cb('unsupported', null); }
    },
    HomeScreen: {
      isAddedToHomeScreen: !!CFG.onHomeScreen,
      checkHomeScreenStatus: function (cb) { if (cb) cb('unknown'); },
      addToHomeScreen: function () {}
    },
    isOrientationLocked: false,
    lockOrientation: function () {},
    unlockOrientation: function () {}
  };

  function rb() {
    try {
      if (document.body) document.body.style.overflow = '';
    } catch (e) {}
  }
  function hideScrollChrome() {
    try {
      document.documentElement.style.overscrollBehavior = 'none';
    } catch (e) {}
  }
  function setBg(color) {
    try {
      var m = document.querySelector('meta[name="theme-color"]');
      if (!m) {
        m = document.createElement('meta');
        m.setAttribute('name', 'theme-color');
        (document.head || document.documentElement).appendChild(m);
      }
      m.setAttribute('content', color || Wa.backgroundColor);
    } catch (e) {}
  }

  // viewport / theme 变化通知页面
  function syncViewport() {
    var h = vh();
    if (Math.abs(h - viewportHeight) < 1) return;
    viewportHeight = h;
    Wa.viewportHeight = h;
    Wa.viewportStableHeight = h;
    emit('viewportChanged', { isStateStable: true, height: h });
  }
  window.addEventListener('resize', syncViewport);
  if (mql && mql.addEventListener) {
    mql.addEventListener('change', function (e) {
      isDark = !!e.matches;
      Wa.colorScheme = isDark ? 'dark' : 'light';
      themeParams = themeFor(isDark);
      Wa.themeParams = themeParams;
      setBg();
      emit('themeChanged', null);
    });
  }

  // 外链：target=_blank 与 window.open 一律交给系统浏览器
  var nativeOpen = window.open;
  window.open = function (url) {
    if (url && /^https?:/i.test(String(url))) {
      call('openLink', String(url));
      return null;
    }
    return nativeOpen ? nativeOpen.apply(window, arguments) : null;
  };

  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[target="_blank"]') : null;
    if (!a) return;
    var href = a.getAttribute('href');
    if (!href) return;
    if (/^https?:/i.test(href) || href.indexOf('/') !== 0) {
      e.preventDefault();
      call('openLink', a.href);
    }
  }, true);

  function fireEnv() {
    var T = window.Telegram, W = T && T.WebView;
    if (!W || typeof W.receiveEvent !== 'function') return;
    try {
      W.receiveEvent('theme_changed', { theme_params: themeParams });
      W.receiveEvent('viewport_changed', {
        height: window.innerHeight, width: window.innerWidth,
        is_state_stable: true, is_expanded: true
      });
      W.receiveEvent('safe_area_changed', { top: 0, bottom: 0, left: 0, right: 0 });
      W.receiveEvent('content_safe_area_changed', { top: 0, bottom: 0, left: 0, right: 0 });
    } catch (e) {}
  }
  var envTicks = 0;
  var envTimer = setInterval(function () {
    fireEnv();
    if (++envTicks > 40) clearInterval(envTimer);
  }, 500);
  window.addEventListener('load', fireEnv);
  document.addEventListener('DOMContentLoaded', fireEnv);

  setBg();
  Telegram.WebApp = Wa;
})();
