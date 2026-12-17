// Local OpenSubsonic-compatible test server for Yinliu development.
// Usage: node tools/mock-server.js [port]
// Account: demo / yinliu123
const http = require('http');
const crypto = require('crypto');

const PORT = Number(process.argv[2] || 4533);
const USER = 'demo';
const PASSWORD = 'yinliu123';
const API_VERSION = '1.16.1';
const startedAt = Date.now();
const streamStallMs = Number(process.env.YINLIU_MOCK_STREAM_STALL_MS || 0);
let streamReadyAt;

function md5(value) {
  return crypto.createHash('md5').update(value, 'utf8').digest('hex');
}

function wavBuffer(durationSeconds, baseHz) {
  const sampleRate = 22050;
  const samples = Math.floor(sampleRate * durationSeconds);
  const dataSize = samples * 2;
  const buffer = Buffer.alloc(44 + dataSize);
  buffer.write('RIFF', 0);
  buffer.writeUInt32LE(36 + dataSize, 4);
  buffer.write('WAVE', 8);
  buffer.write('fmt ', 12);
  buffer.writeUInt32LE(16, 16);
  buffer.writeUInt16LE(1, 20);
  buffer.writeUInt16LE(1, 22);
  buffer.writeUInt32LE(sampleRate, 24);
  buffer.writeUInt32LE(sampleRate * 2, 28);
  buffer.writeUInt16LE(2, 32);
  buffer.writeUInt16LE(16, 34);
  buffer.write('data', 36);
  buffer.writeUInt32LE(dataSize, 40);
  for (let i = 0; i < samples; i++) {
    const t = i / sampleRate;
    const fade = Math.min(1, t * 8, (durationSeconds - t) * 8);
    const env = 0.16 * Math.max(0, fade);
    const vibrato = 1 + 0.0025 * Math.sin(2 * Math.PI * 5 * t);
    const tone = Math.sin(2 * Math.PI * baseHz * vibrato * t)
      + 0.35 * Math.sin(2 * Math.PI * baseHz * 1.5 * t)
      + 0.18 * Math.sin(2 * Math.PI * baseHz * 2 * t);
    buffer.writeInt16LE(Math.round(Math.max(-1, Math.min(1, tone * env)) * 32767), 44 + i * 2);
  }
  return buffer;
}

function svgCover(index, title, palette) {
  const [a, b, c] = palette;
  const rings = [0, 1, 2, 3].map(i => `<circle cx="330" cy="92" r="${82 - i * 18}" fill="none" stroke="${c}" stroke-opacity="${0.12 + i * 0.05}" stroke-width="2"/>`).join('');
  const bars = [28, 58, 96, 74, 44, 62, 30].map((h, i) => `<rect x="${76 + i * 28}" y="${322 - h}" width="14" height="${h}" rx="7" fill="${c}" fill-opacity="${0.35 + (i % 3) * 0.2}"/>`).join('');
  return `<svg xmlns="http://www.w3.org/2000/svg" width="360" height="360" viewBox="0 0 360 360">
  <defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${a}"/><stop offset="1" stop-color="${b}"/></linearGradient></defs>
  <rect width="360" height="360" fill="url(#g)"/>
  ${rings}
  <circle cx="278" cy="70" r="12" fill="${c}" fill-opacity="0.9"/>
  <g>${bars}</g>
  <text x="24" y="34" font-family="sans-serif" font-size="12" letter-spacing="2.4" fill="${c}" fill-opacity="0.9">YINLIU · DEMO LIBRARY</text>
  <text x="24" y="346" font-family="sans-serif" font-size="15" font-weight="600" fill="#ffffff" fill-opacity="0.92">${title.replace(/[<>&]/g, '')}</text>
</svg>`;
}

