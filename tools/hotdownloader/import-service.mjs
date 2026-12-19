import { createServer } from 'node:http';
import { createHash, randomUUID, timingSafeEqual } from 'node:crypto';
import { constants, createWriteStream } from 'node:fs';
import * as fs from 'node:fs/promises';
import path from 'node:path';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { DatabaseSync } from 'node:sqlite';
import { fileURLToPath } from 'node:url';
import { Readable, Transform } from 'node:stream';
import { pipeline } from 'node:stream/promises';

const exec = promisify(execFile);
const tagScript = new URL('../embed-library-tags.mjs', import.meta.url);
const env = process.env;
const required = (name) => {
  if (!env[name]) throw new Error(`Set ${name}`);
  return env[name];
};
const token = required('MOYIN_IMPORT_TOKEN');
const upstreamToken = required('HOTDOWNLOADER_TOKEN');
if (token.length < 24 || upstreamToken.length < 16 || token === upstreamToken) {
  throw new Error('Configure distinct import and HotDownloader tokens');
}
const backupEndpoint = env.MOYIN_BACKUP_DOWNLOAD_URL ? new URL(env.MOYIN_BACKUP_DOWNLOAD_URL) : null;
const backupToken = env.MOYIN_BACKUP_DOWNLOAD_TOKEN;
if (backupEndpoint && (backupEndpoint.protocol !== 'https:' || backupEndpoint.username ||
    backupEndpoint.password || backupEndpoint.search || backupEndpoint.hash || !backupToken ||
    backupToken === token || backupToken === upstreamToken)) {
  throw new Error('Configure a fixed HTTPS backup endpoint with its own token');
}
const maxAudioBytes = 512 * 1024 * 1024;
const platforms = [...new Set(required('MOYIN_MUSIC_SOURCES').split(',').map((name) => name.trim()))];
if (platforms.some((name) => !['qqmusic', 'netease', 'kuwo', 'kugou'].includes(name))) {
  throw new Error('Unknown music source');
}
const bin = path.resolve(env.MOYIN_MEDIA_BIN || 'navidrome-server/bin');
const navidromeConfig = path.resolve(env.MOYIN_NAVIDROME_CONFIG || 'navidrome-server/navidrome.toml');
const windows = process.platform === 'win32';
const executable = (name) => path.join(bin, name + (windows ? '.exe' : ''));
const normalized = (value) => String(value ?? '').normalize('NFKC').trim().toLowerCase().replace(/\s+/gu, ' ');
const artistKey = (value) => normalized(value).replace(/\s*[,、]\s*/gu, ',');
const within = (root, item) => {
  const relative = path.relative(root, item);
  return relative !== '..' && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative);
};
const library = await fs.realpath(required('MOYIN_LIBRARY'));
const state = await directory(env.MOYIN_IMPORT_STATE || 'build-test/moyin-import');
const staging = await directory(env.HOTDOWNLOADER_DOWNLOAD_MOUNT || path.join(state, 'staging'));
const destination = await directory(path.join(library, 'Online'));
if (within(library, state) || within(library, staging) || within(staging, library) || !within(library, destination)) {
  throw new Error('Download staging and state must be outside the Navidrome library');
}
const navidrome = new DatabaseSync(required('MOYIN_NAVIDROME_DB'), { readOnly: true, timeout: 5000 });
const lookup = navidrome.prepare('SELECT id, title, artist, album, path FROM media_file WHERE missing = 0');
const jobs = new DatabaseSync(path.join(state, 'jobs.sqlite'));
jobs.exec(`CREATE TABLE IF NOT EXISTS job (
  id TEXT PRIMARY KEY, identity TEXT UNIQUE NOT NULL, query TEXT NOT NULL, song TEXT NOT NULL,
  upstream TEXT, state TEXT NOT NULL, message TEXT, file TEXT, track TEXT, failures INTEGER DEFAULT 0,
  download_method TEXT NOT NULL DEFAULT 'standard'
)`);
if (!jobs.prepare('PRAGMA table_info(job)').all().some(({ name }) => name === 'download_method')) {
  jobs.exec("ALTER TABLE job ADD COLUMN download_method TEXT NOT NULL DEFAULT 'standard'");
}
const getJob = jobs.prepare('SELECT * FROM job WHERE id = ?');
const getIdentity = jobs.prepare('SELECT * FROM job WHERE identity = ?');
const getQuery = jobs.prepare("SELECT * FROM job WHERE query = ? ORDER BY state = 'failed', rowid DESC LIMIT 1");
const pendingJobs = jobs.prepare("SELECT * FROM job WHERE state NOT IN ('ready','failed') ORDER BY rowid");
const createJob = jobs.prepare("INSERT OR IGNORE INTO job (id, identity, query, song, download_method, state) VALUES (?, ?, ?, ?, ?, 'queued')");
const changeSource = jobs.prepare(`UPDATE job SET query = ?, song = ?, download_method = ?, upstream = NULL,
  state = 'queued', message = NULL, failures = 0 WHERE id = ? AND state = 'failed' AND file IS NULL`);
