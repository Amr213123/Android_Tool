(function () {
  'use strict';

  var $ = function (s) { return document.querySelector(s); };
  var $$ = function (s) { return Array.prototype.slice.call(document.querySelectorAll(s)); };

  var S = {
    tab: 'apps',
    status: null,
    apps: [],
    appMap: {},
    counts: {},
    launcher: null,
    scan: {},          // pkg -> {hits, last}
    scanOrder: [],
    scanning: false,
    scanEndsAt: 0,
    scanTimer: null,
    scanTicker: null,
    previewTimer: null,
    selection: {},
    filter: 'all',
    search: '',
    log: [],
    busy: false,
    suspects: [],
    limits: [],
    aiSettings: null,
    aiResults: {},
    aiRunning: false,
    xferDevices: [],
    xferFrom: '',
    xferTo: '',
    xferSel: {},
    xferScan: null,
    xferRunning: false,
    xferTimer: null,
    xferScanning: false,
    knox: [],
    knoxAuto: false,
    batchPaths: [],
    xferScanTimer: null,
    xferBound: false,
    diag: null,
    diagPhase: 'before',
    diagBusy: false,
    bkList: [],
    bkSel: 0,
    bkBusy: false,
    desk: null,
    deskApps: [],
    deskStats: null,
    deskTimer: null,
    fmPath: '/sdcard',
    fmParent: '/',
    fmItems: []
  };

  var TAB_TITLES = {
    apps: 'التطبيقات وAPK',
    scan: 'فحص الإعلانات',
    ai: 'فحص AI',
    files: 'الملفات والاسترجاع',
    transfer: 'نقل البيانات بين جهازين',
    diag: 'فحص الجهاز — قبل وبعد الصيانة',
    backup: 'النسخ الاحتياطي والاستعادة',
    desk: 'وضع الديسكتوب',
    tools: 'أدوات'
  };

  // ------------------------------------------------------------------ helpers
  function esc(v) {
    if (v === null || v === undefined) return '';
    return String(v).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  }
  function arr(v) { return Array.isArray(v) ? v : (v === null || v === undefined ? [] : [v]); }
  function pad(n) { return n < 10 ? '0' + n : '' + n; }

  function toast(msg, kind) {
    var wrap = $('#toastWrap');
    var el = document.createElement('div');
    el.className = 'toast ' + (kind || '');
    el.textContent = msg;
    wrap.appendChild(el);
    setTimeout(function () {
      el.style.opacity = '0';
      el.style.transition = 'opacity .35s';
      setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 400);
    }, kind === 'err' ? 7000 : 3800);
  }

  async function api(path, body) {
    var opt = { headers: {} };
    if (body !== undefined) {
      opt.method = 'POST';
      opt.headers['Content-Type'] = 'application/json';
      opt.headers['X-AndroidDoctor'] = '1';
      opt.body = JSON.stringify(body);
    }
    var res = await fetch(path, opt);
    var ct = res.headers.get('content-type') || '';
    if (ct.indexOf('json') === -1) throw new Error('رد غير متوقع من الخادم (HTTP ' + res.status + ')');
    var data = await res.json();
    if (!res.ok || data.ok === false) throw new Error(data.error || ('فشل الطلب: ' + res.status));
    return data;
  }

  async function apiRaw(path, body) {
    var opt = { headers: {} };
    if (body !== undefined) {
      opt.method = 'POST';
      opt.headers['Content-Type'] = 'application/json';
      opt.headers['X-AndroidDoctor'] = '1';
      opt.body = JSON.stringify(body);
    }
    var res = await fetch(path, opt);
    var ct = res.headers.get('content-type') || '';
    if (ct.indexOf('json') === -1) throw new Error('رد غير متوقع من الخادم (HTTP ' + res.status + ')');
    return await res.json();
  }

  function busy(on) {
    S.busy = !!on;
    $$('.act').forEach(function (b) { if (b.dataset.keep !== '1') b.disabled = S.busy; });
  }

  // ------------------------------------------------------------------ modal
  function openModal(opts) {
    $('#modalTitle').textContent = opts.title || '';
    $('#modalBody').innerHTML = opts.html || '';
    var foot = $('#modalFoot');
    foot.innerHTML = '';
    var buttons = opts.buttons || [{ label: 'إغلاق', cls: 'btn' }];
    buttons.forEach(function (b) {
      var el = document.createElement('button');
      el.className = b.cls || 'btn';
      el.textContent = b.label;
      el.onclick = function () {
        if (b.onClick) {
          var r = b.onClick();
          if (r === false) return;
        }
        if (b.close !== false) closeModal();
      };
      foot.appendChild(el);
      if (b.spacerAfter) { var sp = document.createElement('span'); sp.className = 'spacer'; foot.appendChild(sp); }
    });
    $('#modalBackdrop').classList.remove('hidden');
  }
  function closeModal() { $('#modalBackdrop').classList.add('hidden'); }

  function confirmBox(title, html, confirmLabel, onConfirm) {
    openModal({
      title: title,
      html: html,
      buttons: [
        { label: confirmLabel, cls: 'btn danger', onClick: function () { onConfirm(); } },
        { label: 'إلغاء', cls: 'btn' }
      ]
    });
  }

  // ------------------------------------------------------------------ log
  function renderLog() {
    var box = $('#log');
    if (!S.log.length) {
      box.innerHTML = '<div class="empty" style="padding:14px 4px">مفيش عمليات لسه.</div>';
      return;
    }
    var html = '';
    S.log.slice(0, 120).forEach(function (e) {
      var kind = e.kind === 'err' ? 'err' : (e.kind === 'warn' ? 'warn' : 'ok');
      var t = e.ts ? String(e.ts).split(' ').pop() : '';
      html += '<div class="log-row ' + kind + '"><span class="dot"></span>' +
        '<span class="t ltr">' + esc(t) + '</span><span class="m">' + esc(e.text) + '</span></div>';
    });
    box.innerHTML = html;
  }

  async function reloadLog() {
    try {
      var r = await api('/api/log');
      S.log = arr(r.items);
      renderLog();
    } catch (e) { }
  }

  // ------------------------------------------------------------------ status
  function renderStatus() {
    var st = S.status;
    var devDot = $('#devDot'), devText = $('#devText');
    var adbDot = $('#adbDot'), adbText = $('#adbText');
    if (!st) return;
    $('#appVersion').textContent = 'v' + (st.version || '1.0.0');
    if (st.adbFound) {
      adbDot.className = 'dot on';
      adbText.textContent = 'ADB ' + (st.adbVersion || 'جاهز');
    } else {
      adbDot.className = 'dot off';
      adbText.textContent = 'ADB مش موجود';
    }
    var dev = st.device || {};
    if (st.selected) {
      devDot.className = 'dot on';
      var name = dev.model || 'جهاز';
      if (dev.brand && name.toLowerCase().indexOf(String(dev.brand).toLowerCase()) !== 0) name = dev.brand + ' ' + name;
      var extra = '';
      if (dev.android) extra += ' · أندرويد ' + dev.android;
      var caps0 = st.caps || {};
      if (caps0.oemName) extra += ' · ' + caps0.oemName;
      if (caps0.isTablet) extra += ' · تابلت';
      devText.textContent = name + extra;
    } else {
      devDot.className = 'dot off';
      devText.textContent = st.devices && st.devices.length ? 'الجهاز محتاج إذن على الشاشة' : 'مفيش جهاز موصول';
    }
  }

  async function refreshStatus() {
    try {
      S.status = await api('/api/status');
      renderStatus();
    } catch (e) {
      toast('مش قادر أقرأ حالة الأداة: ' + e.message, 'err');
    }
  }

  // ------------------------------------------------------------------ actions per tab
  function actionDefs() {
    var hasDevice = !!(S.status && S.status.selected);
    var selCount = Object.keys(S.selection).length;
    var noSel = selCount === 0;

    if (S.tab === 'apps') {
      return [
        { id: 'refresh', ico: '↻', label: 'تحديث القائمة', onClick: function () { refreshApps(true); } },
        { id: 'selectall', ico: '☑', label: 'تحديد الكل', onClick: function () { selectAllVisible(true); } },
        { id: 'selectnone', ico: '☐', label: 'مسح التحديد', onClick: function () { selectAllVisible(false); } },
        { id: 'freeze', ico: '❄', label: 'تجميد المحدد', disabled: noSel, onClick: function () { bulk('freeze'); } },
        { id: 'unfreeze', ico: '☀', label: 'فك التجميد', disabled: noSel, onClick: function () { bulk('unfreeze'); } },
        { id: 'uninstall', ico: '🗑', label: 'حذف المحدد', cls: 'danger', disabled: noSel, onClick: function () { confirmUninstall(); } },
        { id: 'block', ico: '⛔', label: 'إضافة لقائمة الحظر', disabled: noSel, onClick: function () { addToBlocklist(); } },
        { id: 'installapk', ico: '＋', label: 'تثبيت APK', onClick: function () { installApkDialog(); } },
        { id: 'installxapk', ico: '⧉', label: 'تثبيت XAPK', onClick: function () { installXapk(); } },
        { id: 'pullapk', ico: '⤓', label: 'سحب نسخة APK', disabled: noSel, onClick: function () { pullApk(); } },
        { id: 'inventory', ico: '⤓', label: 'تصدير قائمة الحزم', onClick: function () { exportInventory(); } },
        { id: 'launcher', ico: '⌂', label: 'مراجعة اللانشر', cls: 'primary', onClick: function () { openLauncher(); } }
      ];
    }
    if (S.tab === 'scan') {
      return [
        { id: 'start', ico: '▶', label: S.scanning ? 'الفحص شغال...' : 'ابدأ الفحص', cls: 'primary', disabled: S.scanning || !hasDevice, onClick: function () { startScanDialog(); } },
        { id: 'stop', ico: '■', label: 'وقف الفحص', disabled: !S.scanning, onClick: function () { stopScan(); } },
        { id: 'delete', ico: '🗑', label: 'حذف المحدد', cls: 'danger', disabled: noSel, onClick: function () { confirmUninstall(); } },
        { id: 'freeze', ico: '❄', label: 'تجميد المحدد', disabled: noSel, onClick: function () { bulk('freeze'); } },
        { id: 'unfreeze', ico: '☀', label: 'فك التجميد', disabled: noSel, onClick: function () { bulk('unfreeze'); } },
        { id: 'block', ico: '⛔', label: 'إضافة لقائمة الحظر', disabled: noSel, onClick: function () { addToBlocklist(); } },
        { id: 'capture', ico: '◎', label: 'التقاط الإعلان الآن', cls: 'primary', disabled: !hasDevice, onClick: function () { captureAd(); } },
        { id: 'aiscan', ico: '✦', label: 'فحص AI', onClick: function () { setTab('ai'); } },
        { id: 'launcher', ico: '⌂', label: 'مراجعة اللانشر', onClick: function () { openLauncher(); } },
        { id: 'connect', ico: '⇄', label: 'اتصال وتحديث', onClick: function () { connectDialog(); } },
        { id: 'report', ico: '⎙', label: 'تصدير تقرير', onClick: function () { exportReport(); } }
      ];
    }
    if (S.tab === 'backup') {
      return [
        { id: 'bkrun', ico: '⤓', label: 'ابدأ النسخ', cls: 'primary', disabled: !hasDevice, onClick: function () { runBackup(); } },
        { id: 'bklist', ico: '↻', label: 'تحديث النسخ', onClick: function () { loadBackups(true); } },
        { id: 'bkimp', ico: '⤒', label: 'استيراد نسخة', onClick: function () { importBackup(); } },
        { id: 'bkres', ico: '⟲', label: 'استعادة المختارة', disabled: !S.bkSel, onClick: function () { runRestore(); } },
        { id: 'connect', ico: '⇄', label: 'اتصال وتحديث', onClick: function () { connectDialog(); } }
      ];
    }
    if (S.tab === 'diag') {
      return [
        { id: 'dbefore', ico: '▶', label: S.diagBusy ? 'الفحص شغال...' : 'فحص قبل الصيانة', cls: 'primary', disabled: S.diagBusy || !hasDevice, onClick: function () { runDiag('before'); } },
        { id: 'dafter', ico: '▶', label: 'فحص بعد الصيانة', disabled: S.diagBusy || !hasDevice, onClick: function () { runDiag('after'); } },
        { id: 'drep', ico: '⎙', label: 'تقرير PDF', disabled: !S.diag, onClick: function () { exportDiag(); } },
        { id: 'dnew', ico: '＋', label: 'أمر شغل جديد', onClick: function () { newWorkOrder(); } },
        { id: 'connect', ico: '⇄', label: 'اتصال وتحديث', onClick: function () { connectDialog(); } },
        { id: 'maint', ico: '⌘', label: 'صيانة الهاتف', onClick: function () { maintenanceDialog(); } }
      ];
    }
    if (S.tab === 'desk') {
      return [
        { id: 'mirror', ico: '▣', label: 'شغّل المرآة', cls: 'primary', disabled: !hasDevice, onClick: function () { mirrorAction('start'); } },
        { id: 'mirrorstop', ico: '■', label: 'اقفل المرآة', onClick: function () { mirrorAction('stop'); } },
        { id: 'shot', ico: '◎', label: 'لقطة شاشة', disabled: !hasDevice, onClick: function () { deskToggle('screenshot', 'on'); } },
        { id: 'home', ico: '⌂', label: 'زرار الرئيسية', disabled: !hasDevice, onClick: function () { deskToggle('home', 'on'); } },
        { id: 'back', ico: '←', label: 'زرار الرجوع', disabled: !hasDevice, onClick: function () { deskToggle('back', 'on'); } },
        { id: 'recents', ico: '▤', label: 'التطبيقات المفتوحة', disabled: !hasDevice, onClick: function () { deskToggle('recents', 'on'); } },
        { id: 'dapps', ico: '↻', label: 'تحديث التطبيقات', onClick: function () { deskApps(true); } },
        { id: 'dfiles', ico: '🗂', label: 'تحديث الملفات', onClick: function () { deskFiles(S.fmPath); } },
        { id: 'connect', ico: '⇄', label: 'اتصال وتحديث', onClick: function () { connectDialog(); } }
      ];
    }
    if (S.tab === 'ai') {
      return [
        { id: 'runai', ico: '✦', label: S.aiRunning ? 'الفحص شغال...' : 'ابدأ فحص AI', cls: 'primary', disabled: S.aiRunning || !hasDevice, onClick: function () { runAiScan(); } },
        { id: 'clearai', ico: '⌫', label: 'امسح النتايج', onClick: function () { clearAi(); } },
        { id: 'testai', ico: '⇄', label: 'جرّب الاتصال', onClick: function () { testAi(); } },
        { id: 'launcher', ico: '⌂', label: 'مراجعة اللانشر', onClick: function () { openLauncher(); } },
        { id: 'report', ico: '⎙', label: 'تصدير تقرير', onClick: function () { exportReport(); } }
      ];
    }
    if (S.tab === 'files') {
      return [
        { id: 'refresh', ico: '↻', label: 'تحديث', onClick: function () { loadFilesTab(); } },
        { id: 'restore', ico: '⟲', label: 'استرجاع المحدد', cls: 'primary', disabled: noSel, onClick: function () { restoreSelected(); } },
        { id: 'apk', ico: '⤓', label: 'سحب نسخة APK', disabled: noSel, onClick: function () { pullApk(); } },
        { id: 'report', ico: '⎙', label: 'تصدير تقرير', onClick: function () { exportReport(); } }
      ];
    }
    if (S.tab === 'tools') {
      var hasDev = !!(S.status && S.status.selected);
      return [
        { id: 'tknox', ico: '⛔', label: 'حظر باقات نوكس', cls: 'primary', disabled: !hasDev, onClick: function () { knoxApply('block'); } },
        { id: 'trestore', ico: '⟲', label: 'إرجاع باقات نوكس', disabled: !hasDev, onClick: function () { knoxApply('restore'); } },
        { id: 'ttime', ico: '🕒', label: 'الوقت التلقائي', disabled: !hasDev, onClick: function () { setAutoTime(true); } },
        { id: 'tbatch', ico: '＋', label: 'دفعة APK', disabled: !hasDev, onClick: function () { pickBatch(); } },
        { id: 'tlog', ico: '📋', label: 'تحديث السجل', onClick: function () { loadOplog(); } },
        { id: 'report', ico: '⎙', label: 'تصدير تقرير', onClick: function () { exportReport(); } }
      ];
    }
    var xferReady = !!(S.xferFrom && S.xferTo && S.xferFrom !== S.xferTo);
    return [
      { id: 'xferrefresh', ico: '↻', label: S.xferScanning ? 'بيقرا الأحجام...' : 'افحص الأجهزة', disabled: S.xferScanning, onClick: function () { S.xferScan = null; loadXferTab(); } },
      { id: 'xferstart', ico: '▶', label: S.xferRunning ? 'النقل شغال...' : 'ابدأ النقل', cls: 'primary', disabled: S.xferRunning || !xferReady, onClick: function () { startXfer(); } },
      { id: 'xferstop', ico: '■', label: 'إيقاف النقل', cls: 'danger', disabled: !S.xferRunning, onClick: function () { cancelXfer(); } },
      { id: 'report', ico: '⎙', label: 'تصدير تقرير', onClick: function () { exportReport(); } }
    ];
  }

  function renderActions() {
    var box = $('#actions');
    var defs = actionDefs();
    var html = '';
    defs.forEach(function (d, i) {
      html += '<button class="act ' + (d.cls || '') + '" data-i="' + i + '"' + (d.disabled ? ' disabled' : '') + '>' +
        '<span class="ico">' + (d.ico || '•') + '</span><span>' + esc(d.label) + '</span></button>';
    });
    box.innerHTML = html;
    $$('#actions .act').forEach(function (btn) {
      btn.onclick = function () {
        var d = defs[parseInt(btn.dataset.i, 10)];
        if (d && d.onClick) d.onClick();
      };
    });
    var hint = '';
    if (!S.status || !S.status.adbFound) hint = 'ADB مش موجود. حدد مسار adb.exe من زرار «التفاصيل» تحت، أو حط فولدر platform-tools جوه فولدر الأداة.';
    else if (!S.status.selected) hint = 'وصّل الموبايل بكابل USB، وفعّل «تصحيح USB» من خيارات المطور، وبعدها اضغط «اتصال وتحديث».';
    else hint = 'الجهاز موصول: ' + (S.status.device && S.status.device.model ? S.status.device.model : S.status.selected);
    $('#actionsHint').textContent = hint;
  }

  // ------------------------------------------------------------------ apps data
  async function refreshApps(showToast) {
    if (!S.status || !S.status.selected) {
      if (showToast) toast('مفيش جهاز موصول.', 'warn');
      return;
    }
    busy(true);
    try {
      var r = await api('/api/apps');
      var data = r.data || {};
      S.apps = arr(data.items);
      S.counts = data.counts || {};
      S.suspects = arr(data.suspects);
      S.limits = arr(data.limits);
      renderSuspects();
      renderLimits();
      S.appMap = {};
      S.apps.forEach(function (a) { S.appMap[a.package] = a; });
      if (data.overlayMethod === 'fallback') {
        toast('قائمة النوافذ العائمة اتحسبت بطريقة بطيئة (الجهاز مش بيدعم الأمر السريع).', 'warn');
      }
      renderAppsTable();
      renderScanTable();
      updateCount();
      if (showToast) toast('اتحدثت القائمة: ' + S.apps.length + ' تطبيق.', 'ok');
    } catch (e) {
      toast('فشل تحديث القائمة: ' + e.message, 'err');
    } finally {
      busy(false);
      renderActions();
    }
  }

  function matchesFilter(a) {
    if (S.filter === 'third' && a.isSystem) return false;
    if (S.filter === 'system' && !a.isSystem) return false;
    if (S.filter === 'review' && a.suspicion.level !== 'review') return false;
    if (S.filter === 'disabled' && a.enabled) return false;
    if (S.filter === 'blocked' && !a.blocked) return false;
    if (S.search) {
      var q = S.search.toLowerCase();
      var hay = (a.package + ' ' + (a.label || '')).toLowerCase();
      if (hay.indexOf(q) === -1) return false;
    }
    return true;
  }

  function visibleApps() {
    return S.apps.filter(matchesFilter);
  }

  function suspTag(level, label) {
    var cls = 't-neutral';
    if (level === 'review') cls = 't-bad';
    else if (level === 'watch') cls = 't-warn';
    else if (level === 'low') cls = 't-ok';
    else if (level === 'preinstalled') cls = 't-neutral';
    return '<span class="tag ' + cls + '">' + esc(label) + '</span>';
  }

  function rowHtml(a, opts) {
    opts = opts || {};
    var sel = !!S.selection[a.package];
    var last = opts.lastSeen ? opts.lastSeen : '—';
    var stateTag = a.enabled
      ? '<span class="tag t-ok">شغال</span>'
      : '<span class="tag t-off">مجمّد</span>';
    if (a.blocked) stateTag += ' <span class="tag t-warn">محظور</span>';
    var ev = '';
    if (a.evidence && a.evidence.length) {
      ev = '<ul class="ev-list">';
      a.evidence.slice(0, 2).forEach(function (x) { ev += '<li>' + esc(x) + '</li>'; });
      ev += '</ul>';
      if (a.evidence.length > 2) ev += '<span class="ev-more">+' + (a.evidence.length - 2) + ' دليل — اضغط للتفاصيل</span>';
    } else {
      ev = '<span class="ev-more">مفيش دليل</span>';
    }
    if (a.kb) {
      ev += '<div class="kbline"><span class="kbtag ' + esc(a.kb.tier) + '">' + esc(a.kb.name) + ' — ' + esc(a.kb.tierLabel) + '</span>' +
        (a.kb.confirmed ? '' : ' <span class="kb-unconf">(غير متأكد)</span>') + '</div>';
    }
    var ov = a.overlay ? '<span class="flag-yes">نعم</span>' : '<span class="flag-no">—</span>';
    var a11 = a.accessibility ? '<span class="flag-yes">نعم</span>' : '<span class="flag-no">—</span>';
    return '<tr data-pkg="' + esc(a.package) + '" class="' + (sel ? 'sel' : '') + (a.suspicion.level === 'review' || a.suspicion.level === 'strong' ? ' is-review' : '') + '">' +
      '<td class="c-check"><input type="checkbox" class="rowcheck" data-pkg="' + esc(a.package) + '"' + (sel ? ' checked' : '') + '></td>' +
      '<td><div class="app-name">' + esc(a.label || a.package) + (a.isLauncher ? ' <span class="tag t-neutral">اللانشر</span>' : '') + '</div>' +
      '<div class="app-pkg">' + esc(a.package) + '</div></td>' +
      '<td>' + suspTag(a.suspicion.level, a.suspicion.label) + (a.score ? ' <span class="score-pill ' + scoreClass(a.score) + '">' + esc(a.score) + '</span>' : '') + '</td>' +
      '<td>' + ev + '</td>' +
      '<td class="c-flag">' + ov + '</td>' +
      '<td class="c-flag">' + a11 + '</td>' +
      '<td class="c-time ltr">' + esc(last) + '</td>' +
      '<td>' + stateTag + '</td>' +
      '<td class="c-inst">' + esc(a.installerLabel || '—') + '</td>' +
      '</tr>';
  }

  function bindChecks(tbody) {
    Array.prototype.forEach.call(tbody.querySelectorAll('tr[data-pkg]'), function (tr) {
      tr.onclick = function (e) {
        if (e.target && (e.target.tagName === 'INPUT' || e.target.tagName === 'BUTTON')) return;
        openDossier(tr.dataset.pkg);
      };
    });
    Array.prototype.forEach.call(tbody.querySelectorAll('.rowcheck'), function (cb) {
      cb.onchange = function () {
        if (cb.checked) S.selection[cb.dataset.pkg] = true;
        else delete S.selection[cb.dataset.pkg];
        var tr = cb.closest('tr');
        if (tr) tr.classList.toggle('sel', cb.checked);
        renderActions();
      };
    });
  }

  function renderAppsTable() {
    var body = $('#appsBody');
    var list = visibleApps();
    if (!list.length) {
      body.innerHTML = '';
      $('#rowCount').textContent = '0';
      var wrap = $('#viewApps').querySelector('.table-wrap');
      var old = wrap.querySelector('.empty');
      if (old) old.parentNode.removeChild(old);
      var d = document.createElement('div');
      d.className = 'empty';
      d.textContent = S.apps.length ? 'مفيش نتايج مطابقة للبحث أو الفلتر.' : 'اضغط «تحديث القائمة» بعد ما توصل الموبايل.';
      wrap.appendChild(d);
      return;
    }
    var wrap2 = $('#viewApps').querySelector('.table-wrap');
    var old2 = wrap2.querySelector('.empty');
    if (old2) old2.parentNode.removeChild(old2);
    var html = '';
    list.forEach(function (a) {
      var seen = S.scan[a.package];
      html += rowHtml(a, { lastSeen: seen ? seen.last : '' });
    });
    body.innerHTML = html;
    bindChecks(body);
    updateCount();
  }

  function renderScanTable() {
    var body = $('#scanBody');
    var pkgs = S.scanOrder;
    var rows = [];
    pkgs.forEach(function (p) {
      var a = S.appMap[p];
      if (a) rows.push({ app: a, last: S.scan[p].last });
      else rows.push({ app: { package: p, label: p, isSystem: false, enabled: true, installerLabel: '—', evidence: ['مش موجود في قائمة التطبيقات'], suspicion: { level: 'watch', label: 'غير معروف' }, overlay: false, accessibility: false }, last: S.scan[p].last });
    });
    var rank = { review: 0, watch: 1, low: 2, preinstalled: 3 };
    rows.sort(function (x, y) {
      var rx = rank[x.app.suspicion.level] === undefined ? 4 : rank[x.app.suspicion.level];
      var ry = rank[y.app.suspicion.level] === undefined ? 4 : rank[y.app.suspicion.level];
      if (rx !== ry) return rx - ry;
      return (y.last || '').localeCompare(x.last || '');
    });
    if (!rows.length) {
      body.innerHTML = '';
      $('#scanEmpty').classList.remove('hidden');
      return;
    }
    $('#scanEmpty').classList.add('hidden');
    var html = '';
    rows.forEach(function (r) { html += rowHtml(r.app, { lastSeen: r.last }); });
    body.innerHTML = html;
    bindChecks(body);
  }

  function updateCount() {
    if (S.tab === 'apps') $('#rowCount').textContent = String(visibleApps().length);
    else if (S.tab === 'scan') $('#rowCount').textContent = String(S.scanOrder.length);
    else $('#rowCount').textContent = '';
  }

  function selectAllVisible(on) {
    if (S.tab === 'apps') {
      visibleApps().forEach(function (a) {
        if (on) S.selection[a.package] = true; else delete S.selection[a.package];
      });
      renderAppsTable();
    } else if (S.tab === 'scan') {
      S.scanOrder.forEach(function (p) {
        if (on) S.selection[p] = true; else delete S.selection[p];
      });
      renderScanTable();
    }
    renderActions();
  }

  function selectedList() { return Object.keys(S.selection); }

  // ------------------------------------------------------------------ bulk actions
  async function bulk(action) {
    var pkgs = selectedList();
    if (!pkgs.length) { toast('محددتش أي تطبيق.', 'warn'); return; }
    busy(true);
    try {
      var r = await api('/api/apps/action', { packages: pkgs, action: action });
      var results = arr(r.results);
      var ok = results.filter(function (x) { return x.ok; }).length;
      var bad = results.length - ok;
      var msg = ok + ' نجح';
      if (bad) msg += ' / ' + bad + ' فشل';
      toast(msg, bad ? 'warn' : 'ok');
      var failures = results.filter(function (x) { return !x.ok; });
      if (failures.length) {
        var html = '<ul class="warn-list">';
        failures.forEach(function (f) { html += '<li><span class="ltr">' + esc(f.package) + '</span>: ' + esc(f.message) + '</li>'; });
        html += '</ul>';
        openModal({ title: 'أوامر فشلت', html: '<p>الأوامر دي مرجعتش نجاح:</p>' + html, buttons: [{ label: 'تمام', cls: 'btn' }] });
      }
      S.selection = {};
      await reloadLog();
      await refreshApps(false);
    } catch (e) {
      toast('فشل الأمر: ' + e.message, 'err');
    } finally {
      busy(false);
      renderActions();
    }
  }

  function confirmUninstall() {
    var pkgs = selectedList();
    if (!pkgs.length) { toast('محددتش أي تطبيق.', 'warn'); return; }
    var html = '<div class="note bad">الحذف هنا معناه «حذف للمستخدم الحالي» (pm uninstall --user 0). التطبيق مش بيتمسح من روم الجهاز، وينفع ترجعه من تبويب «الملفات والاسترجاع».</div>';
    html += '<p>هتتشال ' + pkgs.length + ' تطبيق:</p><ul class="warn-list">';
    pkgs.slice(0, 25).forEach(function (p) {
      var a = S.appMap[p];
      html += '<li><strong>' + esc(a ? a.label : p) + '</strong> <span class="ltr">' + esc(p) + '</span></li>';
    });
    if (pkgs.length > 25) html += '<li>و ' + (pkgs.length - 25) + ' كمان</li>';
    html += '</ul>';
    confirmBox('تأكيد الحذف', html, 'احذف ' + pkgs.length + ' تطبيق', function () { bulk('uninstall'); });
  }

  async function addToBlocklist() {
    var pkgs = selectedList();
    if (!pkgs.length) { toast('محددتش أي تطبيق.', 'warn'); return; }
    try {
      await api('/api/blocklist', { packages: pkgs, mode: 'add' });
      toast('اتضافوا لقائمة الحظر: ' + pkgs.length, 'ok');
      await reloadLog();
      await refreshApps(false);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ APK
  function installApkDialog() {
    var html = '<p>اكتب مسار ملف APK على الكمبيوتر، أو اختار ملف من النافذة.</p>' +
      '<div class="field"><label>مسار الملف</label><input type="text" id="apkPath" class="ltr" placeholder="C:\\Users\\me\\Downloads\\app.apk"></div>' +
      '<div class="note">التثبيت بيستخدم <span class="ltr">adb install -r</span>، يعني بيثبت فوق النسخة القديمة لو موجودة.</div>';
    openModal({
      title: 'تثبيت APK',
      html: html,
      buttons: [
        {
          label: 'تثبيت', cls: 'btn primary', close: false, onClick: async function () {
            var p = $('#apkPath').value.trim();
            if (!p) { toast('اكتب المسار الأول.', 'warn'); return false; }
            toast('بيتثبت... ممكن ياخد دقيقة.', '');
            try {
              var r = await api('/api/apk/install', { path: p });
              toast(r.message || 'تم التثبيت.', 'ok');
              closeModal();
              await reloadLog();
              await refreshApps(false);
            } catch (e) { toast('فشل التثبيت: ' + e.message, 'err'); }
          }
        },
        {
          label: 'اختار ملف', cls: 'btn', close: false, onClick: async function () {
            try {
              var r = await api('/api/file/browse', {});
              if (r.path) { $('#apkPath').value = r.path; }
              else toast('مفيش ملف اتحدد. لو النافذة مخفية، دور عليها في شريط المهام.', 'warn');
            } catch (e) { toast('مش قادر أفتح نافذة الملفات: ' + e.message, 'err'); }
          }
        },
        { label: 'إلغاء', cls: 'btn' }
      ]
    });
  }

  async function pullApk() {
    var pkgs = selectedList();
    if (!pkgs.length) { toast('حدد تطبيق واحد على الأقل.', 'warn'); return; }
    busy(true);
    var okCount = 0;
    for (var i = 0; i < pkgs.length; i++) {
      try {
        var r = await api('/api/apk/pull', { package: pkgs[i] });
        if (r.ok) okCount++;
      } catch (e) { }
    }
    busy(false);
    toast('اتسحبت ' + okCount + ' نسخة في فولدر data\\apk.', okCount ? 'ok' : 'warn');
    await reloadLog();
    loadFilesTab();
  }

  // ------------------------------------------------------------------ launcher
  async function openLauncher() {
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    openModal({ title: 'مراجعة اللانشر', html: '<div class="empty">بقرأ بيانات اللانشر من الجهاز...</div>', buttons: [{ label: 'إغلاق', cls: 'btn' }] });
    try {
      var r = await api('/api/launcher');
      S.launcher = r.review;
      renderLauncherModal(r.review, r.device);
    } catch (e) {
      $('#modalBody').innerHTML = '<div class="note bad">فشل قراءة اللانشر: ' + esc(e.message) + '</div>';
    }
  }

  function renderLauncherModal(rev, dev) {
    var v = rev.verdict || {};
    var cls = v.level === 'alert' ? 'bad' : (v.level === 'warn' ? 'warn' : '');
    var html = '';
    html += '<div class="kv">' +
      '<div class="k">الموديل</div><div class="v">' + esc((dev && dev.brand ? dev.brand + ' ' : '') + (dev && dev.model ? dev.model : '—')) + '</div>' +
      '<div class="k">أندرويد</div><div class="v">' + esc(dev && dev.android ? dev.android : '—') + (dev && dev.sdk ? ' (API ' + esc(dev.sdk) + ')' : '') + '</div>' +
      '<div class="k">اللانشر الحالي</div><div class="v">' + (rev.current ? esc(rev.current.label) + ' <span class="ltr">' + esc(rev.current.package) + '</span>' : 'مش قادر أقرأه') + '</div>' +
      '<div class="k">نشاط اللانشر</div><div class="v ltr">' + esc(rev.current ? rev.current.activity : '—') + '</div>' +
      '<div class="k">لانشر النظام</div><div class="v">' + (rev.stock ? esc(rev.stock.label) + ' <span class="ltr">' + esc(rev.stock.package) + '</span>' : 'مش لاقي لانشر نظام') + '</div>' +
      '</div>';
    html += '<div class="note ' + cls + '"><strong>' + esc(v.title) + '</strong><br>' + esc(v.detail) + '</div>';

    if (rev.handlers && rev.handlers.length > 1) {
      html += '<div class="field"><label>التبديل إلى</label><select id="lauPick">';
      rev.handlers.forEach(function (h) {
        var nm = h.label + ' (' + h.package + ')' + (h.isStock ? ' — لانشر النظام' : '') + (h.enabled ? '' : ' — معطّل');
        html += '<option value="' + esc(h.package) + '|' + esc(h.activity) + '"' + (h.isCurrent ? ' selected' : '') + '>' + esc(nm) + '</option>';
      });
      html += '</select></div>';
    }
    if (rev.deviceOwner) {
      html += '<div class="note warn">الجهاز عليه مدير أجهزة (MDM / Device Owner): <span class="ltr">' + esc(rev.deviceOwner) + '</span>. الأوامر دي غالبًا هتُرفض، والحل يكون من إدارة المدرسة أو الشركة.</div>';
    }
    var admins = arr(rev.admins);
    if (admins.length) {
      html += '<h4 style="margin:14px 0 6px;font-size:13px">تطبيقات عندها صلاحية مشرف الجهاز</h4><ul class="warn-list">';
      admins.forEach(function (a) {
        html += '<li><span class="ltr">' + esc(a.component) + '</span> <button class="btn tiny" data-admin="' + esc(a.component) + '">شيل الصلاحية</button></li>';
      });
      html += '</ul>';
      html += '<div class="note">لو الزرار فشل، اقفلها يدوي: الإعدادات > الأمان > تطبيقات إدارة الجهاز.</div>';
    }
    if (rev.handlers && rev.handlers.length) {
      html += '<h4 style="margin:14px 0 6px;font-size:13px">كل اللانشرات المسجلة على الجهاز</h4>';
      html += '<table class="grid"><thead><tr><th>اللانشر</th><th>الحزمة</th><th>الحالة</th><th></th></tr></thead><tbody>';
      rev.handlers.forEach(function (h) {
        html += '<tr><td>' + esc(h.label) + (h.isCurrent ? ' <span class="tag t-ok">الحالي</span>' : '') + '</td>' +
          '<td class="ltr">' + esc(h.package) + '</td>' +
          '<td>' + (h.enabled ? '<span class="tag t-ok">شغال</span>' : '<span class="tag t-off">معطّل</span>') + (h.isStock ? ' <span class="tag t-neutral">نظام</span>' : '') + '</td>' +
          '<td>' + (h.enabled ? '<button class="btn tiny" data-disable="' + esc(h.package) + '">تعطيل</button>' : '<button class="btn tiny" data-enable="' + esc(h.package) + '">تفعيل</button>') + '</td></tr>';
      });
      html += '</tbody></table>';
    }

    var buttons = [];
    if (rev.stock) {
      buttons.push({
        label: 'تبديل إلى لانشر النظام', cls: 'btn primary', close: false, onClick: async function () {
          await setLauncher(rev.stock.package, rev.stock.activity);
        }
      });
    }
    buttons.push({
      label: 'تبديل للمختار', cls: 'btn', close: false, onClick: async function () {
        var el = $('#lauPick');
        if (!el) { toast('مفيش لانشرات تانية على الجهاز.', 'warn'); return; }
        var parts = el.value.split('|');
        await setLauncher(parts[0], parts[1]);
      }
    });
    buttons.push({
      label: 'إعدادات الشاشة الرئيسية', cls: 'btn', close: false, onClick: async function () {
        try {
          await api('/api/launcher/action', { package: rev.current ? rev.current.package : '', action: 'home-settings' });
          toast('اتفتحت إعدادات الشاشة الرئيسية على الموبايل.', 'ok');
        } catch (e) { toast('مش قادر أفتح الإعدادات: ' + e.message, 'err'); }
      }
    });
    buttons.push({ label: 'تحديث الحالة', cls: 'btn', close: false, onClick: function () { openLauncher(); } });
    buttons.push({ label: 'إغلاق', cls: 'btn' });

    openModal({ title: 'مراجعة اللانشر', html: html, buttons: buttons });

    $$('#modalBody [data-admin]').forEach(function (b) {
      b.onclick = async function () {
        try {
          var r = await api('/api/admin/remove', { component: b.dataset.admin });
          toast(r.ok ? 'اتشالت صلاحية المشرف.' : 'فشل: ' + r.message, r.ok ? 'ok' : 'err');
          await reloadLog();
          openLauncher();
        } catch (e) { toast('فشل: ' + e.message, 'err'); }
      };
    });
    $$('#modalBody [data-disable]').forEach(function (b) {
      b.onclick = async function () {
        try {
          await api('/api/launcher/action', { package: b.dataset.disable, action: 'disable' });
          toast('اتعطّل: ' + b.dataset.disable, 'ok');
          await reloadLog();
          openLauncher();
        } catch (e) { toast('فشل التعطيل: ' + e.message, 'err'); }
      };
    });
    $$('#modalBody [data-enable]').forEach(function (b) {
      b.onclick = async function () {
        try {
          await api('/api/launcher/action', { package: b.dataset.enable, action: 'enable' });
          toast('اتفعّل: ' + b.dataset.enable, 'ok');
          await reloadLog();
          openLauncher();
        } catch (e) { toast('فشل التفعيل: ' + e.message, 'err'); }
      };
    });
  }

  async function setLauncher(pkg, act) {
    try {
      var r = await api('/api/launcher/set', { package: pkg, activity: act });
      toast(r.message || 'تم التبديل.', 'ok');
      await reloadLog();
      await refreshStatus();
      openLauncher();
    } catch (e) {
      toast('فشل التبديل: ' + e.message, 'err');
    }
  }

  // ------------------------------------------------------------------ connect
  function connectDialog() {
    var st = S.status || {};
    var devs = arr(st.devices);
    var html = '<p>وصّل الموبايل بكابل USB وفعّل «تصحيح USB» من خيارات المطور. أول مرة الجهاز هيسأل على إذن، وافق عليه.</p>';
    html += '<div class="field"><label>USB</label><div>';
    if (devs.length) {
      devs.forEach(function (d) {
        html += '<div class="list-row" style="margin-bottom:6px"><span class="grow"><span class="ltr">' + esc(d.serial) + '</span> ' +
          '<span class="tag ' + (d.state === 'device' ? 't-ok' : 't-warn') + '">' + esc(d.state) + '</span>' +
          (d.model ? ' ' + esc(d.model) : '') + '</span>' +
          '<button class="btn tiny" data-pick="' + esc(d.serial) + '">استخدمه</button></div>';
      });
    } else {
      html += '<span class="tag t-off">مفيش أجهزة ظاهرة</span>';
    }
    html += '</div></div>';
    html += '<div class="field"><label>واي فاي</label><input type="text" id="wifiAddr" class="ltr" placeholder="192.168.1.5:5555"></div>';
    html += '<div class="note">الاتصال بالواي فاي محتاج الجهاز يكون مفعّل عليه <span class="ltr">adb tcpip 5555</span> الأول من كابل.</div>';
    openModal({
      title: 'اتصال وتحديث',
      html: html,
      buttons: [
        {
          label: 'اتصال بالواي فاي', cls: 'btn', close: false, onClick: async function () {
            var a = $('#wifiAddr').value.trim();
            if (!a) { toast('اكتب العنوان.', 'warn'); return; }
            try {
              var r = await api('/api/device/connect', { address: a });
              toast(r.message || (r.ok ? 'اتصل' : 'فشل'), r.ok ? 'ok' : 'err');
              await refreshStatus();
            } catch (e) { toast('فشل: ' + e.message, 'err'); }
          }
        },
        {
          label: 'تحديث', cls: 'btn primary', close: false, onClick: async function () {
            await refreshStatus();
            toast('اتحدثت الحالة.', 'ok');
            connectDialog();
          }
        },
        { label: 'إغلاق', cls: 'btn' }
      ]
    });
    $$('#modalBody [data-pick]').forEach(function (b) {
      b.onclick = async function () {
        try {
          await api('/api/settings', { selectedSerial: b.dataset.pick });
          await refreshStatus();
          toast('الجهاز المختار: ' + b.dataset.pick, 'ok');
          closeModal();
          refreshApps(false);
        } catch (e) { toast('فشل: ' + e.message, 'err'); }
      };
    });
  }

  // ------------------------------------------------------------------ scan
  function startScanDialog() {
    var html = '<p>الفحص بيراقب التطبيقات اللي بتظهر في مقدمة الشاشة لمدة تختارها. سيب الموبايل على الشاشة اللي فيها الإعلان أو المشكلة.</p>' +
      '<div class="field"><label>مدة الفحص</label><select id="scanDur">' +
      '<option value="60">دقيقة واحدة</option>' +
      '<option value="120" selected>دقيقتين</option>' +
      '<option value="180">3 دقايق</option>' +
      '<option value="300">5 دقايق</option>' +
      '</select></div>' +
      '<div class="note">الفحص بيسجل اللي ظهر في المقدمة، وبيستخدم بيانات التطبيقات (مصدر التثبيت والصلاحيات) كأدلة. ده مؤشر قوي، مش تشخيص قاطع.</div>';
    openModal({
      title: 'ابدأ الفحص',
      html: html,
      buttons: [
        { label: 'ابدأ', cls: 'btn primary', onClick: function () { startScan(parseInt($('#scanDur').value, 10)); } },
        { label: 'إلغاء', cls: 'btn' }
      ]
    });
  }

  function applyScanState(scan) {
    S.scan = {};
    S.scanOrder = [];
    arr(scan && scan.items).forEach(function (it) {
      S.scan[it.package] = { hits: it.hits, last: it.last };
      S.scanOrder.push(it.package);
    });
    renderScanTable();
    updateCount();
  }

  async function startScan(seconds) {
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    try {
      await api('/api/scan/start', { seconds: seconds });
    } catch (e) {
      toast('فشل بدء الفحص: ' + e.message, 'err');
      return;
    }
    S.scanning = true;
    S.scan = {};
    S.scanOrder = [];
    S.scanEndsAt = Date.now() + seconds * 1000;
    renderScanTable();
    renderActions();
    updateScanBar();
    if (!S.apps.length) refreshApps(false);
    scanTick();
    if (S.scanTicker) clearInterval(S.scanTicker);
    S.scanTicker = setInterval(updateScanBar, 1000);
    toast('الفحص بدأ. سيب الموبايل شغال على الإعلان.', 'ok');
  }

  async function scanTick() {
    if (!S.scanning) return;
    try {
      await api('/api/foreground');
      var st = await api('/api/scan/state');
      applyScanState(st.scan);
      if (st.scan && !st.scan.active) { stopScan(true); return; }
    } catch (e) { }
    if (!S.scanning) return;
    if (Date.now() >= S.scanEndsAt) { stopScan(); return; }
    S.scanTimer = setTimeout(scanTick, 1400);
  }

  async function stopScan(fromServer) {
    if (!S.scanning) return;
    S.scanning = false;
    if (S.scanTimer) { clearTimeout(S.scanTimer); S.scanTimer = null; }
    if (S.scanTicker) { clearInterval(S.scanTicker); S.scanTicker = null; }
    if (!fromServer) {
      try { var st = await api('/api/scan/stop'); applyScanState(st.scan); } catch (e) { }
    }
    renderActions();
    updateScanBar();
    toast('الفحص خلص. ' + S.scanOrder.length + ' تطبيق ظهر في المقدمة.', 'ok');
    refreshApps(false);
  }

  function updateScanBar() {
    var st = $('#scanStatus'), tm = $('#scanTimer');
    if (!S.scanning) {
      st.textContent = S.scanOrder.length ? 'الفحص متوقف — النتيجة محفوظة' : 'الفحص متوقف';
      tm.textContent = '';
      return;
    }
    var left = Math.max(0, Math.round((S.scanEndsAt - Date.now()) / 1000));
    st.textContent = 'الفحص شغال';
    tm.textContent = pad(Math.floor(left / 60)) + ':' + pad(left % 60);
  }

  // ------------------------------------------------------------------ preview
  function previewTick() {
    var img = $('#previewImg');
    var empty = $('#previewEmpty');
    var body = img.parentNode;
    img.onload = function () {
      img.classList.add('on');
      body.classList.remove('noimg');
      empty.style.display = 'none';
    };
    img.onerror = function () {
      img.classList.remove('on');
      body.classList.add('noimg');
      empty.style.display = 'block';
      empty.innerHTML = '<strong>الشاشة مش متاحة</strong><br>الجهاز رفض أو مش بيرد على أمر أخذ اللقطة (screencap). اتأكد إن الموبايل موصول ومفتوح ومش مقفول، وإن ADB شغال. باقي الأداة بتشتغل عادي من غير المعاينة.';
    };
    img.src = '/api/screen?t=' + Date.now();
  }
  function setPreview(on) {
    if (S.previewTimer) { clearInterval(S.previewTimer); S.previewTimer = null; }
    if (on) {
      previewTick();
      S.previewTimer = setInterval(previewTick, 3500);
    }
  }

  // ------------------------------------------------------------------ files tab
  async function loadFilesTab() {
    var hist = [], apks = [];
    try { var r1 = await api('/api/history'); hist = arr(r1.items); } catch (e) { }
    try { var r2 = await api('/api/apk/list'); apks = arr(r2.data ? r2.data.items : []); } catch (e) { }
    var h = '';
    if (!hist.length) h = '<div class="empty" style="padding:12px 4px">مفيش تطبيقات محذوفة.</div>';
    hist.forEach(function (x) {
      h += '<div class="list-row"><input type="checkbox" class="histcheck" data-pkg="' + esc(x.package) + '">' +
        '<span class="grow"><strong>' + esc(x.label || x.package) + '</strong><div class="sub">' + esc(x.package) + '</div>' +
        '<div class="sub">' + esc(x.ts) + '</div></span></div>';
    });
    $('#historyList').innerHTML = h;
    var a = '';
    if (!apks.length) a = '<div class="empty" style="padding:12px 4px">مفيش نسخ APK لسه. حدد تطبيق واضغط «سحب نسخة APK».</div>';
    apks.forEach(function (x) {
      a += '<div class="list-row"><span class="grow"><strong class="ltr">' + esc(x.name) + '</strong>' +
        '<div class="sub"><span class="ltr">' + esc(x.folder) + '</span> · ' + esc(x.size) + ' ميجا · <span class="ltr">' + esc(x.ts) + '</span></div></span>' +
        '<button class="btn tiny" data-install="' + esc(x.path) + '">تثبيت</button></div>';
    });
    $('#apkList').innerHTML = a;
    $$('#historyList .histcheck').forEach(function (cb) {
      cb.onchange = function () {
        if (cb.checked) S.selection[cb.dataset.pkg] = true; else delete S.selection[cb.dataset.pkg];
        renderActions();
      };
    });
    $$('#apkList [data-install]').forEach(function (b) {
      b.onclick = async function () {
        try {
          toast('بيتثبت...', '');
          var r = await api('/api/apk/install', { path: b.dataset.install });
          toast(r.message || 'تم.', 'ok');
          await reloadLog();
        } catch (e) { toast('فشل: ' + e.message, 'err'); }
      };
    });
    updateCount();
  }

  async function restoreSelected() {
    var pkgs = selectedList();
    if (!pkgs.length) { toast('حدد تطبيق من قائمة المحذوفة.', 'warn'); return; }
    busy(true);
    try {
      var r = await api('/api/apps/action', { packages: pkgs, action: 'restore' });
      var ok = arr(r.results).filter(function (x) { return x.ok; }).length;
      toast('اتسترجع ' + ok + ' من ' + pkgs.length, ok ? 'ok' : 'warn');
      S.selection = {};
      await reloadLog();
      await loadFilesTab();
      await refreshApps(false);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
    busy(false);
  }

  // ------------------------------------------------------------------ أدوات
  function fmtTime(ts) { return ts || ''; }

  function renderKnox() {
    var box = $('#knoxList');
    var items = arr(S.knox);
    $('#knoxCount').textContent = items.length ? '(' + items.length + ' باقة)' : '';
    if (!items.length) {
      box.innerHTML = '<div class="empty">مفيش باقات نوكس ظاهرة على الجهاز ده، أو الجهاز مش موصول.</div>';
      return;
    }
    var html = '';
    items.forEach(function (k) {
      var cls = k.disabled ? 'off' : 'on';
      var stateTxt = k.disabled ? 'محظور' : 'شغال';
      if (k.disabled && k.byUs) stateTxt = 'محظور بالأداة';
      html += '<div class="knox-row">' +
        '<span class="kr-dot ' + cls + '"></span>' +
        '<span class="kr-name">' + esc(k.label) + '</span>' +
        '<span class="kr-pkg ltr">' + esc(k.package) + '</span>' +
        '<span class="kr-state ' + cls + '">' + esc(stateTxt) + '</span></div>';
    });
    box.innerHTML = html;
  }

  function renderBatch() {
    var box = $('#batchList');
    var paths = arr(S.batchPaths);
    if (!paths.length) { box.innerHTML = ''; return; }
    var html = '';
    paths.forEach(function (p) {
      var name = String(p).replace(/[\\/]+$/, '').split(/[\\/]/).pop();
      html += '<div class="batch-row"><span class="ltr">' + esc(name) + '</span></div>';
    });
    box.innerHTML = html;
  }

  async function loadKnox() {
    try {
      var r = await api('/api/knox/state');
      S.knox = arr(r.items);
      S.knoxAuto = !!r.auto;
      $('#knoxAuto').checked = S.knoxAuto;
      renderKnox();
      // الحظر التلقائي بعد الريستارت: بيتطبق مرة كل تشغيل
      if (S.knoxAuto && arr(r.blocked).length && !sessionStorage.getItem('knoxReapplied')) {
        var blocked = arr(r.blocked);
        var need = S.knox.some(function (k) { return blocked.indexOf(k.package) >= 0 && !k.disabled; });
        if (need) {
          sessionStorage.setItem('knoxReapplied', '1');
          setXferMsg('', '');
          await api('/api/knox/apply', { action: 'block' });
          await loadKnox();
          toast('اتعاد حظر باقات نوكس بعد الريستارت.', 'ok');
          return;
        }
        sessionStorage.setItem('knoxReapplied', '1');
      }
    } catch (e) {
      $('#knoxList').innerHTML = '<div class="empty">' + esc(e.message) + '</div>';
    }
  }

  async function loadTime() {
    try {
      var r = await api('/api/time/auto');
      var st = r.state || {};
      var el = $('#timeState');
      if (!st.readable) { el.textContent = 'مش قادر أقرا الإعداد.'; return; }
      el.textContent = st.auto ? 'الوقت التلقائي: مفعّل' : 'الوقت التلقائي: متوقف';
    } catch (e) { $('#timeState').textContent = e.message; }
  }

  async function loadOplog() {
    try {
      var r = await api('/api/log');
      var items = arr(r.items);
      $('#logCount').textContent = '(' + items.length + ')';
      var html = '';
      items.slice(0, 200).forEach(function (e) {
        var kind = e.kind === 'err' ? 'err' : (e.kind === 'ok' ? 'ok' : 'info');
        html += '<div class="op-row ' + kind + '"><span class="op-ts ltr">' + esc(e.ts) + '</span>' +
          '<span class="op-tx">' + esc(e.text) + '</span></div>';
      });
      $('#oplog').innerHTML = html || '<div class="empty">السجل فاضي.</div>';
    } catch (e) { }
  }

  function loadTools() {
    loadSamsung();
    loadKnox();
    loadTime();
    loadOplog();
    renderBatch();
  }

  async function knoxApply(action) {
    try {
      var r = await api('/api/knox/apply', { action: action });
      await loadKnox();
      await reloadLog();
      var okN = arr(r.results).filter(function (x) { return x.ok; }).length;
      toast((action === 'block' ? 'اتحظر ' : 'رجع ') + okN + ' من ' + arr(r.results).length + ' باقة.', okN ? 'ok' : 'warn');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function setAutoTime(on) {
    try {
      var r = await api('/api/time/auto/set', { on: on });
      await loadTime();
      await reloadLog();
      toast(r.ok ? (on ? 'اتفعّل الوقت التلقائي.' : 'اتوقف الوقت التلقائي.') : 'الجهاز رفض التغيير.', r.ok ? 'ok' : 'err');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function pickBatch() {
    try {
      var r = await api('/api/file/browse', { mode: 'files' });
      S.batchPaths = arr(r.paths);
      $('#batchState').textContent = S.batchPaths.length ? (S.batchPaths.length + ' ملف مختار') : 'مفيش ملفات مختارة';
      $('#batchInstall').disabled = S.batchPaths.length === 0;
      renderBatch();
    } catch (e) { toast('فشل فتح نافذة الملفات: ' + e.message, 'err'); }
  }

  async function installBatch() {
    var paths = arr(S.batchPaths);
    if (!paths.length) { toast('اختار ملفات الأول.', 'warn'); return; }
    $('#batchInstall').disabled = true;
    $('#batchState').textContent = 'بيثبت… (' + paths.length + ' ملف)';
    try {
      var r = await api('/api/apk/install-batch', { paths: paths });
      var html = '';
      arr(r.results).forEach(function (x) {
        html += '<div class="batch-row ' + (x.ok ? 'ok' : 'bad') + '"><span class="ltr">' + esc(x.name) + '</span>' +
          '<span class="br-msg">' + esc(x.ok ? 'اتثبت' : (x.message || 'فشل')) + '</span></div>';
      });
      $('#batchList').innerHTML = html;
      $('#batchState').textContent = 'خلص: ' + r.okCount + ' نجح، ' + r.failCount + ' فشل';
      toast('الدفعة خلصت: ' + r.okCount + ' نجح، ' + r.failCount + ' فشل.', r.failCount ? 'warn' : 'ok');
      S.batchPaths = [];
      $('#batchInstall').disabled = true;
      await reloadLog();
    } catch (e) {
      $('#batchState').textContent = 'فشل: ' + e.message;
      toast('فشل التثبيت: ' + e.message, 'err');
      $('#batchInstall').disabled = false;
    }
  }

  function setDark(on) {
    document.body.classList.toggle('dark', !!on);
    try { localStorage.setItem('ad-dark', on ? '1' : '0'); } catch (e) { }
    var b = $('#btnDark');
    if (b) b.textContent = on ? 'الوضع الفاتح' : 'الوضع الداكن';
  }

  // ------------------------------------------------------------------ نقل بين جهازين
  var XFER_CATS = [
    { id: 'dcim', label: 'الصور وفيديو الكاميرا', note: '/sdcard/DCIM' },
    { id: 'pictures', label: 'ألبومات الصور', note: '/sdcard/Pictures' },
    { id: 'movies', label: 'فيديوهات محفوظة', note: '/sdcard/Movies' },
    { id: 'music', label: 'الصوتيات', note: '/sdcard/Music' },
    { id: 'documents', label: 'المستندات', note: '/sdcard/Documents' },
    { id: 'download', label: 'التنزيلات', note: '/sdcard/Download' },
    { id: 'whatsapp', label: 'وسائط واتساب', note: 'الصور والفيديو والصوت من محادثات واتساب' },
    { id: 'viber', label: 'وسائط فايبر', note: 'الصور والفيديو والصوت من فايبر' },
    { id: 'apk', label: 'ملفات تثبيت التطبيقات (APK)', note: 'من التطبيقات المثبتة' }
  ];

  var XFER_STATUS = {
    pending: 'مستني', running: 'شغال', done: 'خلص', error: 'فشل', empty: 'فاضي', scan: 'بيقاس', canceled: 'اتوقف', warn: 'تم مع تحذير'
  };

  function fmtBytes(b) {
    b = Number(b) || 0;
    if (b >= 1073741824) return (b / 1073741824).toFixed(2) + ' جيجا';
    if (b >= 1048576) return (b / 1048576).toFixed(1) + ' ميجا';
    if (b >= 1024) return Math.round(b / 1024) + ' كيلو';
    return b + ' بايت';
  }

  function maskSerial(s) {
    s = String(s || '');
    if (s.length <= 4) return s;
    return '…' + s.slice(-4);
  }

  function deviceLabel(d) {
    var bits = [];
    if (d.model) bits.push(d.model);
    if (d.android) bits.push('أندرويد ' + d.android);
    return bits.length ? bits.join(' · ') : d.serial;
  }

  function fillDeviceSelects() {
    var opts = '<option value="">— اختار جهاز —</option>';
    S.xferDevices.forEach(function (d) {
      opts += '<option value="' + esc(d.serial) + '">' + esc(deviceLabel(d)) + '</option>';
    });
    var from = $('#xferFromSel'), to = $('#xferToSel');
    from.innerHTML = opts;
    to.innerHTML = opts;
    if (S.xferDevices.length && !S.xferFrom) S.xferFrom = S.xferDevices[0].serial;
    if (S.xferDevices.length > 1 && !S.xferTo) S.xferTo = S.xferDevices[1].serial;
    if (S.xferFrom === S.xferTo && S.xferDevices.length > 1) {
      S.xferTo = S.xferDevices.filter(function (d) { return d.serial !== S.xferFrom; })[0].serial;
    }
    from.value = S.xferFrom || '';
    to.value = S.xferTo || '';
    renderXferMeta();
  }

  function renderXferMeta() {
    var f = null, t = null;
    S.xferDevices.forEach(function (d) {
      if (d.serial === S.xferFrom) f = d;
      if (d.serial === S.xferTo) t = d;
    });
    $('#xferFromMeta').innerHTML = f
      ? (esc(deviceLabel(f)) + ' <span class="ltr muted">' + esc(maskSerial(f.serial)) + '</span>')
      : 'مختارش جهاز';
    $('#xferToMeta').innerHTML = t
      ? (esc(deviceLabel(t)) + ' <span class="ltr muted">' + esc(maskSerial(t.serial)) + '</span> · فاضي ' + fmtBytes(t.freeBytes))
      : 'مختارش جهاز';
    var dl = $('#iosDestLabel');
    if (dl) dl.textContent = t ? deviceLabel(t) : 'اختار الجهاز من فوق';
    var cb = $('#iosCopyBtn');
    if (cb) cb.disabled = !(t && S.iosFolder && !S.xferRunning);
    if (S.xferDevices.length === 1) {
      $('#xferToMeta').innerHTML += '<br><span class="muted">محتاج الجهازين موصولين في نفس الوقت بكابلين.</span>';
    }
  }

  function renderXferCats() {
    var box = $('#xferCats');
    if (!S.xferFrom) {
      box.innerHTML = '<div class="empty">اختار الجهاز القديم الأول عشان تظهر الأحجام.</div>';
      return;
    }
    var scan = S.xferScan || {};
    var html = '';
    XFER_CATS.forEach(function (c) {
      var d = scan[c.id];
      var missing = d && !d.exists;
      var sel = (c.id in S.xferSel) ? S.xferSel[c.id] : true;
      if (missing) sel = false;
      var sizeTxt = '—';
      if (d) sizeTxt = missing ? 'مفيش ملفات' : (fmtBytes(d.bytes) + ' · ' + d.files + ' ملف');
      html += '<label class="xfer-cat' + (missing ? ' missing' : '') + '">' +
        '<input type="checkbox" class="xfer-cb" data-id="' + c.id + '"' + (sel ? ' checked' : '') + (missing ? ' disabled' : '') + '>' +
        '<span class="xc-name">' + esc(c.label) + '</span>' +
        '<span class="xc-note ltr">' + esc(c.note) + '</span>' +
        '<span class="xc-size">' + esc(sizeTxt) + '</span>' +
        '</label>';
    });
    box.innerHTML = html;
    $$('#xferCats .xfer-cb').forEach(function (cb) {
      cb.onchange = function () { S.xferSel[cb.dataset.id] = cb.checked; renderActions(); };
    });
  }

  function selectedCats() {
    var out = [];
    XFER_CATS.forEach(function (c) {
      var sel = (c.id in S.xferSel) ? S.xferSel[c.id] : true;
      var d = (S.xferScan || {})[c.id];
      if (d && !d.exists) return;
      if (sel) out.push(c.id);
    });
    return out;
  }

  async function loadXferTab() {
    try {
      var r = await api('/api/xfer/devices');
      S.xferDevices = arr(r.devices);
      S.xferRunning = !!r.running;
      fillDeviceSelects();
      renderXferCats();
      if (r.state && (r.running || r.state.phase === 'done' || r.state.phase === 'error' || r.state.phase === 'canceled')) {
        renderXferState(r.state);
      }
      if (r.running) pollXfer();
      else if (S.xferScanning) pollScan();
      else if (S.xferFrom && !S.xferScan) scanXfer();
      renderActions();
    } catch (e) { toast('فشل قراءة الأجهزة: ' + e.message, 'err'); }
  }

  function setXferMsg(text, cls) {
    var el = $('#xferMsg');
    if (!el) return;
    el.textContent = text || '';
    el.className = 'xfer-msg' + (cls ? ' ' + cls : '');
  }

  function applyScan(items) {
    var map = {};
    arr(items).forEach(function (it) { map[it.id] = it; });
    S.xferScan = map;
    renderXferCats();
    renderActions();
  }

  async function scanXfer() {
    if (!S.xferFrom) { toast('اختار الجهاز القديم الأول.', 'warn'); return; }
    if (S.xferScanning) return;
    S.xferScanning = true;
    $('#xferCats').innerHTML = '<div class="empty">بيقرا أحجام الفولدرات على الجهاز القديم… (لو عندك تطبيقات كتير ممكن ياخد شوية)</div>';
    renderActions();
    try {
      await api('/api/xfer/scan', { source: S.xferFrom, categories: XFER_CATS.map(function (c) { return c.id; }) });
      pollScan();
    } catch (e) {
      S.xferScanning = false;
      setXferMsg('فحص الأحجام فشل: ' + e.message, 'bad');
      $('#xferCats').innerHTML = '<div class="empty">فحص الأحجام فشل: ' + esc(e.message) + '</div>';
      renderActions();
    }
  }

  function pollScan() {
    if (S.xferScanTimer) clearTimeout(S.xferScanTimer);
    S.xferScanTimer = setTimeout(async function () {
      var r = null;
      try { r = await api('/api/xfer/scan/state'); } catch (e) {
        S.xferScanning = false;
        setXferMsg('فحص الأحجام فشل: ' + e.message, 'bad');
        renderActions();
        return;
      }
      if (r.running) {
        if (arr(r.items).length) applyScan(r.items);
        pollScan();
        return;
      }
      S.xferScanning = false;
      if (r.error) {
        setXferMsg(r.error, 'bad');
        $('#xferCats').innerHTML = '<div class="empty">' + esc(r.error) + '</div>';
        renderActions();
        return;
      }
      applyScan(r.items || []);
    }, 900);
  }

  async function iosPickFolder() {
    try {
      var r = await api('/api/file/browse', { mode: 'folder' });
      if (!r.path) { return; }
      S.iosFolder = r.path;
      var name = String(r.path).replace(/[\\/]+$/, '').split(/[\\/]/).pop() || r.path;
      $('#iosPicked').textContent = name;
      $('#iosCopyOut').textContent = '';
      $('#iosCopyOut').className = 'ib-out';
      renderXferMeta();
    } catch (e) {
      $('#iosCopyOut').className = 'ib-out bad';
      $('#iosCopyOut').textContent = 'مش قادر أفتح نافذة اختيار الفولدر: ' + e.message;
    }
  }

  async function iosCopyFolder() {
    if (!S.iosFolder) { $('#iosCopyOut').className = 'ib-out bad'; $('#iosCopyOut').textContent = 'اختار فولدر الأول.'; return; }
    if (!S.xferTo) { $('#iosCopyOut').className = 'ib-out bad'; $('#iosCopyOut').textContent = 'اختار الجهاز اللي هيستقبل من فوق.'; return; }
    S.xferRunning = true;
    renderActions();
    renderXferMeta();
    $('#iosCopyOut').className = 'ib-out';
    $('#iosCopyOut').textContent = 'بيبدأ النسخ… الملفات هتتحط في فولدر جديد على الجهاز.';
    setXferMsg('بينسخ فولدر من الكمبيوتر على الجهاز…', '');
    try {
      var r = await api('/api/xfer/pushlocal', { dest: S.xferTo, localPath: S.iosFolder });
      $('#iosCopyOut').textContent = 'بيشتغل… ' + (r.files || 0) + ' ملف. تقدر تتابع الشريط تحت.';
      pollXfer();
      await reloadLog();
    } catch (e) {
      S.xferRunning = false;
      renderActions();
      renderXferMeta();
      $('#iosCopyOut').className = 'ib-out bad';
      $('#iosCopyOut').textContent = 'مش قادر أنسخ: ' + e.message;
      setXferMsg('مش قادر أنسخ الفولدر: ' + e.message, 'bad');
    }
  }

  async function iosScan() {
    var out = $('#iosScanOut');
    out.className = 'ios-scan-out';
    out.textContent = 'بيدوّر على أجهزة آبل في ويندوز…';
    try {
      var r = await api('/api/ios/scan');
      var apple = arr(r.devices).filter(function (d) { return d.apple; });
      if (!r.ok) {
        out.className = 'ios-scan-out bad';
        out.textContent = r.error || 'الفحص فشل.';
        return;
      }
      if (!apple.length) {
        out.className = 'ios-scan-out bad';
        out.textContent = r.note || 'مفيش آيفون ظاهر في ويندوز.';
        return;
      }
      var html = '';
      apple.forEach(function (d) {
        html += '<div class="ios-dev"><b>' + esc(d.name) + '</b>';
        if (d.dcim) {
          html += ' — صور: ' + d.photos + ' · فيديو: ' + d.videos + (d.other ? ' · ملفات تانية: ' + d.other : '');
        } else {
          html += ' — فولدر DCIM مش مقروء' + (d.error ? ' (' + esc(d.error) + ')' : '');
        }
        html += '</div>';
      });
      if (r.note) html += '<div class="ios-note">' + esc(r.note) + '</div>';
      out.className = 'ios-scan-out ok';
      out.innerHTML = html;
    } catch (e) {
      out.className = 'ios-scan-out bad';
      out.textContent = 'فحص الآيفون فشل: ' + e.message;
    }
  }

  async function xferDiag() {
    try {
      var r = await api('/api/xfer/diag');
      var rows = [
        ['ADB', r.adbOk ? r.adb : 'مش موجود', r.adbOk ? 'ok' : 'bad'],
        ['محرك النقل', r.engine ? 'بيشتغل عادي' : 'مش بيشتغل', r.engine ? 'ok' : 'bad'],
        ['فولدر البيانات', r.writable ? 'الأداة بتكتب فيه' : 'مش قادر تكتب فيه', r.writable ? 'ok' : 'bad'],
        ['أجهزة موصولة', String(arr(r.devices).length), ''],
        ['نقل شغال دلوقتي', r.running ? 'أيوه' : 'لأ', '']
      ];
      if (r.psver) rows.push(['PowerShell', r.psver, '']);
      var html = '<table class="diagtable">';
      rows.forEach(function (row) {
        html += '<tr><th>' + esc(row[0]) + '</th><td class="' + row[2] + '">' + esc(row[1]) + '</td></tr>';
      });
      html += '</table>';
      if (r.engineMsg) html += '<p class="diagmsg">' + esc(r.engineMsg) + '</p>';
      openModal({
        title: 'فحص إعداد النقل',
        html: html,
        buttons: [{ label: 'إغلاق', cls: 'btn' }]
      });
    } catch (e) {
      setXferMsg('فحص الإعداد فشل: ' + e.message, 'bad');
    }
  }

  function renderXferState(st) {
    if (!st) return;
    var cf = $('#xferConfirm');
    if (cf && st.running) cf.classList.add('hidden');
    var pct = Number(st.percent) || 0;
    $('#xferBarFill').style.width = pct + '%';
    $('#xferPct').textContent = pct + '%';
    $('#xferMsg').textContent = st.message || '';
    $('#xferMsg').className = 'xfer-msg' + (st.phase === 'error' ? ' bad' : (st.phase === 'canceled' ? ' warn' : ''));
    $('#xferStart').disabled = !!st.running;
    $('#xferCancel').disabled = !st.running;
    var steps = '';
    arr(st.categories).forEach(function (c) {
      var cls = c.status === 'done' ? 'ok' : (c.status === 'warn' ? 'warn' : ((c.status === 'error' || c.status === 'canceled') ? 'bad' : (c.status === 'running' ? 'run' : '')));
      var right = '';
      if (c.status === 'running') right = fmtBytes(c.doneBytes) + ' / ' + fmtBytes(c.bytes);
      else if (c.status === 'done') right = fmtBytes(c.bytes);
      else if (c.status === 'empty') right = 'مفيش ملفات';
      else if (c.status === 'warn') right = c.message || 'ناقص ملفات';
      else if (c.status === 'error' || c.status === 'canceled') right = c.message || 'فشل';
      steps += '<div class="xfer-step ' + cls + '">' +
        '<span class="xs-name">' + esc(c.label) + '</span>' +
        '<span class="xs-state">' + esc(XFER_STATUS[c.status] || c.status) + '</span>' +
        '<span class="xs-size ltr">' + esc(right) + '</span></div>';
    });
    $('#xferSteps').innerHTML = steps;
    var log = arr(st.log);
    $('#xferLog').innerHTML = log.slice(-8).map(function (l) { return '<div>' + esc(l) + '</div>'; }).join('');
  }

  function startXfer() {
    // أول حاجة: تغيير ظاهر على الشاشة، عشان الضغط ما يبانش إنه من غير رد فعل
    setXferMsg('بيجهّز ملخص النقل…', '');
    try {
      if (!S.xferFrom || !S.xferTo) { setXferMsg('اختار الجهاز القديم والجهاز الجديد الأول.', 'bad'); return; }
      if (S.xferFrom === S.xferTo) { setXferMsg('الجهازين لازم يكونوا مختلفين.', 'bad'); return; }
      var cats = selectedCats();
      if (!cats.length) { setXferMsg('حدد حاجة واحدة على الأقل تتنقل.', 'bad'); return; }
      var total = 0;
      cats.forEach(function (id) { var d = (S.xferScan || {})[id]; if (d) total += Number(d.bytes) || 0; });
      var names = cats.map(function (id) {
        for (var i = 0; i < XFER_CATS.length; i++) if (XFER_CATS[i].id === id) return XFER_CATS[i].label;
        return id;
      }).join('، ');
      var fromDev = null, toDev = null;
      S.xferDevices.forEach(function (d) {
        if (d.serial === S.xferFrom) fromDev = d;
        if (d.serial === S.xferTo) toDev = d;
      });
      $('#xferConfirmText').innerHTML =
        '<b>هيتنقل:</b> ' + esc(names) + '<br>' +
        '<b>من:</b> ' + esc(fromDev ? deviceLabel(fromDev) : S.xferFrom) + ' — <b>إلى:</b> ' + esc(toDev ? deviceLabel(toDev) : S.xferTo) + '<br>' +
        '<b>الحجم:</b> ' + esc(fmtBytes(total)) + (toDev ? ' · فاضي على الجديد ' + esc(fmtBytes(toDev.freeBytes)) : '') + '<br>' +
        '<span class="muted">الملفات هتتنسخ في فولدر جديد على الجديد، والقديم ما بيتغيرش. سيب الكابلين موصولين لحد ما يخلص.</span>';
      $('#xferConfirm').classList.remove('hidden');
      setXferMsg('راجع السطور اللي فوق، وبعدين اضغط «تأكيد وابدأ».', '');
    } catch (e) {
      setXferMsg('خطأ في تجهيز النقل: ' + e.message, 'bad');
    }
  }

  async function confirmStart() {
    $('#xferConfirm').classList.add('hidden');
    var cats = selectedCats();
    S.xferRunning = true;
    renderActions();
    setXferMsg('بيبدأ النقل… أول حاجة قراءة الأحجام من الجهاز القديم.', '');
    try {
      var r = await api('/api/xfer/start', { source: S.xferFrom, dest: S.xferTo, categories: cats });
      pollXfer();
      await reloadLog();
    } catch (e) {
      S.xferRunning = false;
      renderActions();
      setXferMsg('مش قادر أبدأ النقل: ' + e.message, 'bad');
    }
  }

  function pollXfer() {
    if (S.xferTimer) clearTimeout(S.xferTimer);
    S.xferTimer = setTimeout(async function () {
      try {
        var r = await api('/api/xfer/state');
        renderXferState(r.state);
        if (r.running) { pollXfer(); return; }
        S.xferRunning = false;
        renderActions();
        if (r.state && r.state.phase === 'done') {
          if (Number(r.state.warnCategories) > 0) toast('خلص النقل، بس ' + r.state.warnCategories + ' فئة فيها ملفات ما وصلوش. التفاصيل في السطور.', 'warn');
          else toast('خلص النقل. الملفات على الجهاز الجديد في ' + (r.state.destRoot || ''), 'ok');
          var io = $('#iosCopyOut');
          if (io && S.iosFolder) {
            io.className = 'ib-out ok';
            io.textContent = 'خلص. الملفات في ' + (r.state.destRoot || '') + ' على الجهاز الجديد.';
            S.iosFolder = null;
            $('#iosPicked').textContent = 'مفيش فولدر مختار';
          }
          renderXferMeta();
        }
        else if (r.state && r.state.phase === 'error') toast('النقل وقف: ' + (r.state.error || ''), 'err');
        await reloadLog();
      } catch (e) { pollXfer(); }
    }, 1200);
  }

  async function cancelXfer() {
    try {
      var r = await api('/api/xfer/cancel', {});
      renderXferState(r.state);
      setXferMsg((r.state && r.state.message) || 'اتوقف النقل.', 'warn');
      S.xferRunning = false;
      renderActions();
      toast('اتوقف النقل.', 'warn');
      await reloadLog();
    } catch (e) { toast('فشل الإيقاف: ' + e.message, 'err'); }
  }

  function bindXfer() {
    if (S.xferBound) return;
    S.xferBound = true;
    $('#xferFromSel').onchange = function () { S.xferFrom = this.value; renderXferMeta(); S.xferScan = null; renderActions(); if (S.xferFrom) scanXfer(); };
    $('#xferToSel').onchange = function () { S.xferTo = this.value; renderXferMeta(); renderActions(); };
    $('#xferSwap').onclick = function () {
      var a = S.xferFrom; S.xferFrom = S.xferTo; S.xferTo = a;
      $('#xferFromSel').value = S.xferFrom || '';
      $('#xferToSel').value = S.xferTo || '';
      renderXferMeta(); renderActions();
    };
    $('#xferScanBtn').onclick = function () { scanXfer(); };
    var dg = $('#xferDiagBtn');
    if (dg) dg.onclick = function () { xferDiag(); };
    $('#xferCheckAll').onclick = function () {
      var all = true;
      XFER_CATS.forEach(function (c) {
        var d = (S.xferScan || {})[c.id];
        if (d && !d.exists) return;
        if ((c.id in S.xferSel) && !S.xferSel[c.id]) all = false;
      });
      XFER_CATS.forEach(function (c) { S.xferSel[c.id] = all; });
      renderXferCats(); renderActions();
    };
    $('#xferStart').onclick = function () { startXfer(); };
    var ib = $('#iosScanBtn');
    if (ib) ib.onclick = function () { iosScan(); };
    var kb = $('#knoxBlock'); if (kb) kb.onclick = function () { knoxApply('block'); };
    var kr = $('#knoxRestore'); if (kr) kr.onclick = function () { knoxApply('restore'); };
    var kref = $('#knoxRefresh'); if (kref) kref.onclick = function () { loadKnox(); };
    var ka = $('#knoxAuto'); if (ka) ka.onchange = function () {
      var on = ka.checked;
      api('/api/knox/apply', { auto: on }).then(function () { toast(on ? 'الحظر هيتعاد تلقائي بعد الريستارت.' : 'الحظر التلقائي اتوقف.', 'ok'); }).catch(function (e) { toast(e.message, 'err'); });
    };
    var tOn = $('#timeOn'); if (tOn) tOn.onclick = function () { setAutoTime(true); };
    var tOff = $('#timeOff'); if (tOff) tOff.onclick = function () { setAutoTime(false); };
    var bp = $('#batchPick'); if (bp) bp.onclick = function () { pickBatch(); };
    var bi = $('#batchInstall'); if (bi) bi.onclick = function () { installBatch(); };
    var lr = $('#logRefresh'); if (lr) lr.onclick = function () { loadOplog(); };
    var lc = $('#logCopy'); if (lc) lc.onclick = function () {
      var txt = arr(S.log).map(function (e) { return e.ts + '  ' + e.text; }).join('\n');
      if (!txt) { toast('السجل فاضي.', 'warn'); return; }
      if (navigator.clipboard) navigator.clipboard.writeText(txt).then(function () { toast('اتنسخ السجل.', 'ok'); });
      else toast('المتصفح مش سامح بالنسخ.', 'warn');
    };
    var db = $('#btnDark');
    if (db) db.onclick = function () { setDark(!document.body.classList.contains('dark')); };
    var lb = $('#btnLog');
    if (lb) lb.onclick = function () { setTab('tools'); setTimeout(function () { var el = document.querySelector('#cardLog'); if (el) el.scrollIntoView({ block: 'start' }); }, 400); };
    try { if (localStorage.getItem('ad-dark') === '1') setDark(true); } catch (e) { }
    var pb = $('#iosPickBtn');
    if (pb) pb.onclick = function () { iosPickFolder(); };
    var fi = $('#iosFolderInput');
    if (fi) fi.onchange = function () {
      var v = (fi.value || '').trim();
      if (!v) return;
      S.iosFolder = v;
      $('#iosPicked').textContent = v.replace(/[\\/]+$/, '').split(/[\\/]/).pop() || v;
      $('#iosCopyOut').textContent = '';
      $('#iosCopyOut').className = 'ib-out';
      renderXferMeta();
    };
    var cbb = $('#iosCopyBtn');
    if (cbb) cbb.onclick = function () { iosCopyFolder(); };
    $('#xferConfirmGo').onclick = function () { confirmStart(); };
    $('#xferConfirmCancel').onclick = function () {
      $('#xferConfirm').classList.add('hidden');
      setXferMsg('اتلغى قبل ما يبدأ.', '');
    };
    $('#xferCancel').onclick = function () { cancelXfer(); };
    var det = document.querySelector('.xfer-browse');
    if (det) det.addEventListener('toggle', function () { if (det.open && S.status && S.status.selected) loadDeviceDir($('#devicePath').value || '/sdcard'); });
  }
  bindXfer();

  // أي خطأ جافاسكريبت صامت يظهر على الشاشة بدل ما الزرار يبان إنه مش شغال
  window.addEventListener('error', function (ev) {
    try {
      var m = (ev && ev.message) ? ev.message : 'خطأ غير معروف';
      if (S.tab === 'transfer') setXferMsg('خطأ في الواجهة: ' + m, 'bad');
      toast('خطأ في الواجهة: ' + m, 'err');
    } catch (e) { }
  });
  window.addEventListener('unhandledrejection', function (ev) {
    try {
      var r = ev && ev.reason;
      var m = r && r.message ? r.message : String(r || 'خطأ غير معروف');
      if (S.tab === 'transfer') setXferMsg('خطأ: ' + m, 'bad');
    } catch (e) { }
  });

  // ------------------------------------------------------------------ transfer
  async function loadDeviceDir(path) {
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    try {
      var r = await api('/api/transfer/list', { path: path });
      var d = r.data || {};
      $('#devicePath').value = d.path || path;
      var rows = arr(d.items);
      var html = '';
      rows.sort(function (a, b) {
        if (a.dir !== b.dir) return a.dir ? -1 : 1;
        return a.name.localeCompare(b.name);
      });
      rows.forEach(function (f) {
        html += '<tr data-path="' + esc(f.path) + '" data-dir="' + (f.dir ? '1' : '0') + '">' +
          '<td class="c-check">' + (f.dir ? '' : '<input type="checkbox" class="fscheck" data-path="' + esc(f.path) + '">') + '</td>' +
          '<td><span class="ftype">' + (f.dir ? 'مجلد' : 'ملف') + '</span>' + esc(f.name) + '</td>' +
          '<td class="c-date ltr">' + esc(f.date) + '</td>' +
          '<td class="c-size ltr">' + (f.dir ? '' : esc(f.size)) + '</td></tr>';
      });
      $('#fsBody').innerHTML = html || '<tr><td colspan="4" class="empty">الفولدر فاضي أو مش مقروء.</td></tr>';
      $$('#fsBody tr[data-dir="1"]').forEach(function (tr) {
        tr.style.cursor = 'pointer';
        tr.onclick = function () { loadDeviceDir(tr.dataset.path); };
      });
      $$('#fsBody .fscheck').forEach(function (cb) {
        cb.onchange = function () {
          if (cb.checked) S.selection[cb.dataset.path] = true; else delete S.selection[cb.dataset.path];
          renderActions();
        };
      });
      if (d.error) toast('ملاحظة: ' + d.error, 'warn');
    } catch (e) { toast('فشل قراءة الفولدر: ' + e.message, 'err'); }
  }

  function goUp() {
    var p = $('#devicePath').value || '/sdcard';
    var parts = p.replace(/\/+$/, '').split('/');
    if (parts.length <= 2) { loadDeviceDir('/sdcard'); return; }
    parts.pop();
    loadDeviceDir(parts.join('/') || '/');
  }

  async function pullFromDevice() {
    var paths = selectedList();
    if (!paths.length) { toast('حدد ملف واحد على الأقل.', 'warn'); return; }
    var ok = 0;
    for (var i = 0; i < paths.length; i++) {
      try { var r = await api('/api/transfer/pull', { remotePath: paths[i] }); if (r.ok) ok++; } catch (e) { }
    }
    toast('اتسحب ' + ok + ' ملف لفولدر data\\files.', ok ? 'ok' : 'warn');
    await reloadLog();
  }

  function pushToDevice() {
    var html = '<p>اكتب مسار الملف على الكمبيوتر، وهيترفع للفولدر المفتوح على الموبايل.</p>' +
      '<div class="field"><label>الملف</label><input type="text" id="pushPath" class="ltr" placeholder="C:\\Users\\me\\Desktop\\photo.jpg"></div>' +
      '<div class="field"><label>فولدر الموبايل</label><input type="text" id="pushDir" class="ltr" value="' + esc($('#devicePath').value || '/sdcard') + '"></div>';
    openModal({
      title: 'رفع ملف للموبايل',
      html: html,
      buttons: [
        {
          label: 'رفع', cls: 'btn primary', close: false, onClick: async function () {
            var p = $('#pushPath').value.trim();
            var d = $('#pushDir').value.trim();
            if (!p) { toast('اكتب مسار الملف.', 'warn'); return; }
            try {
              var r = await api('/api/transfer/push', { localPath: p, remoteDir: d });
              toast(r.message || 'اترفع.', 'ok');
              await reloadLog();
              loadDeviceDir(d);
              closeModal();
            } catch (e) { toast('فشل الرفع: ' + e.message, 'err'); }
          }
        },
        {
          label: 'اختار ملف', cls: 'btn', close: false, onClick: async function () {
            try {
              var r = await api('/api/file/browse', {});
              if (r.path) $('#pushPath').value = r.path;
            } catch (e) { toast('فشل: ' + e.message, 'err'); }
          }
        },
        { label: 'إلغاء', cls: 'btn' }
      ]
    });
  }

  // ------------------------------------------------------------------ report
  async function exportReport() {
    var scanRows = [];
    S.scanOrder.forEach(function (p) {
      var a = S.appMap[p];
      var row = {
        package: p,
        label: a ? a.label : p,
        suspicion: a ? a.suspicion : { level: 'watch', label: 'غير معروف' },
        evidence: a ? a.evidence : ['مش موجود في قائمة التطبيقات'],
        lastSeen: S.scan[p] ? S.scan[p].last : ''
      };
      scanRows.push(row);
    });
    var aiRows = [];
    Object.keys(S.aiResults || {}).forEach(function (k) { aiRows.push(S.aiResults[k]); });
    var captures = [];
    try { var cr = await api('/api/captures'); captures = arr(cr.items); } catch (e) { }
    var payload = {
      device: (S.status && S.status.device) ? S.status.device : {},
      launcher: S.launcher || null,
      scan: scanRows,
      suspects: arr(S.suspects),
      ai: aiRows,
      captures: captures,
      actions: S.log.slice(0, 80),
      notes: ''
    };
    try {
      var r = await api('/api/report', payload);
      toast('اتولد التقرير: ' + r.path, 'ok');
      window.open(r.url, '_blank');
      await reloadLog();
    } catch (e) { toast('فشل توليد التقرير: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ bottom bar
  function bindBottom() {
    $('#btnShutdown').onclick = function () {
      confirmBox('إغلاق الأداة', '<p>هيقفل السيرفر المحلي. لو خلصت شغل، ده اللي تعمله. الجهاز مش هيتأثر.</p>', 'اقفل', async function () {
        try { await api('/api/shutdown', {}); } catch (e) { }
        document.body.innerHTML = '<div style="display:flex;align-items:center;justify-content:center;height:100vh;font-family:Tahoma;color:#5f6f80;font-size:15px">اتقفلت. اقفل النافذة السودا كمان.</div>';
      });
    };
    $('#btnExit').onclick = function () { $('#btnShutdown').onclick(); setTimeout(function () { window.close(); }, 1200); };
    $('#btnDetails').onclick = detailsDialog;
    $('#btnSupport').onclick = supportDialog;
    $('#btnMaint').onclick = maintenanceDialog;
    $('#btnUpdate').onclick = updateDialog;
  }

  function detailsDialog() {
    var st = S.status || {};
    var dev = st.device || {};
    var html = '<div class="kv">' +
      '<div class="k">الإصدار</div><div class="v">' + esc(st.version || '') + '</div>' +
      '<div class="k">adb.exe</div><div class="v ltr">' + esc(st.adbPath || 'مش محدد') + '</div>' +
      '<div class="k">نسخة ADB</div><div class="v">' + esc(st.adbVersion || '—') + '</div>' +
      '<div class="k">الجهاز</div><div class="v">' + esc((dev.brand || '') + ' ' + (dev.model || '')) + '</div>' +
      '<div class="k">أندرويد</div><div class="v">' + esc(dev.android || '—') + ' (API ' + esc(dev.sdk || '—') + ')</div>' +
      '<div class="k">السيريال</div><div class="v ltr">' + esc(dev.serial || '—') + '</div>' +
      '<div class="k">عدد التطبيقات</div><div class="v">' + esc(S.counts.total || S.apps.length || 0) + '</div>' +
      '<div class="k">قائمة الحظر</div><div class="v">' + esc(arr(st.blocklist).length) + ' تطبيق</div>' +
      '</div>';
    var caps = st.caps || {};
    if (caps.sdk || caps.oemName) {
      html += '<h4 style="margin:14px 0 6px;font-size:13px">قدرات الجهاز (اللي بيشتغل عليه فعلاً)</h4>';
      html += '<div class="kv">' +
        '<div class="k">أندرويد</div><div class="v">' + esc(caps.release || '—') + ' (API ' + esc(caps.sdk || '—') + ')</div>' +
        '<div class="k">الشركة / الواجهة</div><div class="v">' + esc(caps.oemName || '—') + (caps.skin ? ' — ' + esc(caps.skin) : '') + '</div>' +
        '<div class="k">الشكل</div><div class="v">' + (caps.isTablet ? 'تابلت / شاشة كبيرة' : 'موبايل') + (caps.resolution ? ' — ' + esc(caps.resolution) : '') + '</div>' +
        '</div>';
      var feats = caps.features || {};
      var labels = {
        overlayQuery: 'قراءة النوافذ العائمة بسرعة',
        cmdResolve: 'قراءة اللانشر الافتراضي بالأمر الحديث',
        exitInfo: 'سجل الأعطال (ANR / كراش)',
        dozeList: 'استثناءات توفير البطارية',
        battery: 'إحصاءات استهلاك البطارية',
        sha256: 'بصمة الـAPK (sha256)',
        notifListeners: 'قراءة قارئات الإشعارات',
        a11y: 'قراءة خدمات تسهيل الاستخدام',
        alarms: 'قراءة المنبهات (alarms)'
      };
      html += '<table class="sig-table"><tbody>';
      Object.keys(labels).forEach(function (k) {
        if (feats[k] === undefined) return;
        var ok = !!feats[k];
        var why = (caps.reasons || {})[k] || '';
        html += '<tr><td>' + esc(labels[k]) + (why ? '<div class="muted" style="font-size:11px">' + esc(why) + '</div>' : '') + '</td>' +
          '<td class="w" style="color:' + (ok ? '#0f766e' : '#b3261e') + '">' + (ok ? 'مدعوم' : 'مش مدعوم') + '</td></tr>';
      });
      html += '</tbody></table>';
      if (caps.disableNote) html += '<div class="note warn">' + esc(caps.disableNote) + '</div>';
    }
    html += '<div class="field"><label>مسار adb</label><input type="text" id="adbPathInput" class="ltr" value="' + esc(st.adbPath || '') + '" placeholder="C:\\platform-tools\\adb.exe"></div>';
    html += '<div class="note">لو ADB مش موجود: نزّل platform-tools من موقع أندرويد الرسمي، وفك الضغط، وحط فولدر <span class="ltr">platform-tools</span> جوه فولدر الأداة، وبعدها اضغط «كشف تلقائي».</div>';
    if (arr(st.blocklist).length) {
      html += '<h4 style="margin:12px 0 6px;font-size:13px">قائمة الحظر</h4><ul class="warn-list">';
      arr(st.blocklist).forEach(function (p) {
        html += '<li><span class="ltr">' + esc(p) + '</span> <button class="btn tiny" data-unblock="' + esc(p) + '">شيل</button></li>';
      });
      html += '</ul>';
    }
    openModal({
      title: 'التفاصيل',
      html: html,
      buttons: [
        {
          label: 'حفظ المسار', cls: 'btn primary', close: false, onClick: async function () {
            try {
              await api('/api/settings', { adbPath: $('#adbPathInput').value.trim() });
              await refreshStatus();
              toast('اتحفظ.', 'ok');
              detailsDialog();
            } catch (e) { toast('فشل: ' + e.message, 'err'); }
          }
        },
        {
          label: 'كشف تلقائي', cls: 'btn', close: false, onClick: async function () {
            try {
              var r = await api('/api/detect-adb', {});
              toast('اتلقى ADB: ' + r.adbPath, 'ok');
              await refreshStatus();
              detailsDialog();
            } catch (e) { toast('مش لاقي adb.exe. حدد المسار يدوي.', 'err'); }
          }
        },
        { label: 'إغلاق', cls: 'btn' }
      ]
    });
    $$('#modalBody [data-unblock]').forEach(function (b) {
      b.onclick = async function () {
        try {
          await api('/api/blocklist', { packages: [b.dataset.unblock], mode: 'remove' });
          await refreshStatus();
          toast('اتشال من قائمة الحظر.', 'ok');
          detailsDialog();
        } catch (e) { toast('فشل: ' + e.message, 'err'); }
      };
    });
  }

  function supportDialog() {
    var html = '<p>الأداة دي شغالة محليًا على جهازك: مفيش سيرفر خارجي، ومفيش حساب، ومفيش بيانات بتطلع من الكمبيوتر.</p>' +
      '<ul class="warn-list">' +
      '<li>كل الأوامر بتتنفذ عبر <span class="ltr">adb.exe</span> من فولدر الأداة.</li>' +
      '<li>ملف الشرح الكامل في فولدر الأداة: <span class="ltr">README-AR.txt</span>.</li>' +
      '<li>السجلات في فولدر <span class="ltr">data\\</span>، والتقارير في <span class="ltr">data\\reports\\</span>.</li>' +
      '<li>مفيش موقع دعم خارجي للأداة. أي تعديل أو مشكلة، ارجع للي عملهالك.</li>' +
      '</ul>';
    openModal({ title: 'موقع الأداة والدعم الفني', html: html, buttons: [{ label: 'تمام', cls: 'btn' }] });
  }

  async function maintenanceDialog() {
    openModal({ title: 'صيانة الهاتف', html: '<div class="empty">بجمع بيانات الجهاز...</div>', buttons: [{ label: 'إغلاق', cls: 'btn' }] });
    try {
      var r = await api('/api/maintenance');
      var d = r.data || {};
      var b = d.battery || {};
      var html = '<h4 style="margin:0 0 6px;font-size:13px">البطارية</h4><div class="kv">' +
        '<div class="k">الشحن</div><div class="v">' + esc(b.level !== undefined ? b.level + '%' : '—') + '</div>' +
        '<div class="k">الحرارة</div><div class="v">' + esc(b.temperature !== undefined ? b.temperature + '°م' : '—') + '</div>' +
        '<div class="k">الفولت</div><div class="v">' + esc(b.voltage !== undefined ? b.voltage + ' mV' : '—') + '</div>' +
        '<div class="k">الحالة</div><div class="v">' + esc(b.health !== undefined ? 'كود ' + b.health : '—') + '</div>' +
        '</div>';
      if (arr(d.storage).length) {
        html += '<h4 style="margin:14px 0 6px;font-size:13px">التخزين</h4><table class="grid"><thead><tr><th>المسار</th><th>إجمالي</th><th>مستخدم</th><th>فاضي</th></tr></thead><tbody>';
        arr(d.storage).forEach(function (s) {
          html += '<tr><td class="ltr">' + esc(s.mount) + '</td><td>' + esc(s.totalMb) + ' م</td><td>' + esc(s.usedMb) + ' م (' + esc(s.usedPct) + '%)</td><td>' + esc(s.freeMb) + ' م</td></tr>';
        });
        html += '</tbody></table>';
      }
      if (arr(d.memory).length) {
        html += '<h4 style="margin:14px 0 6px;font-size:13px">الذاكرة</h4><div class="kv">';
        arr(d.memory).forEach(function (m) {
          html += '<div class="k">' + esc(m.name) + '</div><div class="v">' + esc(m.mb) + ' ميجا</div>';
        });
        html += '</div>';
      }
      if (d.uptime) html += '<div class="note">مدة التشغيل: <span class="ltr">' + esc(d.uptime) + '</span></div>';
      if (arr(d.notes).length) {
        html += '<div class="note warn"><ul class="warn-list" style="margin:0">';
        arr(d.notes).forEach(function (n) { html += '<li>' + esc(n) + '</li>'; });
        html += '</ul></div>';
      }
      $('#modalBody').innerHTML = html;
    } catch (e) {
      $('#modalBody').innerHTML = '<div class="note bad">فشل: ' + esc(e.message) + '</div>';
    }
  }

  async function updateDialog() {
    try {
      var r = await api('/api/version');
      var html = '<p>الإصدار الحالي: <strong>' + esc(r.version) + '</strong></p>' +
        '<div class="note">مفيش قناة تحديث أونلاين للأداة دي. التحديث بيبقى بنسخة جديدة من نفس اللي عملهالك، وبتتحط مكان الفولدر القديم (وملفات <span class="ltr">data</span> بتفضل زي ما هي).</div>';
      openModal({ title: 'فحص التحديث', html: html, buttons: [{ label: 'تمام', cls: 'btn' }] });
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ tabs
  function setTab(tab) {
    S.tab = tab;
    S.selection = {};
    $$('#tabs .tab').forEach(function (b) { b.classList.toggle('active', b.dataset.tab === tab); });
    $('#centerTitle').textContent = TAB_TITLES[tab] || '';
    ['apps', 'scan', 'ai', 'files', 'transfer', 'tools', 'diag', 'desk', 'backup'].forEach(function (t) {
      var el = $('#view' + t.charAt(0).toUpperCase() + t.slice(1));
      if (el) el.classList.toggle('hidden', t !== tab);
    });
    var showTools = (tab === 'apps');
    $('#searchBox').style.display = showTools ? '' : 'none';
    $('#filterBox').style.display = showTools ? '' : 'none';
    $('#preview').classList.toggle('hidden', !(tab === 'apps' || tab === 'scan'));
    if (tab === 'ai') loadAi();
    renderActions();
    updateCount();
    if (tab === 'files') loadFilesTab();
    if (tab === 'transfer') loadXferTab();
    if (tab === 'tools') loadTools();
    if (tab === 'diag') loadDiag();
    if (tab === 'desk') loadDesk();
    if (tab === 'backup') loadBackups();
    if (tab === 'scan') { renderScanTable(); loadEvidence(); }
    if (tab === 'apps') renderAppsTable();
  }

  // ------------------------------------------------------------------ مرشحين وملف الأدلة
  function scoreClass(n) { if (n >= 65) return 'hot'; if (n >= 22) return 'mid'; return 'cold'; }

  function renderSuspects() {
    var box = $('#suspects');
    if (!box) return;
    var list = arr(S.suspects);
    if (!list.length) {
      box.innerHTML = '<div class="empty-s">مفيش مرشح واضح لحد الآن. شغّل الفحص وسيب الإعلان يظهر، أو اضغط على أي تطبيق تشوف أدلته.</div>';
      return;
    }
    var html = '';
    list.forEach(function (s) {
      html += '<div class="suspect ' + (s.score >= 65 ? '' : 'watch') + '" data-pkg="' + esc(s.package) + '" title="اضغط تشوف كل الأدلة">' +
        '<span class="score-pill ' + scoreClass(s.score) + '">' + esc(s.score) + '</span>' +
        '<span class="sline"><span class="sname">' + esc(s.label) + '</span>' +
        '<span class="spkg ltr">' + esc(s.package) + '</span></span></div>';
    });
    box.innerHTML = html;
    $$('#suspects .suspect').forEach(function (el) {
      el.onclick = function () { openDossier(el.dataset.pkg); };
    });
  }

  function renderLimits() {
    var ul = $('#limitsList');
    if (!ul) return;
    var list = arr(S.limits);
    if (!list.length) { ul.innerHTML = ''; return; }
    var html = '';
    list.forEach(function (l) { html += '<li>' + esc(l) + '</li>'; });
    ul.innerHTML = html;
  }

  function chip(label, risk) {
    return '<span class="pchip' + (risk ? ' risk' : '') + '">' + esc(label) + '</span>';
  }

  function renderDossier(d) {
    var ins = d.install || {};
    var perms = d.perms || {};
    var act = d.activity || {};
    var use = d.usage || {};
    var st = d.stability || {};
    var html = '';
    html += '<div class="kv">' +
      '<div class="k">التطبيق</div><div class="v"><strong>' + esc(d.label) + '</strong></div>' +
      '<div class="k">معرف الحزمة</div><div class="v ltr">' + esc(d.package) + '</div>' +
      '<div class="k">الدرجة</div><div class="v"><span class="score-pill ' + scoreClass(d.score) + '">' + esc(d.score) + '</span> ' + esc(d.levelLabel) + '</div>' +
      '<div class="k">الحالة</div><div class="v">' + (d.enabled ? 'شغال' : 'مجمّد') + (d.isSystem ? ' — تطبيق نظام' : ' — تطبيق مستخدم') + '</div>' +
      '</div>';

    if (d.kb) {
      var kb = d.kb;
      html += '<div class="dsec"><h4>قاعدة معرفة الحزم</h4>' +
        '<div class="chips-line"><span class="kbtag ' + esc(kb.tier) + '">' + esc(kb.name) + '</span>' +
        '<span class="pchip">' + esc(kb.tierLabel) + '</span>' +
        (kb.confirmed ? '<span class="pchip ok">مصدر متأكد</span>' : '<span class="pchip risk">غير متأكد — راجع قبل التعطيل</span>') +
        '</div>' +
        '<div class="kv" style="margin-top:6px">' +
        '<div class="k">بتعمل إيه</div><div class="v">' + esc(kb.what) + '</div>' +
        '<div class="k">لو اتوقف</div><div class="v">' + esc(kb.breakIfDisabled || '—') + '</div>' +
        '<div class="k">المصدر</div><div class="v">' + esc(kb.source || '—') + '</div>' +
        '</div></div>';
    }

    html += '<div class="dsec"><h4>إزاي اتثبت على الجهاز</h4><div class="kv">' +
      '<div class="k">مصدر التثبيت</div><div class="v">' + esc(ins.installerLabel || '—') + (ins.sideloaded ? ' <span class="pchip risk">من بره المتجر</span>' : '') + '</div>' +
      '<div class="k">تاريخ أول تثبيت</div><div class="v ltr">' + esc(ins.firstInstall || '—') + (ins.daysSince >= 0 ? ' <span class="muted">(قبل ' + esc(ins.daysSince) + ' يوم)</span>' : '') + '</div>' +
      '<div class="k">بناء النظام</div><div class="v ltr">' + esc(ins.buildDate || '—') + '</div>' +
      '<div class="k">الفرق عن بناء النظام</div><div class="v">' + (ins.daysAfterBuild >= 0 ? (esc(ins.daysAfterBuild) + ' يوم بعد بناء النظام') : '—') + '</div>' +
      '<div class="k">مسار ملف الـAPK</div><div class="v ltr">' + esc(ins.codePath || '—') + '</div>' +
      '<div class="k">جوه صورة النظام؟</div><div class="v">' + (ins.inSystemImage ? 'أيوه' : 'لأ' + (ins.dataOnly ? ' (في /data/app)' : '')) + '</div>' +
      '<div class="k">targetSdk</div><div class="v ltr">' + esc(ins.targetSdk || '—') + (ins.targetSdk > 0 && ins.targetSdk <= 25 ? ' <span class="pchip risk">قديم جدًا</span>' : '') + '</div>' +
      '<div class="k">النسخة</div><div class="v ltr">' + esc(ins.versionName || '—') + (ins.debuggable ? ' <span class="pchip risk">DEBUGGABLE</span>' : '') + '</div>' +
      '</div></div>';

    html += '<div class="dsec"><h4>الصلاحيات الحساسة</h4><div class="chips-line">';
    var any = false;
    if (perms.overlay) { html += chip('الرسم فوق التطبيقات', true); any = true; }
    if (perms.accessibility) { html += chip('تسهيل استخدام', true); any = true; }
    if (perms.deviceAdmin) { html += chip('مشرف جهاز', true); any = true; }
    if (perms.notifListener) { html += chip('قارئ إشعارات', true); any = true; }
    if (perms.usageAccess) { html += chip('إحصاءات الاستخدام', true); any = true; }
    if (perms.dozeWhitelist) { html += chip('مستثنى من توفير البطارية', true); any = true; }
    if (!any) { html += '<span class="pchip ok">مفيش صلاحية حساسة من دول</span>'; }
    html += '</div><div class="muted" style="font-size:11.5px;margin-top:6px">إجمالي الصلاحيات الممنوحة: ' + esc(perms.count || 0) + '</div></div>';

    html += '<div class="dsec"><h4>اللي اتشاهد على الجهاز</h4><div class="kv">' +
      '<div class="k">ظهور في المقدمة</div><div class="v">' + esc(act.foregroundHits || 0) + ' مرة' + (act.lastSeen ? ' — آخر مرة ' + esc(act.lastSeen) : '') + '</div>' +
      '<div class="k">إعلانات اتلقطت</div><div class="v">' + esc(act.captures || 0) + (act.captures ? ' <span class="pchip risk">دليل مباشر</span>' : '') + '</div>' +
      '<div class="k">wake locks</div><div class="v">' + esc(use.wakeLockCount || 0) + ' مرة (' + esc(use.wakeLockMinutes || 0) + ' دقيقة)</div>' +
      '<div class="k">استهلاك البطارية</div><div class="v">' + esc(use.powerMah || 0) + ' مللي أمبير (تقديري)</div>' +
      '<div class="k">منبهات مسجلة</div><div class="v">' + esc(use.alarms || 0) + '</div>' +
      '<div class="k">أعطال</div><div class="v">' + (st.available ? (esc(st.anr || 0) + ' ANR / ' + esc(st.crash || 0) + ' كراش') : 'مش متاح') + '</div>' +
      (d.apk && d.apk.available ? '<div class="k">بصمة الـAPK</div><div class="v ltr" style="word-break:break-all">' + esc(d.apk.sha256) + '</div>' : '') +
      '</div></div>';

    html += '<div class="dsec"><h4>الأدلة واحدة واحدة</h4><table class="sig-table"><tbody>';
    arr(d.signals).forEach(function (s) {
      html += '<tr><td>' + esc(s.text) + '</td><td class="w' + (s.weight ? '' : ' zero') + '">' + (s.weight ? ('+' + esc(s.weight)) : '—') + '</td></tr>';
    });
    html += '</tbody></table></div>';

    if (arr(d.unknowns).length) {
      html += '<div class="dsec"><h4>حاجات مش قادر أشوفها في التطبيق ده</h4><ul class="unknowns">';
      arr(d.unknowns).forEach(function (u) { html += '<li>' + esc(u) + '</li>'; });
      html += '</ul></div>';
    }

    html += '<div class="note" style="margin-top:12px">الدرجة دي مجموع أوزان الأدلة، مش حكم نهائي. تطبيق متثبت مع النظام مش مشبوه لمجرد إنه متثبت مع النظام.</div>';

    var buttons = [];
    if (d.enabled) {
      buttons.push({ label: 'تجميد', cls: 'btn', close: false, onClick: function () { dossierAction(d.package, 'freeze'); } });
    } else {
      buttons.push({ label: 'فك التجميد', cls: 'btn', close: false, onClick: function () { dossierAction(d.package, 'unfreeze'); } });
    }
    buttons.push({ label: 'حذف (ينفع يترجع)', cls: 'btn danger', close: false, onClick: function () { dossierAction(d.package, 'uninstall'); } });
    buttons.push({ label: 'إضافة لقائمة الحظر', cls: 'btn', close: false, onClick: function () { dossierAction(d.package, 'block'); } });
    buttons.push({ label: 'إغلاق', cls: 'btn' });

    $('#modalTitle').textContent = 'ملف الأدلة — ' + d.label;
    $('#modalBody').innerHTML = html;
    var foot = $('#modalFoot');
    foot.innerHTML = '';
    buttons.forEach(function (b) {
      var el = document.createElement('button');
      el.className = b.cls || 'btn';
      el.textContent = b.label;
      el.onclick = function () { if (b.onClick) b.onClick(); else closeModal(); };
      foot.appendChild(el);
    });
  }

  async function openDossier(pkg) {
    openModal({
      title: 'ملف الأدلة',
      html: '<div class="empty">بقرا بيانات التطبيق من الجهاز...</div>',
      buttons: [{ label: 'إغلاق', cls: 'btn' }]
    });
    try {
      var r = await api('/api/evidence?package=' + encodeURIComponent(pkg) + '&hash=1');
      renderDossier(r.evidence);
    } catch (e) {
      $('#modalBody').innerHTML = '<div class="note bad">فشل قراءة الأدلة: ' + esc(e.message) + '</div>';
    }
  }

  async function dossierAction(pkg, action) {
    if (action === 'block') {
      try {
        await api('/api/blocklist', { packages: [pkg], mode: 'add' });
        toast('اتضاف لقائمة الحظر.', 'ok');
        closeModal();
        await reloadLog();
        refreshApps(false);
      } catch (e) { toast('فشل: ' + e.message, 'err'); }
      return;
    }
    if (action === 'uninstall') {
      confirmBox('تأكيد الحذف', '<p>هيتشال للمستخدم الحالي (<span class="ltr">pm uninstall --user 0</span>) وينفع ترجعه من تبويب «الملفات والاسترجاع».</p>', 'احذف', async function () {
        try {
          var r = await api('/api/apps/action', { packages: [pkg], action: 'uninstall' });
          var res = arr(r.results)[0] || {};
          toast(res.ok ? 'اتشال. ينفع ترجعه من تبويب الملفات.' : ('فشل: ' + (res.message || '')), res.ok ? 'ok' : 'err');
          closeModal();
          await reloadLog();
          refreshApps(false);
        } catch (e) { toast('فشل: ' + e.message, 'err'); }
      });
      return;
    }
    try {
      var r2 = await api('/api/apps/action', { packages: [pkg], action: action });
      var one = arr(r2.results)[0] || {};
      toast(one.ok ? (action === 'freeze' ? 'اتجمّد. ينفع تفك التجميد في أي وقت.' : 'اتفك تجميده.') : ('فشل: ' + (one.message || '')), one.ok ? 'ok' : 'err');
      closeModal();
      await reloadLog();
      refreshApps(false);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ التقاط الإعلان
  async function captureAd() {
    busy(true);
    try {
      var r = await api('/api/capture', {});
      if (r.ok && r.item) {
        toast('اتسجل: ' + r.item.label + ' كان على الشاشة دلوقتي.', 'ok');
        var html = '<p>التطبيق اللي كان على الشاشة وقت الالتقاط:</p>' +
          '<div class="kv"><div class="k">الاسم</div><div class="v">' + esc(r.item.label) + '</div>' +
          '<div class="k">الحزمة</div><div class="v ltr">' + esc(r.item.package) + '</div>' +
          '<div class="k">الوقت</div><div class="v ltr">' + esc(r.item.ts) + '</div></div>' +
          '<div class="note">الالتقاط ده بيبقى أقوى دليل في التقرير: التطبيق ده هو اللي كان شغال على الشاشة وقت ما شفت الإعلان.</div>' +
          '<img src="/api/screen?t=' + Date.now() + '" style="max-width:100%;border:1px solid #dde3e9;border-radius:8px;margin-top:8px" alt="شاشة الجهاز">';
        openModal({ title: 'اتسجل الالتقاط', html: html, buttons: [{ label: 'تمام', cls: 'btn' }] });
        await reloadLog();
        refreshApps(false);
      } else {
        toast(r.error || 'مش قادر أحدد التطبيق اللي على الشاشة.', 'err');
      }
    } catch (e) {
      toast('فشل الالتقاط: ' + e.message, 'err');
    } finally {
      busy(false);
      renderActions();
    }
  }

  async function exportInventory() {
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    busy(true);
    try {
      var r = await api('/api/inventory', { csv: true });
      var html = '<p>اتصدّر جرد الحزم من الجهاز: <strong>' + esc(r.count) + '</strong> حزمة.</p>' +
        '<div class="kv">' +
        '<div class="k">الملف</div><div class="v ltr" style="word-break:break-all">' + esc(r.path) + '</div>' +
        (r.csv ? '<div class="k">نسخة CSV</div><div class="v ltr" style="word-break:break-all">' + esc(r.csv) + '</div>' : '') +
        '<div class="k">الجهاز</div><div class="v">' + esc((r.device || {}).brand || '') + ' ' + esc((r.device || {}).model || '') + ' — أندرويد ' + esc((r.device || {}).android || '') + '</div>' +
        '</div>' +
        '<div class="note">الملف فيه أسماء الحزم والنسخ والشركة وإصدار أندرويد بس. مفيش أسماء حسابات ولا رسايل ولا ملفات ولا أي حاجة شخصية.</div>';
      openModal({ title: 'تصدير قائمة الحزم', html: html, buttons: [{ label: 'تمام', cls: 'btn' }] });
      await reloadLog();
    } catch (e) {
      toast('فشل التصدير: ' + e.message, 'err');
    } finally {
      busy(false);
      renderActions();
    }
  }

  // ------------------------------------------------------------------ فحص AI
  function aiProviderHint(p) {
    if (p === 'gemini') return 'https://generativelanguage.googleapis.com';
    return 'https://api.openai.com/v1';
  }

  function renderAiSettings() {
    var box = $('#aiSettingsBody');
    if (!box) return;
    var st = S.aiSettings || {};
    var provider = st.provider || 'gemini';
    var html = '';
    html += '<div class="ai-field"><label>المزوّد</label><select id="aiProvider">' +
      '<option value="gemini"' + (provider === 'gemini' ? ' selected' : '') + '>جوجل Gemini</option>' +
      '<option value="openai"' + (provider === 'openai' ? ' selected' : '') + '>OpenAI-compatible (OpenAI / Groq / OpenRouter / سيرفر محلي)</option>' +
      '</select></div>';
    html += '<div class="ai-field"><label>العنوان (Base URL)</label><input type="text" id="aiBase" class="ltr" value="' + esc(st.baseUrl || aiProviderHint(provider)) + '"></div>';
    html += '<div class="ai-field"><label>اسم الموديل</label><input type="text" id="aiModel" class="ltr" value="' + esc(st.model || 'gemini-3.8-flash') + '"></div>';
    html += '<div class="ai-field"><label>المفتاح (بيتحفظ على الكمبيوتر بس)</label><input type="password" id="aiKey" class="ltr" placeholder="' + (st.hasKey ? '•••••• محفوظ — سيب المكان فاضي لو مش عايز تغيّره' : 'الصق المفتاح هنا') + '"></div>';
    html += '<div class="ai-actions">' +
      '<button class="btn primary tiny" id="aiSave">حفظ</button>' +
      '<button class="btn tiny" id="aiTest">جرّب الاتصال</button>' +
      (st.hasKey ? '<button class="btn tiny ghost" id="aiClearKey">مسح المفتاح</button>' : '') +
      '</div>';
    html += '<div class="ai-status' + (st.hasKey ? ' ok' : '') + '" id="aiStatus">' +
      (st.hasKey ? 'المفتاح محفوظ. اضغط «جرّب الاتصال» للتأكد إنه شغال.' : 'مفيش مفتاح لسه. من غيره فحص AI مش هيشتغل، وباقي الأداة شغالة عادي.') +
      '</div>';
    html += '<div id="aiModels"></div>';
    box.innerHTML = html;

    $('#aiSave').onclick = saveAiSettings;
    $('#aiTest').onclick = testAi;
    var clr = $('#aiClearKey');
    if (clr) clr.onclick = clearAiKey;
    $('#aiProvider').onchange = function () {
      var p = this.value;
      $('#aiBase').value = aiProviderHint(p);
      $('#aiModel').value = (p === 'gemini') ? 'gemini-3.8-flash' : 'gpt-4o-mini';
    };
  }

  async function saveAiSettings() {
    var body = {
      provider: $('#aiProvider').value,
      baseUrl: $('#aiBase').value.trim(),
      model: $('#aiModel').value.trim()
    };
    var k = $('#aiKey').value.trim();
    if (k) body.apiKey = k;
    try {
      var r = await api('/api/ai/settings', body);
      S.aiSettings = r.settings || {};
      renderAiSettings();
      toast('اتحفظت الإعدادات.', 'ok');
      await reloadLog();
    } catch (e) { toast('فشل الحفظ: ' + e.message, 'err'); }
  }

  async function clearAiKey() {
    try {
      var r = await api('/api/ai/settings', { clearKey: true });
      S.aiSettings = r.settings || {};
      renderAiSettings();
      toast('اتمسح المفتاح من الكمبيوتر.', 'ok');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function testAi() {
    var box = $('#aiStatus');
    box.className = 'ai-status';
    box.textContent = 'بجرب الاتصال...';
    try {
      var r = await apiRaw('/api/ai/test', {});
      if (r.ok) {
        box.className = 'ai-status ok';
        box.textContent = r.message || 'الاتصال شغال.';
      } else {
        box.className = 'ai-status err';
        box.innerHTML = esc(r.message || 'فشل الاتصال.') + (r.providerText ? '<div class="raw">' + esc(r.providerText) + '</div>' : '');
      }
      var models = arr(r.models);
      var mbox = $('#aiModels');
      if (models.length) {
        var html = '<div class="muted" style="font-size:11.5px;margin-top:8px">موديلات متاحة (اضغط تختار):</div><div class="model-list">';
        models.slice(0, 24).forEach(function (m) {
          html += '<span class="model-chip" data-m="' + esc(m) + '">' + esc(m) + '</span>';
        });
        html += '</div>';
        mbox.innerHTML = html;
        $$('#aiModels .model-chip').forEach(function (c) {
          c.onclick = function () { $('#aiModel').value = c.dataset.m; toast('اختارت ' + c.dataset.m + ' — اضغط حفظ.', 'ok'); };
        });
      }
    } catch (e) {
      box.className = 'ai-status err';
      box.textContent = 'فشل: ' + e.message;
    }
  }

  function verdictTag(level, text) {
    return '<span class="vtag ' + esc(level || 'unclear') + '">' + esc(text || '—') + '</span>';
  }

  function renderAiResults() {
    var box = $('#aiResultsBody');
    if (!box) return;
    var res = S.aiResults || {};
    var keys = Object.keys(res);
    $('#aiCount').textContent = keys.length ? ('(' + keys.length + ')') : '';
    if (!keys.length) {
      box.innerHTML = '<div class="empty">لسه مفيش نتايج. اضغط «ابدأ فحص AI» من العمليات على اليمين.</div>';
      return;
    }
    var html = '';
    keys.forEach(function (p) {
      var r = res[p] || {};
      html += '<div class="ai-res"><div class="rhead">' +
        '<span class="rname">' + esc(r.label || p) + '</span>' +
        verdictTag(r.level, r.verdict) +
        '<span class="muted" style="font-size:11px">ثقة: ' + esc(r.confidence || '—') + '</span>' +
        '<span class="muted ltr" style="font-size:10.5px">' + esc(p) + '</span>' +
        '</div>';
      if (arr(r.reasons).length) {
        html += '<ul>';
        arr(r.reasons).forEach(function (x) { html += '<li>' + esc(x) + '</li>'; });
        html += '</ul>';
      }
      if (r.action) html += '<div class="rmeta">الخطوة المقترحة: ' + esc(r.action) + '</div>';
      if (r.whatWouldChange) html += '<div class="rmeta">اللي هيغيّر الحكم: ' + esc(r.whatWouldChange) + '</div>';
      html += '<div class="rmeta">رأي ' + esc(r.provider || '') + ' / ' + esc(r.model || '') + ' — ' + esc(r.ts || '') + '</div>';
      html += '</div>';
    });
    box.innerHTML = html;
  }

  async function loadAi() {
    try {
      var r = await api('/api/ai/results');
      S.aiSettings = r.settings || {};
      S.aiResults = r.results || {};
      renderAiSettings();
      renderAiResults();
    } catch (e) { toast('مش قادر أقرا إعدادات فحص AI: ' + e.message, 'err'); }
  }

  function aiCandidates() {
    var sel = selectedList();
    if (sel.length) return sel.slice(0, 12);
    var list = arr(S.suspects).map(function (s) { return s.package; });
    if (list.length) return list.slice(0, 8);
    var sorted = S.apps.slice().sort(function (a, b) { return (b.score || 0) - (a.score || 0); });
    return sorted.slice(0, 5).map(function (a) { return a.package; });
  }

  async function runAiScan() {
    if (S.aiRunning) { toast('الفحص شغال بالفعل.', 'warn'); return; }
    if (!S.aiSettings || !S.aiSettings.hasKey) {
      toast('محتاج مفتاح الأول. الصقه في تبويب فحص AI.', 'warn');
      setTab('ai');
      return;
    }
    var pkgs = aiCandidates();
    if (!pkgs.length) { toast('مفيش تطبيقات محددة.', 'warn'); return; }
    S.aiRunning = true;
    busy(true);
    renderActions();
    var done = 0;
    for (var i = 0; i < pkgs.length; i++) {
      var box = $('#aiResultsBody');
      if (box) box.innerHTML = '<div class="empty">بفحص ' + esc(done) + ' من ' + esc(pkgs.length) + '... التطبيق الحالي: <span class="ltr">' + esc(pkgs[i]) + '</span></div>';
      try {
        var r = await apiRaw('/api/ai/analyze', { package: pkgs[i] });
        if (r.ok && r.result) {
          S.aiResults[pkgs[i]] = r.result;
        } else if (r.needsKey) {
          toast(r.error, 'warn');
          break;
        } else {
          toast('فشل ' + pkgs[i] + ': ' + (r.error || ''), 'err');
          var mbox = $('#aiResultsBody');
          if (mbox) mbox.innerHTML = '<div class="ai-status err">' + esc(r.error || 'فشل') + (r.providerText ? '<div class="raw">' + esc(r.providerText) + '</div>' : '') + '</div>';
          renderAiResults();
          break;
        }
      } catch (e) {
        toast('فشل ' + pkgs[i] + ': ' + e.message, 'err');
        break;
      }
      done++;
      renderAiResults();
    }
    S.aiRunning = false;
    busy(false);
    renderActions();
    if (done) toast('فحص AI خلص لـ ' + done + ' تطبيق. ده رأي موديل مش دليل.', 'ok');
  }

  async function clearAi() {
    try {
      await api('/api/ai/clear', {});
      S.aiResults = {};
      renderAiResults();
      toast('اتمسحت النتايج.', 'ok');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }


  // ------------------------------------------------------------------ فحص الجهاز (قبل/بعد)
  var DIAG_STATUS_AR = { pass: 'سليم', warn: 'تحذير', fail: 'عطل', na: 'مش مقيس' };

  function diagRun() {
    if (!S.diag) return null;
    return S.diag[S.diagPhase] || null;
  }

  function renderDiag() {
    var d = S.diag;
    if (!d) return;
    $('#woNumber').textContent = d.workOrder || '';
    var setIf = function (sel, v) {
      var el = $(sel);
      if (el && document.activeElement !== el) el.value = v || '';
    };
    setIf('#woCustomer', d.customer);
    setIf('#woPhone', d.phone);
    setIf('#woTech', d.technician);
    setIf('#woProblem', d.problem);
    setIf('#woCondition', d.condition);
    var st = [];
    if (d.before) st.push('قبل: ' + (d.before.ts || ''));
    if (d.after) st.push('بعد: ' + (d.after.ts || ''));
    $('#woState').textContent = st.length ? st.join(' — ') : 'مفيش فحص مسجل على أمر الشغل ده.';
    $$('#diagTabs .dtab').forEach(function (b) { b.classList.toggle('active', b.dataset.phase === S.diagPhase); });
    var run = diagRun();
    var sum = $('#diagSum');
    if (!run) {
      sum.innerHTML = '';
      $('#diagSections').innerHTML = '<div class="empty">' + (S.diagPhase === 'after' ? 'لسه مفيش فحص بعد الصيانة.' : 'لسه مفيش فحص قبل الصيانة.') + '</div>';
      $('#manualCount').textContent = '';
      $('#manualList').innerHTML = '<div class="empty">سجّل الفحص الأول، وبعدها سجّل نتيجة كل اختبار.</div>';
      return;
    }
    var c = run.counts || {};
    sum.innerHTML =
      '<span class="dsum ok">سليم: ' + (c.pass || 0) + '</span>' +
      '<span class="dsum warn">تحذير: ' + (c.warn || 0) + '</span>' +
      '<span class="dsum bad">عطل: ' + (c.fail || 0) + '</span>' +
      '<span class="dsum na">مش مقيس: ' + (c.na || 0) + '</span>' +
      '<span class="dsum time ltr">' + esc(run.ts || '') + '</span>';

    var groups = [];
    var byKey = {};
    arr(run.checks).forEach(function (ch) {
      var k = ch.section || '—';
      if (!byKey[k]) { byKey[k] = { name: k, rows: [] }; groups.push(byKey[k]); }
      byKey[k].rows.push(ch);
    });
    var html = '';
    groups.forEach(function (g) {
      var bad = g.rows.filter(function (r) { return r.status === 'fail'; }).length;
      var warn = g.rows.filter(function (r) { return r.status === 'warn'; }).length;
      var tag = bad ? '<span class="dsum bad">' + bad + ' عطل</span>' : (warn ? '<span class="dsum warn">' + warn + ' تحذير</span>' : '<span class="dsum ok">تمام</span>');
      html += '<div class="diag-sec"><div class="diag-sec-head"><span>' + esc(g.name) + '</span>' + tag + '</div>';
      g.rows.forEach(function (r) {
        html += '<div class="diag-row ' + esc(r.status) + '">' +
          '<span class="dlabel">' + esc(r.label) + '</span>' +
          '<span class="dval">' + esc(r.value) + '</span>' +
          '<span class="dpill ' + esc(r.status) + '">' + esc(DIAG_STATUS_AR[r.status] || r.status) + '</span>' +
          (r.detail ? '<span class="ddetail">' + esc(r.detail) + '</span>' : '') +
          '</div>';
      });
      html += '</div>';
    });
    $('#diagSections').innerHTML = html || '<div class="empty">الفحص مرجّعش بنود.</div>';
    renderManual();
  }

  function renderManual() {
    var run = diagRun();
    var box = $('#manualList');
    var defs = arr(S.diagManualDefs);
    if (!defs.length) { box.innerHTML = '<div class="empty">مفيش تعريف للاختبارات.</div>'; return; }
    if (!run) {
      $('#manualCount').textContent = '';
      box.innerHTML = '<div class="empty">سجّل الفحص الأول، وبعدها سجّل نتيجة كل اختبار.</div>';
      return;
    }
    var man = run.manual || {};
    var done = 0;
    var html = '';
    defs.forEach(function (d) {
      var v = man[d.id] || 'na';
      if (v === 'pass' || v === 'fail') done++;
      html += '<div class="manual-row" data-id="' + esc(d.id) + '">' +
        '<div class="manual-txt"><b>' + esc(d.label) + '</b><span>' + esc(d.hint) + '</span></div>' +
        '<div class="manual-btns">' +
        '<button class="mbtn ok' + (v === 'pass' ? ' on' : '') + '" data-v="pass">نجح</button>' +
        '<button class="mbtn bad' + (v === 'fail' ? ' on' : '') + '" data-v="fail">فشل</button>' +
        '<button class="mbtn' + (v === 'na' ? ' on' : '') + '" data-v="na">مااتعملش</button>' +
        '</div></div>';
    });
    box.innerHTML = html;
    $('#manualCount').textContent = '(' + done + ' من ' + defs.length + ')';
    $$('#manualList .mbtn').forEach(function (b) {
      b.onclick = function () {
        var id = b.parentNode.parentNode.dataset.id;
        setManual(id, b.dataset.v);
      };
    });
  }

  async function loadDiag() {
    try {
      var r = await api('/api/diag/session');
      S.diag = r.session;
      S.diagManualDefs = arr(r.manualDefs);
      if (S.diag && !S.diag[S.diagPhase]) S.diagPhase = (S.diag.before ? 'before' : (S.diag.after ? 'after' : S.diagPhase));
      renderDiag();
    } catch (e) {
      $('#diagSections').innerHTML = '<div class="empty">' + esc(e.message) + '</div>';
    }
  }

  async function runDiag(phase) {
    if (S.diagBusy) return;
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    S.diagBusy = true;
    renderActions();
    $('#diagState').textContent = 'بيفحص الجهاز…';
    try {
      var r = await api('/api/diag/run', { phase: phase });
      S.diag = r.session;
      S.diagPhase = phase;
      renderDiag();
      await reloadLog();
      var c = (r.run && r.run.counts) || {};
      $('#diagState').textContent = 'خلص: ' + (c.pass || 0) + ' سليم، ' + (c.fail || 0) + ' عطل.';
      toast('الفحص خلص: ' + (c.pass || 0) + ' سليم، ' + (c.warn || 0) + ' تحذير، ' + (c.fail || 0) + ' عطل، ' + (c.na || 0) + ' مش مقيس.', (c.fail ? 'warn' : 'ok'));
    } catch (e) {
      $('#diagState').textContent = 'فشل: ' + e.message;
      toast('الفحص فشل: ' + e.message, 'err');
    }
    S.diagBusy = false;
    renderActions();
  }

  async function setManual(id, val) {
    try {
      var r = await api('/api/diag/manual', { phase: S.diagPhase, id: id, value: val });
      S.diag = r.session;
      renderDiag();
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function saveWorkOrder(silent) {
    var payload = {
      customer: $('#woCustomer').value,
      phone: $('#woPhone').value,
      technician: $('#woTech').value,
      problem: $('#woProblem').value,
      condition: $('#woCondition').value
    };
    try {
      var r = await api('/api/diag/workorder', payload);
      S.diag = r.session;
      renderDiag();
      if (!silent) toast('اتحفظت بيانات أمر الشغل.', 'ok');
      return true;
    } catch (e) { toast('فشل الحفظ: ' + e.message, 'err'); return false; }
  }

  async function newWorkOrder() {
    if (!confirm('أمر شغل جديد معناه إن الفحصين اللي مسجلين هيتمسحوا من الشاشة. تحفظ تقرير الأول؟')) return;
    try {
      var r = await api('/api/diag/reset', {});
      S.diag = r.session;
      S.diagPhase = 'before';
      renderDiag();
      toast('أمر شغل جديد: ' + (r.session && r.session.workOrder), 'ok');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function exportDiag() {
    if (!S.diag) { toast('مفيش جلسة فحص.', 'warn'); return; }
    await saveWorkOrder(true);
    try {
      $('#diagState').textContent = 'بيولّد التقرير…';
      var r = await api('/api/diag/report', {});
      await reloadLog();
      if (r.pdfOk && r.pdfUrl) {
        $('#diagState').textContent = 'التقرير اتولد: ' + r.pdfFile;
        window.open(r.pdfUrl, '_blank');
        toast('تقرير PDF اتولد واتفتح.', 'ok');
      } else {
        $('#diagState').textContent = 'التقرير HTML اتولد، و PDF لأ: ' + (r.pdfError || '');
        window.open(r.url, '_blank');
        toast('التقرير اتولد HTML. PDF محتاج Edge أو Chrome على الكمبيوتر.', 'warn');
      }
    } catch (e) {
      $('#diagState').textContent = 'فشل: ' + e.message;
      toast('فشل التقرير: ' + e.message, 'err');
    }
  }

  // ------------------------------------------------------------------ وضع الديسكتوب
  function fmtNum(v, unit) { return (v === '' || v === null || v === undefined) ? '—' : (v + (unit || '')); }

  function renderDeskState() {
    var d = S.desk || {};
    var sc = d.scrcpy || {};
    $('#mirrorVer').textContent = sc.found ? ('scrcpy ' + (sc.version || '')) : '';
    var el = $('#mirrorState');
    if (!sc.found) {
      el.textContent = 'scrcpy مش موجود.';
      $('#mirrorMissing').classList.remove('hidden');
    } else {
      $('#mirrorMissing').classList.add('hidden');
      el.textContent = sc.running ? 'المرآة شغالة.' : 'المرآة مقفولة.';
    }
    renderStats();
  }

  function renderStats() {
    var s = S.deskStats;
    var box = $('#statsGrid');
    if (!s || s.ok === false) {
      box.innerHTML = '<div class="empty">وصّل جهاز عشان تظهر الأرقام.</div>';
      $('#statsTs').textContent = '';
      return;
    }
    $('#statsTs').textContent = s.ts ? ('آخر قراءة ' + s.ts) : '';
    var b = s.battery || {}, m = s.mem || {}, st = s.storage || {}, th = s.thermal || {}, sc = s.screen || {}, n = s.net || {}, cp = s.cpu || {};
    var cards = [
      { k: 'البطارية', v: fmtNum(b.level, '%'), s: b.status || '' },
      { k: 'حرارة البطارية', v: fmtNum(b.temp, ' °م'), s: th.max ? ('أعلى حرارة نظام: ' + th.max + ' °م') : '' },
      { k: 'الجهد والتيار', v: fmtNum(b.voltage, ' فولت'), s: b.current ? (b.current + ' مللي أمبير') : '' },
      { k: 'الذاكرة', v: fmtNum(m.pct, '%'), s: (m.used && m.total) ? (m.used + ' من ' + m.total + ' جيجا') : '' },
      { k: 'المساحة الفاضية', v: fmtNum(st.free, ' جيجا'), s: st.total ? ('من ' + st.total + ' جيجا') : '' },
      { k: 'حمل المعالج', v: fmtNum(cp.load, ''), s: cp.cores ? (cp.cores + ' أنوية') : '' },
      { k: 'الشاشة', v: (sc.on || '—'), s: sc.size || '' },
      { k: 'الواي فاي', v: (n.ip || '—'), s: '' },
      { k: 'مدة التشغيل', v: (s.uptime || '—'), s: '' }
    ];
    var html = '';
    cards.forEach(function (c) {
      html += '<div class="stat"><span class="sk">' + esc(c.k) + '</span><span class="sv">' + esc(c.v) + '</span>' + (c.s ? '<span class="ss">' + esc(c.s) + '</span>' : '') + '</div>';
    });
    box.innerHTML = html;
  }

  var TG_DEFS = [
    { name: 'wifi', label: 'الواي فاي' },
    { name: 'data', label: 'بيانات الموبايل' },
    { name: 'bluetooth', label: 'البلوتوث' },
    { name: 'airplane', label: 'وضع الطيران' },
    { name: 'night', label: 'الوضع الليلي' },
    { name: 'rotate', label: 'الدوران التلقائي' },
    { name: 'stayon', label: 'الشاشة تفضل شغالة' },
    { name: 'screen', label: 'قفل/فتح الشاشة' },
    { name: 'screenshot', label: 'لقطة شاشة' }
  ];

  function renderToggles() {
    var html = '';
    TG_DEFS.forEach(function (t) {
      html += '<button class="tgbtn" data-name="' + esc(t.name) + '">' + esc(t.label) + '</button>';
    });
    var box = $('#tgGrid');
    box.innerHTML = html;
    $$('#tgGrid .tgbtn').forEach(function (b) {
      b.onclick = function () { deskToggle(b.dataset.name, 'on'); };
    });
  }

  function renderDeskApps() {
    var q = ($('#deskAppSearch').value || '').trim().toLowerCase();
    var list = arr(S.deskApps);
    $('#deskAppsCount').textContent = '(' + list.length + ')';
    var html = '';
    var shown = 0;
    list.forEach(function (a) {
      if (q && (a.package + ' ' + a.label).toLowerCase().indexOf(q) === -1) return;
      if (shown >= 200) return;
      shown++;
      html += '<div class="dapp" data-pkg="' + esc(a.package) + '"><span class="dname">' + esc(a.label || a.package) + '</span>' +
        '<span class="dpkg ltr">' + esc(a.package) + '</span></div>';
    });
    if (!html) { html = '<div class="empty">مفيش نتايج.</div>'; }
    $('#deskAppsList').innerHTML = html;
    $$('#deskAppsList .dapp').forEach(function (el) {
      el.onclick = function () { deskLaunch(el.dataset.pkg); };
    });
  }

  function renderFiles() {
    $('#fmPath').textContent = S.fmPath;
    var items = arr(S.fmItems);
    if (!items.length) { $('#fmList').innerHTML = '<div class="empty">الفولدر فاضي.</div>'; return; }
    var html = '';
    items.forEach(function (it) {
      html += '<div class="fm-row' + (it.isDir ? ' dir' : '') + '" data-path="' + esc(it.path) + '" data-dir="' + (it.isDir ? '1' : '0') + '">' +
        '<span class="fm-ico">' + (it.isDir ? '📁' : '📄') + '</span>' +
        '<span class="fm-name">' + esc(it.name) + '</span>' +
        '<span class="fm-size">' + esc(it.sizeText || '') + '</span>' +
        '<span class="fm-date ltr">' + esc(it.date || '') + '</span>' +
        '<span class="fm-act">' + (it.isDir ? '' : '<button class="btn tiny" data-act="pull">تنزيل</button>') +
        '<button class="btn tiny danger" data-act="rm">مسح</button></span>' +
        '</div>';
    });
    $('#fmList').innerHTML = html;
    $$('#fmList .fm-row').forEach(function (row) {
      var p = row.dataset.path;
      if (row.dataset.dir === '1') {
        row.onclick = function (e) { if (e.target.tagName !== 'BUTTON') deskFiles(p); };
      }
      $$('#fmList .fm-row').forEach(function () { });
      row.querySelectorAll('button').forEach(function (b) {
        b.onclick = function (e) {
          e.stopPropagation();
          if (b.dataset.act === 'pull') deskPull(p);
          if (b.dataset.act === 'rm') deskRemove(p);
        };
      });
    });
  }

  async function loadDesk() {
    renderToggles();
    await deskState();
    deskStats();
    deskApps(false);
    deskFiles(S.fmPath);
    if (!S.deskTimer) {
      S.deskTimer = setInterval(function () {
        if (S.tab === 'desk') deskStats();
      }, 4000);
    }
  }

  async function deskState() {
    try {
      var r = await api('/api/desk/state');
      S.desk = r;
      renderDeskState();
    } catch (e) { $('#mirrorState').textContent = e.message; }
  }

  async function deskStats() {
    if (!S.status || !S.status.selected) { S.deskStats = null; renderStats(); return; }
    try {
      S.deskStats = await api('/api/desk/stats');
      renderStats();
    } catch (e) { }
  }

  async function deskApps(force) {
    if (!S.status || !S.status.selected) return;
    if (S.deskApps.length && !force) { renderDeskApps(); return; }
    try {
      var r = await api('/api/desk/apps');
      S.deskApps = arr(r.apps);
      renderDeskApps();
    } catch (e) { $('#deskAppsList').innerHTML = '<div class="empty">' + esc(e.message) + '</div>'; }
  }

  async function deskLaunch(pkg) {
    try {
      await api('/api/desk/launch', { package: pkg });
      toast('اتفتح على الجهاز.', 'ok');
    } catch (e) { toast('مقدرتش أفتحه: ' + e.message, 'err'); }
  }

  async function deskToggle(name, value) {
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    try {
      var r = await api('/api/desk/toggle', { name: name, value: value });
      if (r.warning) toast('اتنفذ مع تحذير: ' + r.warning, 'warn');
      else if (name === 'screenshot' && r.url) { window.open(r.url, '_blank'); toast('اللقطة اتفتحت في تاب جديد.', 'ok'); }
      else toast('اتنفذ.', 'ok');
      await reloadLog();
      setTimeout(deskStats, 700);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function mirrorAction(action) {
    try {
      var opts = {
        maxSize: parseInt($('#mirrorQuality').value, 10) || 1280,
        bitrate: '8M',
        audio: $('#mirrorAudio').checked,
        turnScreenOff: $('#mirrorOff').checked
      };
      var r = await api('/api/desk/mirror', { action: action, options: opts });
      await deskState();
      await reloadLog();
      if (action === 'stop') { toast('المرآة اتقفلت.', 'ok'); return; }
      toast(r.running ? 'المرآة شغالة في نافذة على الكمبيوتر.' : (r.message || 'المرآة شغالة.'), 'ok');
    } catch (e) {
      toast(e.message, 'err');
      await deskState();
    }
  }

  async function deskFiles(path) {
    if (!S.status || !S.status.selected) { $('#fmList').innerHTML = '<div class="empty">مفيش جهاز موصول.</div>'; return; }
    try {
      var r = await api('/api/desk/files', { path: path || '/sdcard' });
      S.fmPath = r.path;
      S.fmParent = r.parent;
      S.fmItems = arr(r.items);
      renderFiles();
    } catch (e) {
      $('#fmList').innerHTML = '<div class="empty">' + esc(e.message) + '</div>';
    }
  }

  async function deskPull(path) {
    try {
      var r = await api('/api/desk/pull', { path: path });
      toast(r.message || 'اتنزّل.', 'ok');
      await reloadLog();
    } catch (e) { toast('فشل التنزيل: ' + e.message, 'err'); }
  }

  async function deskUpload() {
    try {
      var r = await api('/api/file/browse', { mode: 'file' });
      var list = arr(r.paths);
      if (!list.length && r.path) list = [r.path];
      if (!list.length) return;
      var up = await api('/api/desk/push', { localPath: list[0], remoteDir: S.fmPath });
      toast(up.message || 'اترفع.', 'ok');
      await reloadLog();
      deskFiles(S.fmPath);
    } catch (e) { toast('فشل الرفع: ' + e.message, 'err'); }
  }

  async function deskMkdir() {
    var name = prompt('اسم الفولدر الجديد:');
    if (!name) return;
    var p = (S.fmPath === '/' ? '' : S.fmPath) + '/' + name.replace(/[\/\\]/g, '');
    try {
      await api('/api/desk/mkdir', { path: p });
      await reloadLog();
      deskFiles(S.fmPath);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function deskRemove(path) {
    if (!confirm('مسح ' + path + ' من الجهاز؟ مش هيرجع.')) return;
    try {
      await api('/api/desk/remove', { path: path });
      await reloadLog();
      deskFiles(S.fmPath);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }



  // ------------------------------------------------------------------ سجل الإعلانات (مقيس/مستنتج)
  function renderEvidence(items) {
    var list = arr(items);
    $('#evCount').textContent = '(' + list.length + ')';
    if (!list.length) { $('#evList').innerHTML = '<div class="empty">لسه مفيش سجل. شغّل الفحص وسيب التطبيقات تفتح.</div>'; return; }
    var html = '';
    list.slice(0, 80).forEach(function (r) {
      var cls = r.kind === 'measured' ? 'measured' : 'inferred';
      html += '<div class="ev-row ' + cls + '">' +
        '<span class="ev-time ltr">' + esc(r.ts || '—') + '</span>' +
        '<span class="ev-app"><b>' + esc(r.label || r.package) + '</b><i class="ltr">' + esc(r.package) + '</i></span>' +
        '<span class="ev-kind">' + esc(r.kindAr) + '</span>' +
        '<span class="ev-basis">' + esc(r.basis) + '</span>' +
        '<span class="ev-act"><button class="btn tiny" data-pkg="' + esc(r.package) + '" data-act="freeze">تجميد</button>' +
        '<button class="btn tiny danger" data-pkg="' + esc(r.package) + '" data-act="block">حظر</button></span>' +
        '</div>';
    });
    $('#evList').innerHTML = html;
    $$('#evList button').forEach(function (b) {
      b.onclick = function () {
        var pkg = b.dataset.pkg;
        if (b.dataset.act === 'freeze') singleAppAction(pkg, 'freeze');
        else singleAppAction(pkg, 'block');
      };
    });
  }


  async function singleAppAction(pkg, action) {
    try {
      var r = await api('/api/apps/action', { packages: [pkg], action: action });
      var res = arr(r.results)[0] || {};
      toast((res.ok ? 'اتنفذ على ' : 'فشل على ') + pkg, res.ok ? 'ok' : 'err');
      await reloadLog();
      loadEvidence();
      refreshApps(false);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  async function loadEvidence() {
    try {
      var r = await api('/api/scan/evidence');
      renderEvidence(r.items);
    } catch (e) {
      $('#evList').innerHTML = '<div class="empty">' + esc(e.message) + '</div>';
    }
  }

  // ------------------------------------------------------------------ تحديثات سامسونج
  async function loadSamsung() {
    try {
      var r = await api('/api/samsung/update');
      if (!r.isSamsung) {
        $('#samState').textContent = 'الجهاز مش سامسونج';
        $('#samOff').disabled = true;
        $('#samOn').disabled = true;
        return;
      }
      $('#samState').textContent = r.otaDisabled ? 'التحديث التلقائي مقفول' : 'التحديث التلقائي شغال';
    } catch (e) { $('#samState').textContent = e.message; }
  }

  async function setSamsung(mode) {
    try {
      var r = await api('/api/samsung/update', { mode: mode });
      var okN = arr(r.steps).filter(function (s) { return s.ok; }).length;
      $('#samNote').textContent = okN + ' من ' + arr(r.steps).length + ' خطوة نجحت.';
      await loadSamsung();
      await reloadLog();
      toast(mode === 'off' ? 'التحديث التلقائي اتقفل.' : 'التحديث التلقائي اتفتح.', 'ok');
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ XAPK
  async function installXapk() {
    try {
      var r = await api('/api/file/browse', { mode: 'file' });
      var list = arr(r.paths);
      if (!list.length && r.path) list = [r.path];
      if (!list.length) return;
      $('#xapkState').textContent = 'بيثبت…';
      var res = await api('/api/apk/install-xapk', { path: list[0] });
      $('#xapkState').textContent = (res.ok ? 'اتثبت' : 'فشل') + (res.obbNote ? (' — ' + res.obbNote) : '');
      toast(res.ok ? 'الحزمة اتثبتت (' + res.apkCount + ' ملف).' : ('فشل: ' + res.message), res.ok ? 'ok' : 'err');
      await reloadLog();
      refreshApps(false);
    } catch (e) { toast('فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ التطبيق المساعد
  async function openCompanion() {
    try {
      $('#compState').textContent = 'بيفتح المسار…';
      var r = await api('/api/companion/link', { port: 8787 });
      var box = $('#compLink');
      box.classList.remove('hidden');
      box.innerHTML = '<div class="comp-url ltr">' + esc(r.url) + '</div><p class="tool-note">' + esc(r.note) + '</p>';
      $('#compState').textContent = 'المسار اتفتح. افتح اللينك في متصفح الموبايل.';
      toast('المسار اتفتح. اللينك في الكارت.', 'ok');
    } catch (e) {
      $('#compState').textContent = e.message;
      toast(e.message, 'err');
    }
  }

  // ------------------------------------------------------------------ النسخ والاستعادة
  var BK_LABELS = { apps: 'التطبيقات', contacts: 'جهات الاتصال', sms: 'الرسائل', calls: 'سجل المكالمات' };

  function bkPick() {
    var items = [];
    if ($('#bkApps').checked) items.push('apps');
    if ($('#bkContacts').checked) items.push('contacts');
    if ($('#bkSms').checked) items.push('sms');
    if ($('#bkCalls').checked) items.push('calls');
    return items;
  }

  function bkRestorePick() {
    var items = [];
    if ($('#bkRApps').checked) items.push('apps');
    if ($('#bkRContacts').checked) items.push('contacts');
    if ($('#bkRSms').checked) items.push('sms');
    if ($('#bkRCalls').checked) items.push('calls');
    return items;
  }

  function renderBkResults(box, results) {
    var html = '';
    Object.keys(results || {}).forEach(function (k) {
      var r = results[k] || {};
      var cls = r.ok ? 'ok' : (r.needsPhone ? 'warn' : 'bad');
      html += '<div class="bk-res ' + cls + '"><div class="bk-res-head"><b>' + esc(BK_LABELS[k] || k) + '</b>' +
        '<span class="dsum ' + (r.ok ? 'ok' : (r.needsPhone ? 'warn' : 'bad')) + '">' +
        (r.ok ? ('تم' + (r.count ? ' — ' + r.count : '')) : (r.needsPhone ? 'محتاج خطوة على الموبايل' : 'مش ممكن')) + '</span></div>' +
        '<div class="bk-res-note">' + esc(r.note || '') + '</div></div>';
    });
    box.innerHTML = html || '';
  }

  async function loadBackups(showToast) {
    try {
      var r = await api('/api/backup/list');
      S.bkList = arr(r.items);
      renderBackupList();
      if (showToast) toast('اتحدّثت القايمة.', 'ok');
    } catch (e) {
      $('#bkList').innerHTML = '<div class="empty">' + esc(e.message) + '</div>';
    }
  }

  function renderBackupList() {
    var list = arr(S.bkList);
    $('#bkCount').textContent = '(' + list.length + ')';
    if (!list.length) {
      $('#bkList').innerHTML = '<div class="empty">لسه مفيش نسخ على الجهاز ده.</div>';
      return;
    }
    var html = '';
    list.forEach(function (b) {
      var items = arr(b.items).map(function (i) { return BK_LABELS[i] || i; }).join('، ');
      html += '<div class="bk-row' + (S.bkSel === b.number ? ' on' : '') + '" data-num="' + esc(b.number) + '">' +
        '<span class="bk-num ltr">#' + esc(String(b.number)) + '</span>' +
        '<span class="bk-main"><b>' + esc(b.ts || '') + '</b><span>' + esc(items) + ' — ' + esc(b.sizeText || '') + '</span></span>' +
        '<span class="bk-act">' +
        (b.exists ? '<a class="btn tiny" href="' + esc(b.url) + '" download>تصدير</a>' : '<span class="muted">الملف مش موجود</span>') +
        '<button class="btn tiny" data-act="restore">استعادة</button>' +
        '</span></div>';
    });
    $('#bkList').innerHTML = html;
    $$('#bkList .bk-row').forEach(function (row) {
      row.onclick = function (e) {
        if (e.target.tagName === 'A') return;
        S.bkSel = parseInt(row.dataset.num, 10) || 0;
        $('#bkSel').textContent = 'النسخة المختارة: #' + S.bkSel;
        renderBackupList();
        renderActions();
      };
      var rb = row.querySelector('button[data-act="restore"]');
      if (rb) rb.onclick = function (e) {
        e.stopPropagation();
        S.bkSel = parseInt(row.dataset.num, 10) || 0;
        $('#bkSel').textContent = 'النسخة المختارة: #' + S.bkSel;
        renderBackupList();
        runRestore();
      };
    });
  }

  async function runBackup() {
    var items = bkPick();
    if (!items.length) { toast('اختار عنصر واحد على الأقل.', 'warn'); return; }
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    if (S.bkBusy) return;
    S.bkBusy = true;
    $('#bkState').textContent = 'بياخد نسخة… (ممكن ياخد دقيقة)';
    $('#bkResults').innerHTML = '';
    try {
      var r = await api('/api/backup/run', { items: items });
      $('#bkState').textContent = 'خلصت النسخة #' + r.number + ' — ' + r.zip;
      renderBkResults($('#bkResults'), r.results);
      await loadBackups();
      await reloadLog();
      toast('النسخة #' + r.number + ' جاهزة.', 'ok');
    } catch (e) {
      $('#bkState').textContent = 'فشل: ' + e.message;
      toast('النسخ فشل: ' + e.message, 'err');
    }
    S.bkBusy = false;
    renderActions();
  }

  async function runRestore() {
    if (!S.bkSel) { toast('اختار نسخة من القايمة الأول.', 'warn'); return; }
    var items = bkRestorePick();
    if (!items.length) { toast('اختار عنصر واحد على الأقل.', 'warn'); return; }
    if (!S.status || !S.status.selected) { toast('مفيش جهاز موصول.', 'warn'); return; }
    if (!confirm('استعادة من النسخة #' + S.bkSel + ': ' + items.map(function (i) { return BK_LABELS[i] || i; }).join('، ') + '؟ التطبيقات هتتثبت من جديد على الجهاز الموصول.')) return;
    $('#bkRestoreState').textContent = 'بيستعيد…';
    $('#bkRestoreResults').innerHTML = '';
    try {
      var r = await api('/api/backup/restore', { number: S.bkSel, items: items });
      $('#bkRestoreState').textContent = 'خلصت الاستعادة.';
      renderBkResults($('#bkRestoreResults'), r.results);
      await reloadLog();
    } catch (e) {
      $('#bkRestoreState').textContent = 'فشل: ' + e.message;
      toast('الاستعادة فشلت: ' + e.message, 'err');
    }
  }

  async function importBackup() {
    try {
      var r = await api('/api/backup/import', {});
      toast('اتستوردت النسخة #' + r.number, 'ok');
      await loadBackups();
      await reloadLog();
    } catch (e) { toast('الاستيراد فشل: ' + e.message, 'err'); }
  }

  // ------------------------------------------------------------------ init
  function bindUi() {
    $$('#tabs .tab').forEach(function (b) {
      b.onclick = function () { setTab(b.dataset.tab); };
    });
    $('#searchBox').oninput = function () { S.search = this.value.trim(); renderAppsTable(); };
    $('#filterBox').onchange = function () { S.filter = this.value; renderAppsTable(); };
    $('#checkAll').onchange = function () { selectAllVisible(this.checked); };
    $('#checkAllScan').onchange = function () { selectAllVisible(this.checked); };
    $('#modalClose').onclick = closeModal;
    $('#modalBackdrop').onclick = function (e) { if (e.target === $('#modalBackdrop')) closeModal(); };
    $('#btnCapture').onclick = function () { captureAd(); };
    $('#previewOn').onchange = function () { setPreview(this.checked); };
    $('#previewNow').onclick = previewTick;
    $('#btnGo').onclick = function () { loadDeviceDir($('#devicePath').value || '/sdcard'); };
    $('#btnUp').onclick = goUp;
    // فحص الجهاز
    $('#woSave').onclick = function () { saveWorkOrder(false); };
    $('#woNew').onclick = newWorkOrder;
    $('#diagBefore').onclick = function () { runDiag('before'); };
    $('#diagAfter').onclick = function () { runDiag('after'); };
    $('#diagReport').onclick = exportDiag;
    $$('#diagTabs .dtab').forEach(function (b) {
      b.onclick = function () { S.diagPhase = b.dataset.phase; renderDiag(); };
    });
    // وضع الديسكتوب
    $('#mirrorStart').onclick = function () { mirrorAction('start'); };
    $('#mirrorStop').onclick = function () { mirrorAction('stop'); };
    $('#mirrorDownload').onclick = function () { window.open('https://github.com/Genymobile/scrcpy/releases', '_blank'); };
    $('#deskAppSearch').oninput = renderDeskApps;
    $('#deskAppsRefresh').onclick = function () { deskApps(true); };
    $('#fmUp').onclick = function () { deskFiles(S.fmParent || '/sdcard'); };
    $('#fmRefresh').onclick = function () { deskFiles(S.fmPath); };
    $('#fmUpload').onclick = deskUpload;
    $('#fmMkdir').onclick = deskMkdir;
    $('#samOff').onclick = function () { setSamsung('off'); };
    $('#samOn').onclick = function () { setSamsung('on'); };
    $('#xapkPick').onclick = installXapk;
    $('#compOpen').onclick = openCompanion;
    $('#evRefresh').onclick = loadEvidence;
    $('#bkRun').onclick = runBackup;
    $('#bkRefresh').onclick = function () { loadBackups(true); };
    $('#bkImport').onclick = importBackup;
    $('#bkRestore').onclick = runRestore;
    $('#brightApply').onclick = function () { deskToggle('brightness', $('#brightRange').value); };
    $('#volApply').onclick = function () { deskToggle('mediavol', $('#volRange').value); };
    document.addEventListener('keydown', function (e) { if (e.key === 'Escape') closeModal(); });
  }

  async function init() {
    bindUi();
    bindBottom();
    await refreshStatus();
    await reloadLog();
    setTab('apps');
    if (S.status && S.status.selected) {
      refreshApps(false);
      setTimeout(previewTick, 400);
    }
    setInterval(function () {
      if (S.tab === 'apps' || S.tab === 'scan') refreshStatus();
    }, 30000);
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();
})();