const palettes = [
  ['#1d6b72', '#102b4a', '#9af5e1'],
  ['#a75463', '#322047', '#ffd1c3'],
  ['#4e6f54', '#163136', '#d2f1b8'],
  ['#b27545', '#332033', '#ffe0b2'],
  ['#3d62a8', '#161b3c', '#b6d2ff'],
  ['#6849a8', '#241b45', '#dcc7ff'],
  ['#2f7f8a', '#162844', '#b9f4ff'],
  ['#8b5f41', '#2b1e25', '#ffd9b4'],
];

const artists = [
  { id: 'ar-1', name: '北岸电台', albumIds: ['al-1', 'al-5'] },
  { id: 'ar-2', name: '林间慢车', albumIds: ['al-2', 'al-6'] },
  { id: 'ar-3', name: '蓝调候机室', albumIds: ['al-3', 'al-7'] },
  { id: 'ar-4', name: '午夜温室', albumIds: ['al-4', 'al-8'] },
  { id: 'ar-5', name: '回声地图', albumIds: [] },
];

const albumDefs = [
  ['al-1', '潮汐来信', 'ar-1', 2024, ['海风经过站台', '灯塔以东', '潮汐来信', '盐味的梦']],
  ['al-2', '慢车窗外', 'ar-2', 2023, ['六月站台', '穿过稻田', '靠窗的位置', '下一站晴天']],
  ['al-3', '晚班蓝调', 'ar-3', 2022, ['十一点零五分', '旧候机楼', '缓慢降落', '夜航信标']],
  ['al-4', '温室夜间开放', 'ar-4', 2025, ['玻璃屋顶', '蕨类植物', '凌晨的雾', '夜间开放']],
  ['al-5', '北岸旧闻', 'ar-1', 2021, ['旧邮局', '灰蓝色港口', '北岸旧闻']],
  ['al-6', '沿途风景', 'ar-2', 2024, ['山脚小镇', '白噪音旅行', '沿途风景']],
  ['al-7', '候机室', 'ar-3', 2025, ['出发大厅', '二十分钟', '候机室']],
  ['al-8', '露水与霓虹', 'ar-4', 2024, ['露水', '霓虹花园', '凌晨四点']],
];

const songs = [];
const albums = [];
const songById = new Map();
const albumById = new Map();
let sequence = 0;
for (const [id, name, artistId, year, titles] of albumDefs) {
  const artist = artists.find(item => item.id === artistId);
  const paletteIndex = sequence % palettes.length;
  const album = {
    id, name, artistId, artist: artist.name, year, paletteIndex,
    coverArt: 'cover-' + id, songIds: [], durations: [], created: startedAt - sequence * 3600000,
  };
  for (let track = 0; track < titles.length; track++) {
    sequence++;
    const songId = `tr-${sequence}`;
    const durationSeconds = titleDuration(titles[track]);
    const song = {
      id: songId, title: titles[track], albumId: id, album: name, artistId, artist: artist.name,
      coverArt: album.coverArt, durationSeconds, track: track + 1, discNumber: 1, year,
      suffix: 'wav', contentType: 'audio/wav', baseHz: 174 + (sequence % 9) * 17,
      paletteIndex, playCount: (sequence * 7) % 19,
    };
    songs.push(song);
    songById.set(songId, song);
    album.songIds.push(songId);
    album.durations.push(durationSeconds);
  }
  album.songCount = album.songIds.length;
  album.durationSeconds = album.durations.reduce((a, b) => a + b, 0);
  albums.push(album);
  albumById.set(id, album);
}

function titleDuration(title) {
  return 14 + (title.length * 3) % 8;
}

const wavCache = new Map();
for (const song of songs) {
  wavCache.set(song.id, wavBuffer(song.durationSeconds, song.baseHz));
}

function songJson(song) {
  return {
    id: song.id, parent: song.albumId, isDir: false, title: song.title, album: song.album,
    artist: song.artist, albumId: song.albumId, artistId: song.artistId, coverArt: song.coverArt,
    duration: song.durationSeconds, track: song.track, discNumber: song.discNumber, year: song.year,
    suffix: song.suffix, contentType: song.contentType, size: wavCache.get(song.id).length,
    playCount: song.playCount, type: 'music',
  };
}