const updateJob = jobs.prepare('UPDATE job SET upstream = ?, state = ?, message = ?, file = ?, track = ?, failures = ? WHERE id = ?');
const candidates = new Map();
const searching = new Map();
let lastScan = 0;
let working = false;
let nextWorkerRun = 0;
let workerFailures = 0;
const terminalLog = (error) => String(error.message).split('\n')[0];

async function directory(location) {
  await fs.mkdir(location, { recursive: true });
  return fs.realpath(location);
}

const digest = (value) => createHash('sha256').update(value).digest();
const validToken = (value) => timingSafeEqual(digest(value || ''), digest(`Bearer ${token}`));
const send = (response, status, data) => response.writeHead(status, {
  'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store',
}).end(JSON.stringify(data));
const summary = ({ id, state, message, track }) => ({ id, state, message, trackId: track });
const save = (job, changes) => {
  Object.assign(job, changes);
  updateJob.run(job.upstream, job.state, job.message, job.file, job.track, job.failures, job.id);
};
const identity = (song) => JSON.stringify([normalized(song.title), artistKey(song.artist), normalized(song.album)]);
const supportedQuality = (song) => song.qualities?.find((quality) => /\.(?:mp3|flac)$/i.test(quality.filename ?? ''));
const songRef = (song) => String(song.mid || song.id || '');
const exactQuery = (query, song) => {
  const parts = query.split(/\s+[-–—]\s+/u);
  const title = normalized(song.title);
  const artist = artistKey(song.artist);
  return parts.length === 1 ? query === title : parts.length === 2 && (
    (parts[0] === title && artistKey(parts[1]) === artist) ||
    (parts[1] === title && artistKey(parts[0]) === artist));
};

async function upstream(route, body) {
  const response = await fetch(new URL(route, env.HOTDOWNLOADER_URL || 'http://127.0.0.1:8787'), {
    method: body === undefined ? 'GET' : 'POST', redirect: 'error',
    headers: { Authorization: `Bearer ${upstreamToken}`, 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body), signal: AbortSignal.timeout(18000),
  });
  if (!response.ok) { await response.body?.cancel(); throw new Error(`HotDownloader HTTP ${response.status}`); }
  return response.json();
}

function enqueue(query, song, { manual = false, method = 'standard' } = {}) {
  const existing = lookup.all().find((row) =>
    normalized(row.title) === normalized(song.title) && artistKey(row.artist) === artistKey(song.artist) &&
    (!row.album || !song.album || normalized(row.album) === normalized(song.album)));
  if (existing) return { state: 'ready', trackId: existing.id };
  const key = identity(song);
  const current = getIdentity.get(key);
  const canChangeSource = manual && current?.state === 'failed' && !current.file &&
    (current.download_method !== method || JSON.parse(current.song).platform !== song.platform);
  if (current && !canChangeSource) return summary(current);
  if (pendingJobs.all().length >= 20) throw new Error('Import queue is full');
  if (canChangeSource) changeSource.run(query, JSON.stringify(song), method, current.id);
  else createJob.run(randomUUID(), key, query, JSON.stringify(song), method);
  return summary(getIdentity.get(key));
}

