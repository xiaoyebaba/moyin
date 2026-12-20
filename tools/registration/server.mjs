import { createHash, randomBytes } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { DatabaseSync } from 'node:sqlite';

const publicOrigin = 'https://music.moyin.us.ci';
const port = readPort('REGISTRATION_PORT', 4540);
const localOrigin = `http://127.0.0.1:${port}`;
const navidromeOrigin = `http://127.0.0.1:${readPort('REGISTRATION_NAVIDROME_PORT', 4534)}`;
const musicDlOrigin = `http://127.0.0.1:${readPort('REGISTRATION_MUSIC_DL_PORT', 8090)}`;
const musicDlDatabase = process.env.REGISTRATION_MUSIC_DL_DATABASE;
const requestBasePath = '/register/request';
const invitePattern = /^[A-Za-z0-9_-]{32}$/;
const usernamePattern = /^[a-z0-9][a-z0-9_.-]{2,31}$/;
const digest = value => createHash('sha256').update(value).digest('hex');

const command = process.argv[2] ?? 'serve';
if (command === 'verify') {
  await login(await credentials(false));
  console.log('Navidrome administrator authentication succeeded.');
} else if (command === 'invite' || command === 'serve') {
  const database = process.env.REGISTRATION_DATABASE;
  if (!database) throw new Error('Set REGISTRATION_DATABASE to a local SQLite path.');
  const db = new DatabaseSync(database, { timeout: 3000 });
  db.exec(`CREATE TABLE IF NOT EXISTS invites (hash TEXT PRIMARY KEY, expires INTEGER NOT NULL, claimed_by TEXT);
    CREATE TABLE IF NOT EXISTS music_requests (id TEXT PRIMARY KEY, username TEXT NOT NULL, title TEXT NOT NULL, artist TEXT NOT NULL, version TEXT NOT NULL, song TEXT NOT NULL, status TEXT NOT NULL, created INTEGER NOT NULL, error TEXT DEFAULT '', path TEXT DEFAULT '')`);
  for (const column of ['error TEXT DEFAULT \'\'', 'path TEXT DEFAULT \'\'']) {
    try { db.exec(`ALTER TABLE music_requests ADD COLUMN ${column}`); } catch (error) {
      if (!String(error.message).includes('duplicate column name')) throw error;
    }
  }
  if (command === 'invite') {
    const days = Number(process.argv[3] ?? 7);
    if (!Number.isInteger(days) || days < 1 || days > 30) throw new Error('Choose 1–30 days.');
    const code = randomBytes(24).toString('base64url');
    db.prepare('INSERT INTO invites (hash, expires) VALUES (?, ?)').run(digest(code), Date.now() + days * 86_400_000);
    console.log(`${publicOrigin}/register/#${code}`);
  } else {
    if (!musicDlDatabase) throw new Error('Set REGISTRATION_MUSIC_DL_DATABASE to the go-music-dl task database.');
    await serve(db, await credentials(true));
  }
} else {
  throw new Error('Use serve, verify, or invite [days].');
}

function readPort(name, fallback) {
  const port = Number(process.env[name] ?? fallback);
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error(`Invalid ${name}.`);
  return port;
}

async function credentials(requireMusicDl) {
  if (process.stdin.isTTY) throw new Error('Start this command with registration.ps1.');
  let input = '';
  for await (const chunk of process.stdin.setEncoding('utf8')) input += chunk;
  let account;
  try { account = JSON.parse(input); } catch { throw new Error('Invalid administrator credential input.'); }
  const { username, password, musicDlUsername, musicDlPassword } = account ?? {};
  if (!username || !password) throw new Error('Navidrome administrator credentials are required.');
  if (requireMusicDl && (!musicDlUsername || !musicDlPassword)) throw new Error('go-music-dl administrator credentials are required.');
  return { username, password, musicDlUsername, musicDlPassword };
}

async function navidromePost(path, payload, headers = {}) {
  return fetch(navidromeOrigin + path, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
    headers: { 'Content-Type': 'application/json', ...headers },
    body: JSON.stringify(payload),
  });
}

async function login(account) {
  const response = await navidromePost('/auth/login', account);
  const session = await response.json();
  if (!response.ok || session.isAdmin !== true || typeof session.token !== 'string') {
    throw new Error('Navidrome administrator authentication failed.');
  }
  return session.token;
}

async function loginMusicDl(username, password) {
  const body = new URLSearchParams({ username, password });
  const response = await fetch(`${musicDlOrigin}/music/login`, { method: 'POST', redirect: 'manual', signal: AbortSignal.timeout(10_000), headers: { 'Content-Type': 'application/x-www-form-urlencoded', Origin: musicDlOrigin }, body });
  const cookie = response.headers.getSetCookie().map(value => value.split(';')[0]).find(value => value.startsWith('music_dl_session='));
  if (![302, 303].includes(response.status) || !cookie) throw new Error('go-music-dl administrator login failed.');
  return cookie;
}