function albumJson(album, withSongs) {
  const json = {
    id: album.id, name: album.name, artist: album.artist, artistId: album.artistId,
    coverArt: album.coverArt, songCount: album.songCount, duration: album.durationSeconds,
    year: album.year, created: new Date(album.created).toISOString(), genre: 'Indie',
  };
  if (withSongs) json.song = album.songIds.map(id => songJson(songById.get(id)));
  return json;
}

function artistJson(artist, withAlbums) {
  const json = { id: artist.id, name: artist.name, albumCount: artist.albumIds.length, coverArt: artist.albumIds.length ? 'cover-' + artist.albumIds[0] : undefined };
  if (withAlbums) json.album = artist.albumIds.map(id => albumJson(albumById.get(id), false));
  return json;
}

let playlistCounter = 0;
const playlists = [
  { id: 'pl-1', name: '清晨通勤', owner: USER, songIds: ['tr-1', 'tr-5', 'tr-11', 'tr-21'], coverArt: 'cover-al-1', created: new Date(startedAt - 86400000).toISOString() },
  { id: 'pl-2', name: '夜晚慢下来', owner: USER, songIds: ['tr-9', 'tr-10', 'tr-13', 'tr-27', 'tr-28'], coverArt: 'cover-al-3', created: new Date(startedAt - 172800000).toISOString() },
];
const playlistById = new Map(playlists.map(item => [item.id, item]));

function playlistJson(playlist, withEntries = true) {
  playlist.songIds = playlist.songIds.filter(id => songById.has(id));
  const json = {
    id: playlist.id, name: playlist.name, owner: playlist.owner, coverArt: playlist.coverArt,
    songCount: playlist.songIds.length, duration: playlist.songIds.reduce((sum, id) => sum + songById.get(id).durationSeconds, 0),
    created: playlist.created, changed: new Date().toISOString(),
  };
  if (withEntries) json.entry = playlist.songIds.map(id => songJson(songById.get(id)));
  return json;
}

const favorites = new Set(['tr-2', 'tr-9']);
const starredAt = new Map();
const scrobbleLog = [];

function responseOk(body) {
  return { status: 'ok', version: API_VERSION, type: 'yinliu-demo', serverVersion: '1.0.0', openSubsonic: true, ...body };
}

function errorResponse(code, message) {
  return { status: 'failed', version: API_VERSION, type: 'yinliu-demo', serverVersion: '1.0.0', openSubsonic: true, error: { code, message } };
}

function checkAuth(params) {
  if (params.u !== USER) return 40;
  if (params.t && params.s) {
    return params.t.toLowerCase() === md5(PASSWORD + params.s) ? 0 : 40;
  }
  if (params.p) {
    if (params.p.startsWith('enc:')) {
      try {
        const decoded = Buffer.from(params.p.slice(4), 'hex').toString('utf8');
        return decoded === PASSWORD ? 0 : 40;
      } catch { return 40; }
    }
    return params.p === PASSWORD ? 0 : 40;
  }
  return 10;
}

function sendJson(res, body, status = 200) {
  const data = JSON.stringify(body);
  res.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', 'Content-Length': Buffer.byteLength(data), 'Cache-Control': 'no-store' });
  res.end(data);
}

function songSearch(song, query) {
  const haystack = `${song.title} ${song.album} ${song.artist}`.toLowerCase();
  return query.toLowerCase().split(/\s+/).every(part => haystack.includes(part));
}