async function onlineSearch(keyword, query) {
  const existing = getQuery.get(query);
  if (existing && existing.state !== 'failed') return { job: summary(existing), songs: [] };
  const local = lookup.all().filter((song) => exactQuery(query, song));
  if (local.length === 1) return { job: { state: 'ready', trackId: local[0].id }, songs: [] };
  const now = Date.now();
  for (const [id, entry] of candidates) if (entry.expires < now) candidates.delete(id);
  const searchTerm = keyword.replace(/\s+[-–—]\s+/gu, ' ');
  const results = await Promise.allSettled(platforms.map(async (platform) => {
    const result = await upstream('/api/music/songs/search', { platform, keyword: searchTerm, page: 1, limit: 20 });
    return { ...result, songs: (result.songs ?? []).map((song) => ({ ...song, platform })) };
  }));
  const successful = results.filter((result) => result.status === 'fulfilled');
  if (!successful.length) throw new Error('Online search unavailable');
  const songs = successful.flatMap((result) => result.value.songs ?? []).filter((song) =>
    song.title && song.artist && platforms.includes(song.platform) && supportedQuality(song));
  const exact = songs.filter((song) => exactQuery(query, song));
  const single = exact.length === 1 && successful.length === platforms.length &&
    successful.every(({ value }) => value.has_more === false || value.hasMore === false) &&
    /\s+[-–—]\s+/u.test(query);
  if (single && !existing) return { job: enqueue(query, exact[0]), songs: [] };
  return { ...(existing ? { job: summary(existing) } : {}), songs: songs.slice(0, 80).map((song) => {
    if (candidates.size >= 1000) candidates.delete(candidates.keys().next().value);
    const choice = randomUUID();
    candidates.set(choice, { song, query, expires: now + 15 * 60000 });
    return { choice, title: song.title, artist: song.artist, album: song.album, platform: song.platform,
      backupDownload: Boolean(backupEndpoint && songRef(song)) };
  }) };
}

async function readBody(request) {
  let body = '';
  for await (const chunk of request.setEncoding('utf8')) {
    body += chunk;
    if (Buffer.byteLength(body) > 4096) throw new Error('Request too large');
  }
  return JSON.parse(body);
}

const server = createServer(async (request, response) => {
  if (!validToken(request.headers.authorization)) return send(response, 401, { error: '服务令牌无效' });
  try {
    if (request.method === 'POST' && request.url === '/moyin/import/search') {
      const { keyword } = await readBody(request);
      if (typeof keyword !== 'string' || !keyword.trim() || keyword.length > 160) {
        return send(response, 400, { error: '请输入 1–160 个字符' });
      }
      const query = normalized(keyword);
      if (!searching.has(query)) {
        if (searching.size >= 4) return send(response, 429, { error: '在线搜索繁忙，请稍后再试' });
        searching.set(query, onlineSearch(keyword.trim(), query).finally(() => searching.delete(query)));
      }
      return send(response, 200, await searching.get(query));
    }
    if (request.method === 'POST' && request.url === '/moyin/import/jobs') {
      const { choice, method = 'standard' } = await readBody(request);
      const entry = candidates.get(choice);
      if (!entry || entry.expires < Date.now()) return send(response, 404, { error: '结果已过期，请重新搜索' });
      if (method !== 'standard' && (method !== 'backup' || !backupEndpoint || !songRef(entry.song))) {
        return send(response, 400, { error: '服务器未提供此下载方式' });
      }
      return send(response, 200, { job: enqueue(entry.query, entry.song, { manual: true, method }) });
    }
    if (request.method === 'GET' && request.url.startsWith('/moyin/import/jobs/')) {
      const job = getJob.get(request.url.slice('/moyin/import/jobs/'.length));
      if (job) return send(response, 200, { job: summary(job) });
    }
    return send(response, 404, { error: '未找到入库接口或任务' });
  } catch {
    return send(response, 502, { error: '在线搜索或入库服务暂不可用' });
  }
});

async function existingFile(file) {
  return await fs.lstat(file).catch((error) => { if (error.code !== 'ENOENT') throw error; return null; });
}