async function navidromeAuthenticate(account) {
  const response = await navidromePost('/auth/login', account);
  const session = await response.json();
  if (!response.ok || typeof session.username !== 'string' || typeof session.token !== 'string') throw new Error('Invalid Navidrome credentials.');
  return { username: session.username, token: session.token };
}

function readSessionId(request) {
  const cookie = request.headers.cookie ?? '';
  return cookie.split(';').map(value => value.trim()).find(value => value.startsWith('moyin_request='))?.slice('moyin_request='.length) ?? '';
}

function requestSession(request, sessions) {
  const id = readSessionId(request);
  const session = sessions.get(id);
  if (!session || session.expires <= Date.now()) {
    if (id) sessions.delete(id);
    return null;
  }
  return session;
}

async function serve(db, admin) {
  const musicDlDb = new DatabaseSync(musicDlDatabase, { readOnly: true, timeout: 3000 });
  const assets = new Map(await Promise.all([
    ['/register/', 'index.html', 'text/html'],
    ['/register/register.css', 'register.css', 'text/css'],
    ['/register/register.js', 'register.js', 'text/javascript'],
    [`${requestBasePath}/`, 'request.html', 'text/html'],
    [`${requestBasePath}/request.css`, 'request.css', 'text/css'],
    [`${requestBasePath}/request.js`, 'request.js', 'text/javascript'],
  ].map(async ([route, file, type]) => [route, [await readFile(new URL(file, import.meta.url)), `${type}; charset=utf-8`]])));
  const reserve = db.prepare('UPDATE invites SET claimed_by = ? WHERE hash = ? AND expires > ? AND claimed_by IS NULL');
  const release = db.prepare('UPDATE invites SET claimed_by = NULL WHERE hash = ? AND claimed_by = ?');
  const attemptedInvites = new Map();
  let budget = 60;
  let token = await login(admin);
  let musicDlCookie = await loginMusicDl(admin.musicDlUsername, admin.musicDlPassword);
  let creating = false;
  const sessions = new Map();
  setInterval(() => { budget = 60; attemptedInvites.clear(); }, 60_000).unref();

  const server = createServer({ requestTimeout: 15_000, headersTimeout: 10_000 }, async (request, response) => {
    response.setHeader('Cache-Control', 'no-store');
    response.setHeader('Referrer-Policy', 'no-referrer');
    response.setHeader('X-Content-Type-Options', 'nosniff');
    response.setHeader('Content-Security-Policy', "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
    const reply = (status, code) => {
      response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8' });
      response.end(JSON.stringify({ code }));
    };
    const path = request.url?.split('?')[0];
    if (request.method === 'GET' && path === '/register') {
      response.writeHead(308, { Location: '/register/' });
      return response.end();
    }
    const asset = assets.get(path);
    if (request.method === 'GET' && asset) {
      response.writeHead(200, { 'Content-Type': asset[1] });
      return response.end(asset[0]);
    }
    if (request.method === 'GET' && path === `${requestBasePath}`) {
      response.writeHead(308, { Location: `${requestBasePath}/` });
      return response.end();
    }
    if (request.method === 'GET' && path === `${requestBasePath}/status`) return reply(200, requestSession(request, sessions) ? 'signed_in' : 'signed_out');
    if (request.method === 'GET' && path === `${requestBasePath}/history`) {
      const session = requestSession(request, sessions);
      if (!session) return reply(401, 'sign_in_required');
      response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      const requests = db.prepare('SELECT id, title, artist, version, status, created FROM music_requests WHERE username = ? ORDER BY created DESC LIMIT 30').all(session.username);
      const taskStatus = musicDlDb.prepare('SELECT status FROM download_tasks WHERE request_key = ? AND removed = 0 LIMIT 1');
      const saveStatus = db.prepare('UPDATE music_requests SET status = ? WHERE id = ?');
      for (const item of requests) {
        const task = taskStatus.get(`${item.id}:0`);
        if (task) {
          saveStatus.run(task.status, item.id);
          item.status = task.status;
          item.error = task.status === 'failed' ? '音源下载失败，请再试另一个版本或音源。' : '';
        }
      }
      return response.end(JSON.stringify({ code: 'ok', requests }));
    }
    const requestPath = path.startsWith(`${requestBasePath}/`) ? path.slice(requestBasePath.length) : '';
    if (request.method !== 'POST' || !['/register/account', '/login', '/logout', '/search', '/download'].includes(path === '/register/account' ? path : requestPath)) return reply(404, 'not_found');
    if (![publicOrigin, localOrigin].includes(request.headers.origin)) return reply(403, 'origin');
    if (request.headers['content-type']?.split(';')[0] !== 'application/json') return reply(415, 'invalid_input');
    if (budget <= 0) return reply(429, 'rate_limit');
    budget -= 1;

    let input;
    try {
      const chunks = [];
      let bytes = 0;
      for await (const chunk of request.iterator({ destroyOnReturn: false })) {
        bytes += chunk.length;
        if (bytes > 2048) {
          response.setHeader('Connection', 'close');
          return reply(413, 'invalid_input');
        }
        chunks.push(chunk);
      }
      input = JSON.parse(Buffer.concat(chunks).toString('utf8'));
    } catch {
      return reply(400, 'invalid_input');
    }
    if (requestPath === '/login') {
      const { username, password } = input ?? {};
      if (typeof username !== 'string' || typeof password !== 'string' || !username || password.length > 1024) return reply(400, 'invalid_input');
      try {
        const account = await navidromeAuthenticate({ username, password });
        const id = randomBytes(32).toString('base64url');
        sessions.set(id, { username: account.username, token: account.token, expires: Date.now() + 8 * 60 * 60_000, candidates: [] });
        response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Set-Cookie': `moyin_request=${id}; Path=${requestBasePath}; Max-Age=28800; HttpOnly; Secure; SameSite=Strict` });
        return response.end(JSON.stringify({ code: 'signed_in', username: account.username }));
      } catch {
        return reply(401, 'invalid_credentials');
      }
    }
    if (requestPath === '/logout') {
      const id = readSessionId(request);
      if (id) sessions.delete(id);
      response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8', 'Set-Cookie': `moyin_request=; Path=${requestBasePath}; Max-Age=0; HttpOnly; Secure; SameSite=Strict` });
      return response.end(JSON.stringify({ code: 'signed_out' }));
    }
    const session = requestPath ? requestSession(request, sessions) : null;
    if (requestPath && !session) return reply(401, 'sign_in_required');
    if (requestPath && budget <= 0) return reply(429, 'rate_limit');
    if (requestPath) budget -= 1;
    if (requestPath === '/search') {
      const title = cleanText(input?.title, 100);
      const artist = cleanText(input?.artist, 100);
      const version = cleanText(input?.version, 100);
      if (!title) return reply(400, 'missing_title');
      try {
        const query = [title, artist, version].filter(Boolean).join(' ');
        const url = `${musicDlOrigin}/music/search?q=${encodeURIComponent(query)}&type=song&sources=qq&sources=netease&sources=kuwo&sources=kugou&sources=migu`;
        const searchResponse = await fetch(url, { signal: AbortSignal.timeout(20_000) });
        if (!searchResponse.ok) throw new Error(`go-music-dl returned ${searchResponse.status}`);
        const html = await searchResponse.text();
        const candidates = parseMusicDlCandidates(html).filter(candidate =>
          matchesRequest(candidate, title, artist)).slice(0, 20);
        session.candidates = candidates;
        response.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
        return response.end(JSON.stringify({ code: 'ok', candidates }));
      } catch (error) {
        console.error(`Music search failed (${error.message}).`);
        return reply(503, 'search_unavailable');
      }
    }
    if (requestPath === '/download') {
      const index = Number(input?.index);
      const candidate = Number.isInteger(index) && index >= 0 ? session.candidates[index] : null;
      if (!candidate || !['qq', 'netease', 'kuwo', 'kugou', 'migu'].includes(candidate.source)) return reply(400, 'search_again');
      const recentRequests = db.prepare("SELECT COUNT(*) AS count FROM music_requests WHERE username = ? AND created > ? AND status <> 'failed'").get(session.username, Date.now() - 60 * 60_000);
      if (recentRequests.count >= 3) return reply(429, 'download_rate_limit');
      const id = `moyin-${randomBytes(9).toString('hex')}`;
      try {
        const queue = await fetch(`${musicDlOrigin}/music/api/downloads/queue`, {
          method: 'POST', signal: AbortSignal.timeout(15_000),
          headers: { 'Content-Type': 'application/json', Origin: musicDlOrigin, 'X-Requested-With': 'XMLHttpRequest', Cookie: musicDlCookie },
          body: JSON.stringify({ request_id: id, songs: [{ ...candidate, embed: true }] }),
        });
        const body = await queue.text();
        if (!queue.ok) throw new Error(`download queue returned ${queue.status}: ${body.slice(0, 180)}`);
        db.prepare('INSERT INTO music_requests (id, username, title, artist, version, song, status, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?)').run(id, session.username, cleanText(input?.title, 100) || candidate.name, cleanText(input?.artist, 100), cleanText(input?.version, 100), JSON.stringify(candidate), 'queued', Date.now());
        response.writeHead(202, { 'Content-Type': 'application/json; charset=utf-8' });
        return response.end(JSON.stringify({ code: 'queued', id, message: '已加入下载队列，完成后会进入 Navidrome 待入库目录。' }));
      } catch (error) {
        console.error(`Music download failed (${error.message}).`);
        return reply(503, 'download_unavailable');
      }
    }
    const { invite, username, password } = input ?? {};
    if (typeof invite !== 'string' || typeof username !== 'string' || !usernamePattern.test(username) ||
        typeof password !== 'string' || password.length < 10 || Buffer.byteLength(password) > 72) {
      return reply(400, 'invalid_input');
    }
    if (!invitePattern.test(invite)) return reply(422, 'invalid_invite');
    if (creating) return reply(503, 'busy');
    const hash = digest(invite);
    try {
      if ((attemptedInvites.get(hash) ?? 0) >= 5) return reply(429, 'rate_limit');
      if (!reserve.run(username, hash, Date.now()).changes) return reply(422, 'invalid_invite');
    } catch {
      return reply(503, 'busy');
    }
    attemptedInvites.set(hash, (attemptedInvites.get(hash) ?? 0) + 1);
    creating = true;
    let writeMayHaveOccurred = false;
    try {
      const payload = { userName: username, name: username, password, isAdmin: false };
      writeMayHaveOccurred = true;
      let result = await navidromePost('/api/user/', payload, { 'X-ND-Authorization': `Bearer ${token}` });
      if ([401, 403].includes(result.status)) {
        writeMayHaveOccurred = false;
        await result.body?.cancel();
        token = await login(admin);
        writeMayHaveOccurred = true;
        result = await navidromePost('/api/user/', payload, { 'X-ND-Authorization': `Bearer ${token}` });
      }
      const status = result.status;
      if (result.ok) {
        await result.body?.cancel().catch(() => {});
        return reply(201, 'created');
      }
      if ([400, 401, 403, 409, 422, 429].includes(status)) writeMayHaveOccurred = false;
      const duplicate = status === 409 || ([400, 422].includes(status) &&
        (await result.text()).includes('ra.validation.unique'));
      if (duplicate) {
        release.run(hash, username);
        return reply(409, 'username_taken');
      }
      throw new Error(`Navidrome returned ${status}.`);
    } catch (error) {
      if (!writeMayHaveOccurred) {
        try { release.run(hash, username); } catch { console.error('Unable to release a reserved invitation.'); }
      }
      console.error(`Account creation error (${error.message}).`);
      return reply(503, writeMayHaveOccurred ? 'unconfirmed' : 'unavailable');
    } finally {
      creating = false;
    }
  });
  server.listen(port, '127.0.0.1', () => console.log(`Registration listening at ${localOrigin}/register/`));
}

function cleanText(value, maxLength) {
  return typeof value === 'string' ? value.trim().replace(/\s+/g, ' ').slice(0, maxLength) : '';
}

function decodeHtml(value) {
  return value.replace(/&#34;|&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>');
}

function parseMusicDlCandidates(html) {
  const candidates = [];
  for (const match of html.matchAll(/<li\s+class="song-card"([^>]*)>/g)) {
    const attrs = match[1];
    const attr = name => decodeHtml(new RegExp(`${name}="([^"]*)"`).exec(attrs)?.[1] ?? '');
    const extra = decodeHtml(/data-extra='([^']*)'/.exec(attrs)?.[1] ?? '{}');
    let parsedExtra = {};
    try { parsedExtra = JSON.parse(extra); } catch { continue; }
    const candidate = { id: attr('data-id'), source: attr('data-source'), name: attr('data-name'), artist: attr('data-artist'), album: attr('data-album'), cover: attr('data-cover'), extra: JSON.stringify(parsedExtra) };
    if (candidate.id && candidate.source && candidate.name) candidates.push(candidate);
  }
  return candidates;
}

function matchesRequest(candidate, title, artist) {
  const normalize = value => value.toLowerCase().replace(/[\s\-_.()[\]【】（）]/g, '');
  const wantedTitle = normalize(title);
  const candidateTitle = normalize(candidate.name);
  const wantedArtist = normalize(artist);
  const candidateArtist = normalize(candidate.artist);
  const titleMatches = candidateTitle.includes(wantedTitle) || wantedTitle.includes(candidateTitle);
  const artistMatches = !wantedArtist || candidateArtist.includes(wantedArtist) || wantedArtist.includes(candidateArtist);
  return titleMatches && artistMatches;
}

