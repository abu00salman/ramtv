const test = require('node:test');
const assert = require('node:assert');
const D = require('../js/data.js');

test('channel names lose quality tags, empty brackets and prefixes', () => {
  assert.strictEqual(D.cleanName('BeIN Sport 01 (FHD)'), 'BeIN Sport 01');
  assert.strictEqual(D.cleanName('Bein sport 2-720'), 'Bein sport 2');
  assert.strictEqual(D.cleanName('beIN Sports (A): BeIN Sport 02 [1080p]'), 'BeIN Sport 02');
  assert.strictEqual(D.cleanName('Channel 100'), 'Channel 100');
});

test('M3U entries keep logo, group and kind', () => {
  const list = D.parseM3U([
    '#EXTM3U',
    '#EXTINF:-1 tvg-id="mbc1" tvg-logo="http://l/1.png" group-title="News",MBC 1 HD',
    'http://h/live/u/p/1.ts',
    '#EXTINF:-1 group-title="Films",Movie X',
    'http://h/movie/u/p/9.mkv',
    'http://h/orphan.ts'
  ].join('\n'), 's1');
  assert.strictEqual(list.length, 2);
  assert.deepStrictEqual([list[0].title, list[0].logo, list[0].group, list[0].kind, list[0].epgId],
    ['MBC 1', 'http://l/1.png', 'News', 'live', 'mbc1']);
  assert.strictEqual(list[1].kind, 'movie');
});

test('Xtream base and catalogue', () => {
  assert.strictEqual(D.xtreamBase('host.test:8080/player_api.php?x=1'), 'http://host.test:8080');
  const src = { id: 's', url: 'http://h:80/', username: 'u s', password: 'p&q' };
  assert.ok(D.xtreamApiURL(src, 'get_live_streams').endsWith('/player_api.php?username=u%20s&password=p%26q&action=get_live_streams'));
  const items = D.parseXtream(src, [{ category_id: 1, category_name: 'Sport' }],
    [{ stream_id: 7, name: 'BeIN 1 HD', category_id: 1 }], [], [{ stream_id: 3, name: 'Film', container_extension: 'mkv' }]);
  assert.strictEqual(items[0].url, 'http://h:80/live/u%20s/p%26q/7.m3u8');
  assert.strictEqual(items[0].group, 'Sport');
  assert.strictEqual(items[0].streamId, '7');
  assert.ok(items[1].url.endsWith('/movie/u%20s/p%26q/3.mkv'));
});

test('short EPG decodes base64 titles and picks now/next', () => {
  const b64 = (s) => Buffer.from(s, 'utf8').toString('base64');
  const list = D.parseShortEPG({ epg_listings: [
    { title: b64('الأخبار'), start_timestamp: '2000', stop_timestamp: '3000' },
    { title: b64('Morning'), start_timestamp: 1000, stop_timestamp: 2000 },
    { title: '', start_timestamp: 3000, stop_timestamp: 4000 }
  ] });
  assert.deepStrictEqual(list.map((e) => e.title), ['Morning', 'الأخبار']);
  const r = D.nowNext(list, 1500 * 1000);
  assert.strictEqual(r.now.title, 'Morning');
  assert.strictEqual(r.next.title, 'الأخبار');
  assert.strictEqual(D.decodeTitle('Live: Match'), 'Live: Match');
});

test('live reconnect is bounded with growing delays', () => {
  assert.strictEqual(D.MAX_RECONNECTS, 4);
  assert.deepStrictEqual([1, 2, 3, 4].map(D.reconnectDelay), [1000, 2000, 4000, 8000]);
});