async function publishStandard(job, task, song) {
  const mount = '/downloads/';
  if (typeof task.filePath !== 'string' || !task.filePath.startsWith(mount)) throw new Error('Download is outside staging');
  const candidate = path.resolve(staging, task.filePath.slice(mount.length));
  if (!within(staging, candidate)) throw new Error('Download is outside staging');
  const source = await fs.realpath(candidate);
  if (!within(staging, source)) throw new Error('Download is outside staging');
  return publish(job, source, song);
}

async function clearScratch(scratch) {
  const actual = await fs.realpath(scratch).catch(() => null);
  if (actual && path.dirname(actual) === state) {
    await fs.rm(actual, { recursive: true, force: true }).catch((error) => console.error(terminalLog(error)));
  }
}

async function downloadBackup(job, song) {
  if (!backupEndpoint) return save(job, { state: 'failed', message: '服务器未启用备用下载' });
  save(job, { state: 'downloading' });
  const signal = AbortSignal.timeout(120000);
  const response = await fetch(backupEndpoint, {
    method: 'POST', redirect: 'error', signal,
    headers: { Authorization: `Bearer ${backupToken}`, 'Content-Type': 'application/json', Accept: 'audio/mpeg, audio/flac' },
    body: JSON.stringify({ platform: song.platform, songId: songRef(song), quality: supportedQuality(song)?.quality }),
  });
  if (response.status === 401 || response.status === 403 || response.status === 404) {
    await response.body?.cancel();
    return save(job, { state: 'failed', message: '备用服务未授权访问或没有这首歌的完整音频' });
  }
  const contentType = response.headers.get('content-type')?.split(';')[0].trim().toLowerCase();
  const extension = contentType === 'audio/mpeg' ? '.mp3' :
    contentType === 'audio/flac' || contentType === 'audio/x-flac' ? '.flac' : null;
  const length = Number(response.headers.get('content-length'));
  if (response.status !== 200 || !extension || !response.body || length > maxAudioBytes) {
    await response.body?.cancel();
    throw new Error(`Invalid backup audio response (HTTP ${response.status})`);
  }
  const scratch = await fs.mkdtemp(path.join(state, 'backup-'));
  const audio = path.join(scratch, `track${extension}`);
  try {
    let received = 0;
    await pipeline(Readable.fromWeb(response.body), new Transform({
      transform(chunk, encoding, callback) {
        received += chunk.length;
        if (received > maxAudioBytes) return callback(new Error('Backup audio exceeds size limit'));
        callback(null, chunk);
      },
    }), createWriteStream(audio, { flags: 'wx' }), { signal });
    await publish(job, audio, song);
  } finally { await clearScratch(scratch); }
}

async function publish(job, source, song) {
  const extension = path.extname(source).toLowerCase();
  const stat = await fs.stat(source);
  if (!['.mp3', '.flac'].includes(extension) || !stat.isFile() ||
      stat.size < 1 || stat.size > maxAudioBytes) throw new Error('Invalid staged audio');
  const file = `${job.id}${extension}`;
  save(job, { state: 'tagging' });
  const target = path.join(destination, file);
  if (!(await existingFile(target))) {
    const work = await fs.mkdtemp(path.join(state, 'track-'));
    const audio = path.join(work, `track${extension}`);
    const report = path.join(work, 'preview.jsonl');
    const temporary = path.join(destination, `.${job.id}.part`);
    try {
      await fs.copyFile(source, audio, constants.COPYFILE_EXCL);
      for (const suffix of ['.lrc', '.jpg', '.jpeg', '.png']) {
        const sidecar = source.slice(0, -extension.length) + suffix;
        const found = await existingFile(sidecar);
        if (found?.isFile() && found.size <= 8 * 1024 * 1024) await fs.copyFile(sidecar, path.join(work, `track${suffix}`));
      }
      const args = ['--library', work, '--report', report, '--bin', bin];
      await exec(process.execPath, [fileURLToPath(tagScript), 'preview', ...args,
        ...(env.MOYIN_ONLINE_TAGS === '1' ? ['--online'] : [])], { timeout: 90000 });
      const [header, row] = (await fs.readFile(report, 'utf8')).trim().split(/\r?\n/).map(JSON.parse);
      for (const field of ['title', 'artist', 'album']) {
        if (!row[field] && song[field]) row.fields[field] = song[field];
      }
      if (Object.keys(row.fields).length || row.cover || row.localCover) {
        await fs.writeFile(report, `${JSON.stringify(header)}\n${JSON.stringify(row)}\n`);
        await exec(process.execPath, [fileURLToPath(tagScript), 'apply', ...args, '--backup', `${work}-original`], { timeout: 180000 });
      }
      const checked = await exec(executable('ffprobe'), ['-v', 'error', '-select_streams', 'a', '-show_entries',
        'stream=codec_name:format=duration:format_tags=title,artist', '-of', 'json', audio], { timeout: 15000 });
      const { streams, format } = JSON.parse(checked.stdout);
      if (streams.length !== 1 || streams[0].codec_name !== extension.slice(1) ||
          !(Number(format.duration) > 0) || !format.tags?.title || !format.tags?.artist) {
        throw new Error('Audio validation failed');
      }
      await fs.copyFile(audio, temporary);
      save(job, { file });
      await fs.link(temporary, target);
    } finally {
      await fs.unlink(temporary).catch(() => {});
      for (const scratch of [work, `${work}-original`]) await clearScratch(scratch);
    }
  }
  save(job, { state: 'indexing', file, failures: 0 });
}

