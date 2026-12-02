/* RaM tv for Samsung TV — interface and remote control. */
(function (root) {
  'use strict';
  var D = root.RamData;
  var doc = root.document;

  // ---------------------------------------------------------------- text

  var TEXT = {
    ar: {
      search: 'بحث', recent: 'آخر المشاهدات', favorites: 'المفضلة', all: 'كل القنوات', movies: 'أفلام',
      settings: 'الإعدادات', addSource: 'إضافة مصدر', m3u: 'رابط M3U', xtream: 'Xtream Codes',
      name: 'الاسم', url: 'الرابط', server: 'السيرفر', user: 'اسم المستخدم', pass: 'كلمة المرور', save: 'حفظ',
      loading: 'جارٍ التحميل…', reconnecting: 'جارٍ إعادة الاتصال', noItems: 'لا توجد قنوات',
      welcome: 'مرحبًا بك في RaM tv', welcomeText: 'أضف قائمة M3U أو بيانات Xtream الخاصة بك. RaM tv مشغّل فقط ولا يتضمن أي قنوات.',
      error: 'تعذّر تشغيل القناة. اضغط OK لإعادة المحاولة أو غيّر القناة.', loadFailed: 'تعذّر تحميل المصدر',
      now: 'الآن', next: 'التالي', audio: 'الصوت', subtitles: 'الترجمة', off: 'إيقاف', language: 'اللغة',
      removeSources: 'حذف كل المصادر', refresh: 'تحديث القوائم', fit: 'ملاءمة', fill: 'ملء الشاشة',
      hint: 'CH+/CH− تغيير القناة · OK القائمة · الأحمر مفضلة · الأخضر القناة السابقة',
      favAdded: 'أُضيفت إلى المفضلة', favRemoved: 'أُزيلت من المفضلة', type: 'النوع'
    },
    en: {
      search: 'Search', recent: 'Recently watched', favorites: 'Favorites', all: 'All channels', movies: 'Movies',
      settings: 'Settings', addSource: 'Add source', m3u: 'M3U link', xtream: 'Xtream Codes',
      name: 'Name', url: 'Link', server: 'Server', user: 'Username', pass: 'Password', save: 'Save',
      loading: 'Loading…', reconnecting: 'Reconnecting', noItems: 'No channels',
      welcome: 'Welcome to RaM tv', welcomeText: 'Add your own M3U playlist or Xtream login. RaM tv is a player only and includes no channels.',
      error: 'This channel could not play. Press OK to retry or change channel.', loadFailed: 'Could not load the source',
      now: 'Now', next: 'Next', audio: 'Audio', subtitles: 'Subtitles', off: 'Off', language: 'Language',
      removeSources: 'Remove all sources', refresh: 'Refresh lists', fit: 'Fit', fill: 'Fill screen',
      hint: 'CH+/CH− change channel · OK list · Red favorite · Green previous channel',
      favAdded: 'Added to favorites', favRemoved: 'Removed from favorites', type: 'Type'
    }
  };

  // ---------------------------------------------------------------- storage

  function load(key, fallback) {
    try { var v = root.localStorage.getItem('ramtv.' + key); return v ? JSON.parse(v) : fallback; } catch (e) { return fallback; }
  }
  function save(key, value) {
    try { root.localStorage.setItem('ramtv.' + key, JSON.stringify(value)); return true; } catch (e) { return false; }
  }

  var state = {
    lang: load('lang', 'ar'),
    sources: load('sources', []),
    favorites: load('favorites', []),
    recent: load('recent', []),
    fill: load('fill', false),
    items: [], groups: [],
    view: 'home',            // home | setup | player
    zone: 'side',            // side | grid | search
    sideIndex: 0, gridIndex: 0, query: '',
    category: 'all',
    playing: null, previous: null, queue: [],
    epgCache: {}
  };

  function tr(k) { return (TEXT[state.lang] || TEXT.ar)[k] || k; }
  function $(id) { return doc.getElementById(id); }
  function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) { return '&#' + c.charCodeAt(0) + ';'; }); }
  function norm(s) {
    return String(s || '').toLowerCase().replace(/[ً-ْـ]/g, '')
      .replace(/[أإآ]/g, 'ا').replace(/ة/g, 'ه').replace(/ى/g, 'ي');
  }

  // ---------------------------------------------------------------- sources

  function sourceById(id) { return state.sources.filter(function (s) { return s.id === id; })[0]; }

  function getJSON(url) {
    return fetch(url).then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.json();
    });
  }

  function fetchSource(src) {
    if (src.type === 'xtream') {
      var u = function (a) { return getJSON(D.xtreamApiURL(src, a)).catch(function () { return []; }); };
      return getJSON(D.xtreamApiURL(src)).then(function (info) {
        if (info && info.user_info && String(info.user_info.auth) === '0') throw new Error('login');
        return Promise.all([u('get_live_categories'), u('get_live_streams'), u('get_vod_categories'), u('get_vod_streams')]);
      }).then(function (r) { return D.parseXtream(src, r[0], r[1], r[2], r[3]); });
    }
    return fetch(src.url).then(function (r) {
      if (!r.ok) throw new Error('HTTP ' + r.status);
      return r.text();
    }).then(function (text) { return D.parseM3U(text, src.id); });
  }

  function setItems(list) {
    var seen = {};
    state.items = list.filter(function (i) { if (seen[i.id]) return false; seen[i.id] = 1; return true; });
    var groups = [];
    var gseen = {};
    state.items.forEach(function (i) {
      if (i.kind === 'live' && !gseen[i.group]) { gseen[i.group] = 1; groups.push(i.group); }
    });
    state.groups = groups;
  }

  /** Cached lists show at once; a refresh runs when they are older than six hours. */
  function loadAll(force) {
    var cached = load('catalog', null);
    if (cached && cached.items) setItems(cached.items);
    render();
    var fresh = cached && Date.now() - cached.at < 6 * 3600 * 1000;
    if (!state.sources.length || (fresh && !force)) return Promise.resolve();
    toast(tr('loading'));
    return Promise.all(state.sources.map(function (s) {
      return fetchSource(s).catch(function () { toast(tr('loadFailed') + ': ' + s.name); return []; });
    })).then(function (lists) {
      setItems([].concat.apply([], lists));
      if (!save('catalog', { at: Date.now(), items: state.items })) save('catalog', null);
      render();
    });
  }

  // ---------------------------------------------------------------- lists

  function sideEntries() {
    var e = [{ id: 'search', label: tr('search'), icon: '⌕' },
      { id: 'recent', label: tr('recent'), icon: '◷' },
      { id: 'favorites', label: tr('favorites'), icon: '♥' },
      { id: 'all', label: tr('all'), icon: '▦' }];
    state.groups.forEach(function (g) { e.push({ id: 'g:' + g, label: g, icon: '' }); });
    if (state.items.some(function (i) { return i.kind === 'movie'; })) e.push({ id: 'movies', label: tr('movies'), icon: '🎬' });
    e.push({ id: 'settings', label: tr('settings'), icon: '⚙' });
    return e;
  }

  function currentList() {
    var c = state.category, items = state.items;
    var list;
    if (c === 'recent') {
      list = state.recent.map(function (id) { return items.filter(function (i) { return i.id === id; })[0]; }).filter(Boolean);
    } else if (c === 'favorites') {
      list = items.filter(function (i) { return state.favorites.indexOf(i.id) >= 0; });
    } else if (c === 'movies') {
      list = items.filter(function (i) { return i.kind === 'movie'; });
    } else if (c.indexOf('g:') === 0) {
      var g = c.slice(2);
      list = items.filter(function (i) { return i.kind === 'live' && i.group === g; });
    } else {
      list = items.filter(function (i) { return i.kind === 'live'; });
    }
    if (state.query.length >= 2) {
      var q = norm(state.query);
      list = items.filter(function (i) { return norm(i.title).indexOf(q) >= 0; });
    }
    return list;
  }

  // ---------------------------------------------------------------- rendering

  var COLS = 5, ROWS_VISIBLE = 3;

  function render() {
    doc.documentElement.lang = state.lang;
    doc.documentElement.dir = state.lang === 'ar' ? 'rtl' : 'ltr';
    $('home').hidden = state.view !== 'home';
    $('setup').hidden = state.view !== 'setup';
    $('player').hidden = state.view !== 'player';
    doc.body.className = state.view === 'player' ? 'playing' : '';
    if (state.view === 'home') renderHome();
    if (state.view === 'setup') renderSetup();
  }

  function renderHome() {
    if (!state.sources.length) {
      $('side').innerHTML = '';
      $('grid').innerHTML = '<div class="welcome"><img src="icon.png" alt=""><h1>' + tr('welcome') + '</h1><p>' +
        tr('welcomeText') + '</p><div class="btn focus">' + tr('addSource') + '</div></div>';
      return;
    }
    var entries = sideEntries();
    state.sideIndex = Math.min(state.sideIndex, entries.length - 1);
    $('side').innerHTML = '<div class="brand"><img src="icon.png" alt="">RaM tv</div>' + entries.map(function (e, i) {
      var cls = 'side-item' + (e.id === state.category ? ' selected' : '') + (state.zone === 'side' && i === state.sideIndex ? ' focus' : '');
      return '<div class="' + cls + '"><span class="ico">' + e.icon + '</span>' + esc(e.label) + '</div>';
    }).join('');
    var sel = $('side').querySelector('.focus');
    if (sel && sel.scrollIntoView) sel.scrollIntoView({ block: 'nearest' });

    var list = currentList();
    state.gridIndex = Math.max(0, Math.min(state.gridIndex, list.length - 1));
    var row = Math.floor(state.gridIndex / COLS);
    var firstRow = Math.max(0, row - 1);
    var start = firstRow * COLS, end = Math.min(list.length, start + COLS * (ROWS_VISIBLE + 1));
    var search = '<div class="search' + (state.zone === 'search' ? ' focus' : '') + '"><span>⌕</span><input id="q" value="' +
      esc(state.query) + '" placeholder="' + tr('search') + '"></div>';
    var cards = list.slice(start, end).map(function (item, k) {
      var i = start + k;
      var fav = state.favorites.indexOf(item.id) >= 0;
      var logo = item.logo ? '<img src="' + esc(item.logo) + '" alt="" onerror="this.remove()">' : '';
      return '<div class="card' + (state.zone === 'grid' && i === state.gridIndex ? ' focus' : '') + '">' +
        '<div class="logo">' + logo + '<span class="fallback">' + esc(item.title.slice(0, 2)) + '</span></div>' +
        '<div class="title">' + (fav ? '<span class="heart">♥</span>' : '') + esc(item.title) + '</div>' +
        (item.kind === 'live' ? '<div class="sub">' + esc(item.group) + '</div>' : '') + '</div>';
    }).join('');
    $('grid').innerHTML = search + (list.length ? '<div class="cards">' + cards + '</div>' +
      '<div class="count" dir="ltr">' + (state.gridIndex + 1) + ' / ' + list.length + '</div>'
      : '<div class="empty">' + tr('noItems') + '</div>');
    var q = $('q');
    q.oninput = function () { state.query = q.value; state.gridIndex = 0; renderHome(); var n = $('q'); n.focus(); n.setSelectionRange(n.value.length, n.value.length); };
  }

  var setup = { type: 'm3u', index: 0 };
  function setupFields() {
    return setup.type === 'm3u' ? ['type', 'name', 'url', 'save'] : ['type', 'name', 'url', 'user', 'pass', 'save'];
  }

  function renderSetup() {
    var f = setupFields();
    var label = { type: tr('type'), name: tr('name'), url: setup.type === 'm3u' ? tr('url') : tr('server'), user: tr('user'), pass: tr('pass') };
    $('setup').innerHTML = '<h1>' + tr('addSource') + '</h1>' + f.map(function (k, i) {
      var cls = 'field' + (i === setup.index ? ' focus' : '');
      if (k === 'type') {
        return '<div class="' + cls + '"><label>' + label.type + '</label><div class="seg"><span class="' +
          (setup.type === 'm3u' ? 'on' : '') + '">' + tr('m3u') + '</span><span class="' + (setup.type === 'xtream' ? 'on' : '') + '">' + tr('xtream') + '</span></div></div>';
      }
      if (k === 'save') return '<div class="' + cls + ' btn">' + tr('save') + '</div>';
      return '<div class="' + cls + '"><label>' + label[k] + '</label><input id="f-' + k + '" type="' + (k === 'pass' ? 'password' : 'text') +
        '" value="' + esc(setup[k] || '') + '"></div>';
    }).join('');
    f.forEach(function (k) {
      var el = $('f-' + k);
      if (el) el.oninput = function () { setup[k] = el.value; };
    });
  }

  function saveSetup() {
    if (!setup.url) return;
    var src = { id: 's' + Date.now().toString(36), type: setup.type, name: setup.name || (setup.type === 'm3u' ? 'Playlist' : 'Server'),
      url: setup.url.trim(), username: (setup.user || '').trim(), password: setup.pass || '' };
    state.sources.push(src);
    save('sources', state.sources);
    setup = { type: 'm3u', index: 0 };
    state.view = 'home';
    loadAll(true);
  }

  // ---------------------------------------------------------------- player

  var player = null;
  var infoTimer = null;

  function showInfo(ms) {
    $('info').classList.add('show');
    if (infoTimer) clearTimeout(infoTimer);
    infoTimer = setTimeout(function () { $('info').classList.remove('show'); }, ms || 5000);
  }

  function renderInfo(item) {
    var logo = item.logo ? '<img src="' + esc(item.logo) + '" alt="" onerror="this.remove()">' : '';
    $('info').innerHTML = '<div class="info-logo">' + logo + '</div><div class="info-body"><div class="info-title">' +
      (state.favorites.indexOf(item.id) >= 0 ? '<span class="heart">♥</span>' : '') + esc(item.title) +
      '</div><div id="epg" class="info-epg"></div><div class="hint">' + tr('hint') + '</div></div><div id="clock" class="clock"></div>';
    var d = new Date();
    $('clock').textContent = ('0' + d.getHours()).slice(-2) + ':' + ('0' + d.getMinutes()).slice(-2);
    loadEPG(item);
  }

  function loadEPG(item) {
    var src = sourceById(item.sourceId);
    if (!src || src.type !== 'xtream' || !item.streamId) return;
    var cached = state.epgCache[item.id];
    var use = function (list) {
      if (!state.playing || state.playing.id !== item.id) return;
      var nn = D.nowNext(list);
      var html = '';
      if (nn.now) {
        var pct = Math.round(100 * (Date.now() - nn.now.start) / (nn.now.end - nn.now.start));
        html += '<div><b>' + tr('now') + ':</b> ' + esc(nn.now.title) + '<div class="bar"><i style="width:' + pct + '%"></i></div></div>';
      }
      if (nn.next) html += '<div class="muted"><b>' + tr('next') + ':</b> ' + esc(nn.next.title) + '</div>';
      $('epg').innerHTML = html;
    };
    if (cached && Date.now() - cached.at < 600000) { use(cached.list); return; }
    getJSON(D.xtreamApiURL(src, 'get_short_epg', { stream_id: item.streamId, limit: 4 })).then(function (j) {
      var list = D.parseShortEPG(j);
      state.epgCache[item.id] = { at: Date.now(), list: list };
      use(list);
    }).catch(function () {});
  }

  function playItem(item, queue) {
    if (state.playing && state.playing.id !== item.id) state.previous = state.playing;
    state.playing = item;
    if (queue) state.queue = queue;
    state.recent = [item.id].concat(state.recent.filter(function (id) { return id !== item.id; })).slice(0, 30);
    save('recent', state.recent);
    state.view = 'player';
    render();
    $('status').className = 'status';
    renderInfo(item);
    showInfo();
    player.setFill(state.fill);
    player.play({ url: item.url, live: item.kind === 'live' });
  }

  function zap(delta) {
    var q = state.queue.length ? state.queue : currentList();
    if (!q.length || !state.playing) return;
    var i = q.map(function (x) { return x.id; }).indexOf(state.playing.id);
    var next = q[(i + delta + q.length) % q.length];
    if (next) playItem(next);
  }

  function closePlayer() {
    player.stop();
    state.view = 'home';
    state.zone = 'grid';
    closePanel();
    render();
  }

  function onPlayerState(s, detail) {
    var el = $('status');
    if (s === 'playing' || s === 'ended') { el.className = 'status'; return; }
    el.className = 'status show' + (s === 'error' ? ' err' : '');
    el.textContent = s === 'loading' ? tr('loading') : s === 'reconnecting' ? tr('reconnecting') + '… (' + detail + ')' : tr('error');
  }

  // Panel in the player: channel list or audio/subtitle choice.
  var panel = null;
  function openChannelPanel() {
    var q = state.queue.length ? state.queue : currentList();
    var at = Math.max(0, q.map(function (x) { return x.id; }).indexOf(state.playing && state.playing.id));
    panel = { kind: 'channels', items: q, index: at };
    renderPanel();
  }
  function openTrackPanel() {
    var audio = player.tracks('AUDIO'), subs = player.tracks('TEXT');
    var rows = [];
    audio.forEach(function (t) {
      var info = {}; try { info = JSON.parse(t.extra_info || '{}'); } catch (e) {}
      rows.push({ label: tr('audio') + ': ' + (info.language || ('#' + t.index)), act: function () { player.selectTrack('AUDIO', t.index); } });
    });
    subs.forEach(function (t) {
      var info = {}; try { info = JSON.parse(t.extra_info || '{}'); } catch (e) {}
      rows.push({ label: tr('subtitles') + ': ' + (info.track_lang || ('#' + t.index)), act: function () { player.selectTrack('TEXT', t.index); } });
    });
    rows.push({ label: state.fill ? tr('fit') : tr('fill'), act: function () { state.fill = !state.fill; save('fill', state.fill); player.setFill(state.fill); } });
    panel = { kind: 'menu', items: rows, index: 0 };
    renderPanel();
  }
  function closePanel() { panel = null; $('panel').className = 'panel'; }
  function renderPanel() {
    var el = $('panel');
    if (!panel) { el.className = 'panel'; return; }
    var from = Math.max(0, panel.index - 5), to = Math.min(panel.items.length, from + 11);
    el.className = 'panel show';
    el.innerHTML = panel.items.slice(from, to).map(function (it, k) {
      var i = from + k, label = panel.kind === 'channels' ? it.title : it.label;
      var cur = panel.kind === 'channels' && state.playing && it.id === state.playing.id;
      return '<div class="row' + (i === panel.index ? ' focus' : '') + (cur ? ' current' : '') + '">' + esc(label) + '</div>';
    }).join('');
  }

  function toggleFavorite(item) {
    if (!item) return;
    var i = state.favorites.indexOf(item.id);
    if (i >= 0) state.favorites.splice(i, 1); else state.favorites.push(item.id);
    save('favorites', state.favorites);
    toast(tr(i >= 0 ? 'favRemoved' : 'favAdded'));
  }

  var toastTimer = null;
  function toast(text) {
    var el = $('toast');
    el.textContent = text;
    el.className = 'toast show';
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.className = 'toast'; }, 2500);
  }

  // ---------------------------------------------------------------- keys

  var K = { LEFT: 37, UP: 38, RIGHT: 39, DOWN: 40, OK: 13, BACK: 10009, ESC: 27, BACKSPACE: 8,
    CHUP: 427, CHDOWN: 428, PRECH: 10190, RED: 403, GREEN: 404, YELLOW: 405, BLUE: 406,
    PLAY: 415, PAUSE: 19, PLAYPAUSE: 10252, FF: 417, RW: 412, INFO: 457, PGUP: 33, PGDN: 34 };

  function registerKeys() {
    try {
      var names = ['ChannelUp', 'ChannelDown', 'PreviousChannel', 'ColorF0Red', 'ColorF1Green', 'ColorF2Yellow', 'ColorF3Blue',
        'MediaPlay', 'MediaPause', 'MediaPlayPause', 'MediaFastForward', 'MediaRewind', 'Info'];
      if (root.tizen && root.tizen.tvinputdevice) {
        names.forEach(function (n) { try { root.tizen.tvinputdevice.registerKey(n); } catch (e) {} });
      }
    } catch (e) {}
  }

  function isBack(k) { return k === K.BACK || k === K.ESC; }
  function startSide() { return state.lang === 'ar' ? K.RIGHT : K.LEFT; }

  function onHomeKey(k, e) {
    if (!state.sources.length) {
      if (k === K.OK) { state.view = 'setup'; render(); }
      return;
    }
    var entries = sideEntries();
    if (state.zone === 'search') {
      var q = $('q');
      if (k === K.DOWN || k === K.OK && doc.activeElement === q) { q.blur(); state.zone = 'grid'; renderHome(); e.preventDefault(); return; }
      if (k === K.OK) { q.focus(); return; }
      if (isBack(k) || k === startSide()) { q.blur(); state.zone = 'side'; renderHome(); }
      return;
    }
    if (state.zone === 'side') {
      if (k === K.UP) state.sideIndex = Math.max(0, state.sideIndex - 1);
      else if (k === K.DOWN) state.sideIndex = Math.min(entries.length - 1, state.sideIndex + 1);
      else if (k === K.OK || k === (state.lang === 'ar' ? K.LEFT : K.RIGHT)) {
        var en = entries[state.sideIndex];
        if (en.id === 'settings') { openSettings(); return; }
        if (en.id === 'search') { state.zone = 'search'; renderHome(); $('q').focus(); return; }
        state.category = en.id; state.query = ''; state.gridIndex = 0; state.zone = 'grid';
      } else if (isBack(k)) { exitApp(); return; }
      renderHome();
      return;
    }
    // grid (RTL: right moves back toward the sidebar)
    var list = currentList(), i = state.gridIndex, col = i % COLS;
    var back = state.lang === 'ar' ? K.RIGHT : K.LEFT, fwd = state.lang === 'ar' ? K.LEFT : K.RIGHT;
    if (k === fwd) { if (col < COLS - 1 && i + 1 < list.length) i++; }
    else if (k === back) { if (col === 0) { state.zone = 'side'; } else i--; }
    else if (k === K.DOWN) { if (i + COLS < list.length) i += COLS; }
    else if (k === K.UP) { if (i - COLS >= 0) i -= COLS; else state.zone = 'search'; }
    else if (k === K.PGDN) i = Math.min(list.length - 1, i + COLS * ROWS_VISIBLE);
    else if (k === K.PGUP) i = Math.max(0, i - COLS * ROWS_VISIBLE);
    else if (k === K.OK && list[i]) { playItem(list[i], list); return; }
    else if (k === K.RED) toggleFavorite(list[i]);
    else if (isBack(k)) state.zone = 'side';
    state.gridIndex = i;
    renderHome();
  }

  function onPlayerKey(k) {
    if (panel) {
      if (k === K.UP) panel.index = Math.max(0, panel.index - 1);
      else if (k === K.DOWN) panel.index = Math.min(panel.items.length - 1, panel.index + 1);
      else if (k === K.OK) {
        var it = panel.items[panel.index];
        if (panel.kind === 'channels') { closePanel(); playItem(it); return; }
        it.act(); closePanel(); return;
      } else if (isBack(k) || k === K.LEFT || k === K.RIGHT) { closePanel(); return; }
      renderPanel();
      return;
    }
    if (k === K.CHUP || k === K.UP) zap(-1);
    else if (k === K.CHDOWN || k === K.DOWN) zap(1);
    else if (k === K.PRECH || k === K.GREEN) { if (state.previous) playItem(state.previous); }
    else if (k === K.OK) {
      if ($('status').className.indexOf('err') >= 0) playItem(state.playing); else openChannelPanel();
    }
    else if (k === K.INFO || k === K.YELLOW) showInfo(8000);
    else if (k === K.BLUE) openTrackPanel();
    else if (k === K.RED) { toggleFavorite(state.playing); renderInfo(state.playing); showInfo(); }
    else if (k === K.PLAY || k === K.PAUSE || k === K.PLAYPAUSE) player.togglePause();
    else if (k === K.FF || k === K.RIGHT) player.seekBy(10000);
    else if (k === K.RW || k === K.LEFT) player.seekBy(-10000);
    else if (isBack(k)) closePlayer();
  }

  function onSetupKey(k) {
    var f = setupFields(), key = f[setup.index];
    var input = $('f-' + key);
    if (input && doc.activeElement === input) {
      if (k === K.OK || k === K.DOWN || k === K.UP || isBack(k)) {
        input.blur();
        if (k === K.DOWN) setup.index = Math.min(f.length - 1, setup.index + 1);
        if (k === K.UP) setup.index = Math.max(0, setup.index - 1);
        renderSetup();
      }
      return;
    }
    if (k === K.UP) setup.index = Math.max(0, setup.index - 1);
    else if (k === K.DOWN) setup.index = Math.min(f.length - 1, setup.index + 1);
    else if (key === 'type' && (k === K.LEFT || k === K.RIGHT || k === K.OK)) { setup.type = setup.type === 'm3u' ? 'xtream' : 'm3u'; }
    else if (k === K.OK && key === 'save') { saveSetup(); return; }
    else if (k === K.OK && input) { renderSetup(); $('f-' + key).focus(); return; }
    else if (isBack(k)) { state.view = 'home'; render(); return; }
    renderSetup();
  }

  function openSettings() {
    var rows = [
      { label: tr('addSource'), act: function () { state.view = 'setup'; render(); } },
      { label: tr('refresh'), act: function () { loadAll(true); } },
      { label: tr('language') + ': ' + (state.lang === 'ar' ? 'العربية' : 'English'), act: function () {
        state.lang = state.lang === 'ar' ? 'en' : 'ar'; save('lang', state.lang); render(); } },
      { label: tr('removeSources'), act: function () {
        state.sources = []; save('sources', []); save('catalog', null); setItems([]); render(); } }
    ];
    settingsMenu = { items: rows, index: 0 };
    renderSettings();
  }
  var settingsMenu = null;
  function renderSettings() {
    var el = $('panel');
    if (!settingsMenu) { el.className = 'panel'; return; }
    el.className = 'panel show';
    el.innerHTML = '<h2>' + tr('settings') + '</h2>' + settingsMenu.items.map(function (r, i) {
      return '<div class="row' + (i === settingsMenu.index ? ' focus' : '') + '">' + esc(r.label) + '</div>';
    }).join('');
  }
  function onSettingsKey(k) {
    var m = settingsMenu;
    if (k === K.UP) m.index = Math.max(0, m.index - 1);
    else if (k === K.DOWN) m.index = Math.min(m.items.length - 1, m.index + 1);
    else if (k === K.OK) { var act = m.items[m.index].act; settingsMenu = null; renderSettings(); act(); return; }
    else if (isBack(k)) { settingsMenu = null; }
    renderSettings();
  }

  function exitApp() {
    try { root.tizen.application.getCurrentApplication().exit(); } catch (e) {}
  }

  function onKey(e) {
    var k = e.keyCode;
    if (k === K.BACKSPACE && doc.activeElement && doc.activeElement.tagName === 'INPUT') return;
    if (k === K.BACKSPACE) k = K.BACK;
    if ([K.UP, K.DOWN, K.LEFT, K.RIGHT, K.BACK, K.OK].indexOf(k) >= 0 && !(doc.activeElement && doc.activeElement.tagName === 'INPUT' && (k === K.LEFT || k === K.RIGHT))) e.preventDefault();
    if (settingsMenu) return onSettingsKey(k);
    if (state.view === 'player') return onPlayerKey(k);
    if (state.view === 'setup') return onSetupKey(k);
    return onHomeKey(k, e);
  }

  // ---------------------------------------------------------------- start

  function start() {
    player = new root.RamPlayer({ video: $('video'), onState: onPlayerState });
    registerKeys();
    doc.addEventListener('keydown', onKey);
    doc.addEventListener('visibilitychange', function () {
      if (state.view !== 'player') return;
      if (doc.hidden) player.suspend(); else player.restore();
    });
    loadAll(false);
  }

  root.RamApp = { start: start, state: state, currentList: currentList, playItem: playItem, onKey: onKey };
  if (doc.readyState === 'loading') doc.addEventListener('DOMContentLoaded', start); else start();
})(this);
