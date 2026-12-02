/* RaM tv for Samsung TV (Tizen) — playlists, Xtream Codes, guide and storage.
   Plain ES2017 (no optional chaining) so it runs on older Tizen browsers. */
(function (root) {
  'use strict';

  // ---------------------------------------------------------------- names

  function cleanName(name) {
    var s = String(name || '');
    var m = s.match(/^\s*([^:|]{1,24})\s*[:|]\s*(.+)$/);
    if (m) s = m[2];
    s = s.replace(/\b(4k|uhd|fhd|hd|sd|hevc|h265|\d{3,4}p|2160|1080|720|540)\b/gi, ' ');
    s = s.replace(/[(\[]\s*[)\]]/g, ' ');
    s = s.replace(/\s+/g, ' ').replace(/^[\s\-_|]+|[\s\-_|]+$/g, '');
    return s || String(name || '').trim();
  }

  function attr(line, key) {
    var m = line.match(new RegExp(key + '="([^"]*)"', 'i'));
    return m && m[1].trim() ? m[1].trim() : null;
  }

  function kindOf(url) {
    var u = url.toLowerCase();
    if (u.indexOf('/series/') >= 0) return 'series';
    if (u.indexOf('/movie/') >= 0 || /\.(mp4|mkv|avi)(\?|$)/.test(u)) return 'movie';
    return 'live';
  }

  // ---------------------------------------------------------------- M3U

  function parseM3U(text, sourceId) {
    var out = [];
    var pending = null;
    var lines = String(text || '').split(/\r?\n/);
    for (var i = 0; i < lines.length; i++) {
      var line = lines[i].trim();
      if (!line) continue;
      if (line.indexOf('#EXTINF') === 0) {
        var comma = line.lastIndexOf(',');
        pending = {
          name: comma >= 0 ? line.slice(comma + 1).trim() : 'Channel',
          logo: attr(line, 'tvg-logo'),
          group: attr(line, 'group-title') || 'Other',
          epgId: attr(line, 'tvg-id')
        };
      } else if (line.charAt(0) !== '#' && pending) {
        out.push({
          id: sourceId + '|' + line,
          name: pending.name || 'Channel',
          title: cleanName(pending.name),
          logo: pending.logo,
          group: pending.group,
          url: line,
          kind: kindOf(line),
          sourceId: sourceId,
          epgId: pending.epgId
        });
        pending = null;
      }
    }
    return out;
  }

  // ---------------------------------------------------------------- Xtream

  function xtreamBase(url) {
    var b = String(url || '').trim();
    if (!/^https?:\/\//i.test(b)) b = 'http://' + b;
    b = b.replace(/\/(player_api|get)\.php.*$/i, '');
    return b.replace(/\/+$/, '');
  }

  function xtreamApiURL(src, action, extra) {
    var q = 'username=' + encodeURIComponent(src.username) + '&password=' + encodeURIComponent(src.password);
    if (action) q += '&action=' + encodeURIComponent(action);
    for (var k in (extra || {})) q += '&' + encodeURIComponent(k) + '=' + encodeURIComponent(extra[k]);
    return xtreamBase(src.url) + '/player_api.php?' + q;
  }

  function parseXtream(src, cats, streams, vodCats, vod) {
    var base = xtreamBase(src.url);
    var u = encodeURIComponent(src.username), p = encodeURIComponent(src.password);
    function catMap(list) {
      var m = {};
      (list || []).forEach(function (c) { m[String(c.category_id)] = c.category_name; });
      return m;
    }
    var lc = catMap(cats), vc = catMap(vodCats), out = [];
    (streams || []).forEach(function (s) {
      if (s.stream_id == null) return;
      out.push({
        id: src.id + '-live-' + s.stream_id, name: s.name || '', title: cleanName(s.name),
        logo: s.stream_icon || null, group: lc[String(s.category_id)] || 'Live',
        url: base + '/live/' + u + '/' + p + '/' + s.stream_id + '.m3u8',
        kind: 'live', sourceId: src.id, streamId: String(s.stream_id)
      });
    });
    (vod || []).forEach(function (s) {
      if (s.stream_id == null) return;
      var ext = s.container_extension || 'mp4';
      out.push({
        id: src.id + '-vod-' + s.stream_id, name: s.name || '', title: cleanName(s.name),
        logo: s.stream_icon || null, group: vc[String(s.category_id)] || 'Movies',
        url: base + '/movie/' + u + '/' + p + '/' + s.stream_id + '.' + ext,
        kind: 'movie', sourceId: src.id
      });
    });
    return out;
  }

  // ---------------------------------------------------------------- guide (Xtream short EPG)

  function decodeTitle(v) {
    var raw = String(v || '').trim();
    if (!raw) return '';
    try {
      var bin = atob(raw);
      var bytes = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
      var text = new TextDecoder('utf-8', { fatal: true }).decode(bytes).trim();
      if (text) return text;
    } catch (e) { /* not base64 */ }
    return raw;
  }

  function parseShortEPG(json) {
    var list = (json && json.epg_listings) || [];
    var out = [];
    list.forEach(function (e) {
      var start = Number(e.start_timestamp), end = Number(e.stop_timestamp || e.end_timestamp);
      var title = decodeTitle(e.title);
      if (!(start > 0) || !(end > start) || !title) return;
      out.push({ title: title, start: start * 1000, end: end * 1000 });
    });
    return out.sort(function (a, b) { return a.start - b.start; });
  }

  function nowNext(entries, now) {
    var t = now == null ? Date.now() : now;
    var up = entries.filter(function (e) { return e.end > t; });
    if (!up.length) return { now: null, next: null };
    return up[0].start <= t ? { now: up[0], next: up[1] || null } : { now: null, next: up[0] };
  }

  // ---------------------------------------------------------------- live reconnect policy

  var MAX_RECONNECTS = 4;
  function reconnectDelay(attempt) {
    return 1000 * Math.pow(2, Math.max(0, Math.min(attempt, 4) - 1));
  }

  var api = {
    cleanName: cleanName, parseM3U: parseM3U, kindOf: kindOf,
    xtreamBase: xtreamBase, xtreamApiURL: xtreamApiURL, parseXtream: parseXtream,
    decodeTitle: decodeTitle, parseShortEPG: parseShortEPG, nowNext: nowNext,
    MAX_RECONNECTS: MAX_RECONNECTS, reconnectDelay: reconnectDelay
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = api;
  else root.RamData = api;
})(this);