async function processJob(job, tasks) {
  if (job.file && (job.state === 'indexing' || await existingFile(path.join(destination, job.file)))) {
    const entry = lookup.all().find((row) => path.basename(String(row.path).replaceAll('\\', '/')) === job.file);
    if (entry) return save(job, { state: 'ready', track: entry.id, message: null });
    if (Date.now() - lastScan < 15000) return;
    lastScan = Date.now();
    await exec(executable('navidrome'), ['--nobanner', '--configfile', navidromeConfig, 'scan'], {
      timeout: 100000, env: { ...env, PATH: `${bin}${path.delimiter}${env.PATH}` },
    });
    const indexed = lookup.all().find((row) => path.basename(String(row.path).replaceAll('\\', '/')) === job.file);
    if (indexed) return save(job, { state: 'ready', track: indexed.id, message: null });
    throw new Error('File has not been indexed');
  }
  const song = JSON.parse(job.song);
  if (job.download_method === 'backup') return downloadBackup(job, song);
  if (!job.upstream) {
    const result = await upstream('/api/tasks', { song, desiredQuality: supportedQuality(song).quality, duplicateAction: 'cancel' });
    if (!['created', 'existing'].includes(result.outcome) || !result.task?.id) {
      return save(job, { state: 'failed', message: '下载服务拒绝创建任务或存在同名文件' });
    }
    return save(job, { upstream: result.task.id, state: 'downloading', message: null, failures: 0 });
  }
  const task = tasks.find(({ id }) => id === job.upstream);
  if (task?.status === 'completed') return publishStandard(job, task, song);
  if (!task || ['error', 'interrupted', 'paused'].includes(task.status)) {
    return save(job, { state: 'failed', message: '下载未完成，请在 HotDownloader 检查任务' });
  }
}

setInterval(async () => {
  if (working || Date.now() < nextWorkerRun) return;
  working = true;
  try {
    const pending = pendingJobs.all();
    if (!pending.length) return;
    const tasks = pending.some((job) => job.upstream && job.state !== 'indexing')
      ? await upstream('/api/tasks') : [];
    if (!Array.isArray(tasks)) throw new Error('Invalid tasks response');
    workerFailures = 0;
    for (const job of pending) {
      try { await processJob(job, tasks); }
      catch (error) {
        console.error(`Job ${job.id}: ${terminalLog(error)}`);
        const failures = job.failures + 1;
        save(job, failures >= 3 ? { failures, state: 'failed', message: '入库连续失败，请检查服务器日志' } : { failures });
        break;
      }
    }
  } catch (error) {
    console.error(`Import worker: ${error.message}`);
    if (++workerFailures >= 3) {
      nextWorkerRun = Infinity;
      for (const job of pendingJobs.all()) save(job, { message: '下载服务连续不可用，管理员重启入库服务后恢复' });
    }
  } finally { working = false; }
}, 2500);

server.listen(Number(env.MOYIN_IMPORT_PORT || 8788), '127.0.0.1', () => console.log('Moyin import API listening on loopback'));