function requestHandler(req, res) {
  let url;
  try {
    url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  } catch {
    res.writeHead(400); res.end(); return;
  }
  const path = url.pathname;
  const params = Object.fromEntries(url.searchParams.entries());
  if (path === '/' && req.method === 'GET') {
    sendJson(res, { name: 'Yinliu demo OpenSubsonic server', account: USER, endpoints: ['/rest/ping.view'], albums: albums.length, songs: songs.length });
    return;
  }
  if (path === '/favicon.ico') {
    res.writeHead(204); res.end(); return;
  }
  let method = '';
  if (path.startsWith('/rest/') && path.endsWith('.view')) {
    method = path.slice(6, -5);
  } else if (path.startsWith('/rest/')) {
    method = path.slice(6);
  }
  if (!method) {
    sendJson(res, { error: 'Not found. Use /rest/ping.view' }, 404);
    return;
  }
  if (method === 'ping') {
    const auth = checkAuth(params);
    sendJson(res, auth === 0 ? { 'subsonic-response': responseOk({}) } : { 'subsonic-response': errorResponse(auth, auth === 40 ? 'Wrong username or password' : 'Missing authentication') });
    return;
  }
  const auth = checkAuth(params);
  if (auth !== 0) {
    sendJson(res, { 'subsonic-response': errorResponse(auth, auth === 40 ? 'Wrong username or password' : 'Missing authentication') });
    return;
  }
  const response = dispatch(method, params, req, res);
  if (response === null) return;
  sendJson(res, { 'subsonic-response': response });
}

function dispatch(method, params, req, res) {
  switch (method) {
    case 'getUser':
      return responseOk({ user: { username: USER, scrobblingEnabled: true, adminRole: false, settingsRole: false, downloadRole: true, uploadRole: false, playlistRole: true, coverArtRole: false, commentRole: false, podcastRole: false, shareRole: false, videoConversionRole: false, folder: [1] } });
    case 'getAlbumList2': {
      const size = clamp(Number(params.size || 20), 1, 100);
      const offset = Math.max(0, Number(params.offset || 0));
      let ordered = [...albums];
      switch (params.type || 'alphabeticalByName') {
        case 'recent': ordered.sort((a, b) => b.created - a.created); break;
        case 'frequent': ordered.sort((a, b) => albumPlays(b) - albumPlays(a)); break;
        case 'random': ordered = shuffle(ordered); break;
        case 'newest': ordered.sort((a, b) => b.year - a.year); break;
        case 'alphabeticalByName': default: ordered.sort((a, b) => a.name.localeCompare(b.name, 'zh-Hans-CN')); break;
      }
      return responseOk({ albumList2: { album: ordered.slice(offset, offset + size).map(album => albumJson(album, false)) } });
    }
    case 'getRandomSongs': {
      const size = clamp(Number(params.size || 10), 1, 100);
      return responseOk({ randomSongs: { song: shuffle([...songs]).slice(0, size).map(songJson) } });
    }
    case 'getArtists': {
      const groups = new Map();
      for (const artist of artists) {
        const letter = 'A';
        if (!groups.has(letter)) groups.set(letter, []);
        groups.get(letter).push(artistJson(artist, false));
      }
      return responseOk({ artists: { ignoredArticles: 'The El La Los Las Le Les', index: [...groups.entries()].map(([name, artist]) => ({ name, artist })) } });
    }
    case 'getArtist': {
      const artist = artists.find(item => item.id === params.id);
      if (!artist) return errorResponse(70, 'Artist not found');
      return responseOk({ artist: artistJson(artist, true) });
    }
    case 'getAlbum': {
      const album = albumById.get(params.id);
      if (!album) return errorResponse(70, 'Album not found');
      return responseOk({ album: albumJson(album, true) });
    }
    case 'getPlaylists':
      return responseOk({ playlists: { playlist: playlists.map(item => playlistJson(item, false)) } });
    case 'getPlaylist': {
      const playlist = playlistById.get(params.id);
      if (!playlist) return errorResponse(70, 'Playlist not found');
      return responseOk({ playlist: playlistJson(playlist, true) });
    }
    case 'createPlaylist': {
      const name = (params.name || '').trim() || `歌单 ${++playlistCounter}`;
      const playlist = { id: 'pl-' + Date.now().toString(36) + '-' + (++playlistCounter), name, owner: USER, songIds: [], coverArt: '', created: new Date().toISOString() };
      playlists.push(playlist);
      playlistById.set(playlist.id, playlist);
      const songIds = collect(params, 'songId');
      playlist.songIds.push(...songIds.filter(id => songById.has(id)));
      refreshPlaylistCover(playlist);
      return responseOk({ playlist: playlistJson(playlist, true) });
    }
    case 'updatePlaylist': {
      const playlist = playlistById.get(params.playlistId);
      if (!playlist) return errorResponse(70, 'Playlist not found');
      if (params.name != null && params.name.trim()) playlist.name = params.name.trim();
      if (params.comment != null) { /* demo server does not persist comments */ }
      if (params.public != null) { /* visibility is not enforced by demo */ }
      const removals = collect(params, 'songIndexToRemove').map(Number).filter(Number.isInteger).sort((a, b) => b - a);
      for (const index of removals) {
        if (index >= 0 && index < playlist.songIds.length) playlist.songIds.splice(index, 1);
      }
      const additions = collect(params, 'songIdToAdd').filter(id => songById.has(id));
      playlist.songIds.push(...additions);
      refreshPlaylistCover(playlist);
      return responseOk({});
    }
    case 'deletePlaylist': {
      const index = playlists.findIndex(item => item.id === params.id);
      if (index < 0) return errorResponse(70, 'Playlist not found');
      playlistById.delete(params.id);
      playlists.splice(index, 1);
      return responseOk({});
    }
    case 'getStarred2':
      return responseOk({ starred2: { song: [...favorites].map(id => songById.get(id)).filter(Boolean).map(songJson), album: [], artist: [] } });
    case 'star': {
      const song = songById.get(params.id);
      if (!song) return errorResponse(70, 'Song not found');
      favorites.add(params.id);
      starredAt.set(params.id, new Date().toISOString());
      return responseOk({});
    }
    case 'unstar': {
      favorites.delete(params.id);
      starredAt.delete(params.id);
      return responseOk({});
    }
    case 'search3': {
      const query = (params.query || '').trim();
      const artistLimit = clamp(Number(params.artistCount || 12), 0, 100);
      const albumLimit = clamp(Number(params.albumCount || 20), 0, 100);
      const songLimit = clamp(Number(params.songCount || 40), 0, 200);
      const artistMatches = !query ? [] : artists.filter(item => item.name.toLowerCase().includes(query.toLowerCase())).slice(0, artistLimit).map(item => artistJson(item, false));
      const albumMatches = !query ? [] : albums.filter(item => `${item.name} ${item.artist}`.toLowerCase().includes(query.toLowerCase())).slice(0, albumLimit).map(item => albumJson(item, false));
      const songMatches = !query ? [] : songs.filter(song => songSearch(song, query)).slice(0, songLimit).map(songJson);
      return responseOk({ searchResult3: { artist: artistMatches, album: albumMatches, song: songMatches } });
    }
    case 'getLyricsBySongId': {
      const song = songById.get(params.id);
      if (!song) return responseOk({ lyricsList: { structuredLyrics: [] } });
      const lines = [
        `《${song.title}》`, '', `来自专辑《${song.album}》`, `由 ${song.artist} 创作`,
        '', '窗外的光慢慢落下', '耳机里藏着另一片海', '脚步跟着旋律向前', '把今天留在这一拍',
        '', `— ${song.artist} · 音流演示歌词 —`,
      ];
      return responseOk({ lyricsList: { structuredLyrics: [{ lang: 'zzz', synced: song.id === 'tr-1', line: lines.map((value, index) => ({ start: index * 1000, value })) }] } });
    }
    case 'getCoverArt': {
      const coverId = String(params.id || '');
      let paletteIndex = 0;
      if (coverId.startsWith('cover-al-')) {
        const album = albumById.get(coverId.slice(6));
        if (album) paletteIndex = album.paletteIndex;
      } else if (coverId.startsWith('al-')) {
        const album = albumById.get(coverId);
        if (album) paletteIndex = album.paletteIndex;
      } else {
        paletteIndex = hashString(coverId) % palettes.length;
      }
      const svg = svgCover(paletteIndex, coverId.replace(/^cover-/, ''), palettes[paletteIndex]);
      res.writeHead(200, { 'Content-Type': 'image/svg+xml; charset=utf-8', 'Content-Length': Buffer.byteLength(svg), 'Cache-Control': 'max-age=86400' });
      res.end(svg);
      return null;
    }
    case 'stream':
    case 'download': {
      const song = songById.get(params.id);
      if (!song) return errorResponse(70, 'Song not found');
      if (method === 'stream' && song.id === 'tr-1' && streamStallMs > 0) {
        streamReadyAt ??= Date.now() + streamStallMs;
        const remaining = streamReadyAt - Date.now();
        if (remaining > 0) {
          const timer = setTimeout(() => dispatch(method, params, req, res), remaining);
          res.once('close', () => clearTimeout(timer));
          return null;
        }
        console.log(`Test stream ready: ${params.format}/${params.maxBitRate}`);
      }
      const data = wavCache.get(song.id);
      const range = /^bytes=(\d*)-(\d*)$/.exec(req.headers.range || '');
      const headers = { 'Content-Type': 'audio/wav', 'Accept-Ranges': 'bytes', 'Cache-Control': 'no-store' };
      if (range) {
        const start = range[1] === '' ? Math.max(0, data.length - Number(range[2])) : Number(range[1]);
        const end = range[1] === '' || range[2] === '' ? data.length - 1 : Math.min(data.length - 1, Number(range[2]));
        if (start > end || start >= data.length) {
          res.writeHead(416, { 'Content-Range': `bytes */${data.length}` }); res.end(); return null;
        }
        res.writeHead(206, { ...headers, 'Content-Range': `bytes ${start}-${end}/${data.length}`, 'Content-Length': end - start + 1 });
        res.end(req.method === 'HEAD' ? undefined : data.subarray(start, end + 1));
      } else {
        res.writeHead(200, { ...headers, 'Content-Length': data.length });
        res.end(req.method === 'HEAD' ? undefined : data);
      }
      return null;
    }
    case 'scrobble': {
      scrobbleLog.push({ id: params.id, time: params.time || Date.now(), submission: params.submission !== 'false' });
      return responseOk({});
    }
    default:
      return errorResponse(0, `Endpoint "${method}" is not implemented by the demo server`);
  }
}

function clamp(value, min, max) {
  return Math.max(min, Math.min(max, Number.isFinite(value) ? value : min));
}

function shuffle(items) {
  for (let i = items.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    [items[i], items[j]] = [items[j], items[i]];
  }
  return items;
}

function hashString(value) {
  let hash = 0;
  for (let i = 0; i < value.length; i++) hash = ((hash << 5) - hash + value.charCodeAt(i)) | 0;
  return Math.abs(hash);
}

function collect(params, name) {
  return Object.entries(params).filter(([key]) => key === name).map(([, value]) => value);
}

function albumPlays(album) {
  return album.songIds.reduce((sum, id) => sum + songById.get(id).playCount, 0);
}

function refreshPlaylistCover(playlist) {
  playlist.coverArt = playlist.songIds.length ? songById.get(playlist.songIds[0]).coverArt : '';
}

const server = http.createServer(requestHandler);
server.requestTimeout = 0;
server.listen(PORT, process.env.YINLIU_MOCK_HOST || '0.0.0.0', () => {
  console.log(`Yinliu demo OpenSubsonic server listening on http://127.0.0.1:${PORT}`);
  console.log(`Account: ${USER} / ${PASSWORD}`);
  console.log(`Library: ${albums.length} albums, ${songs.length} generated WAV tracks, ${playlists.length} playlists`);
  console.log('From Android Emulator use http://10.0.2.2:' + PORT + '; with adb reverse use http://127.0.0.1:' + PORT);
});
