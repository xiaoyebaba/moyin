import { spawnSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { createReadStream } from 'node:fs';
import * as fs from 'node:fs/promises';
import path from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { parseArgs } from 'node:util';

const { values, positionals } = parseArgs({
  allowPositionals: true,
  options: {
    library: { type: 'string' }, report: { type: 'string' },
    backup: { type: 'string' }, bin: { type: 'string', default: 'navidrome-server/bin' },
    limit: { type: 'string' }, country: { type: 'string', default: 'CN' },
    online: { type: 'boolean' }, from: { type: 'string' },
  },
});
const [mode] = positionals;
const limit = values.limit === undefined ? Infinity : Number(values.limit);
if (!['preview', 'apply'].includes(mode) || positionals.length !== 1 ||
    !values.library || !values.report || (mode === 'apply' && (!values.backup || values.from)) ||
    !(limit > 0) || (limit !== Infinity && !Number.isInteger(limit)) ||
    !/^[A-Za-z]{2}$/.test(values.country)) {
  console.error('Use: node tools/embed-library-tags.mjs preview|apply --library DIR --report FILE [--from REPORT] [--online] [--limit N] [--country CN] [--backup DIR]');
  process.exit(1);
}

const library = await fs.realpath(values.library);
const report = path.resolve(values.report);
const isWindows = process.platform === 'win32';
const timed = /\[\d+:\d{2}(?:[.:]\d{1,3})?\]/;
const lyricField = /^(?:(?:un)?synced)?lyrics?(?:[-:].+)?$/i;
const isPresent = (value) => typeof value === 'string' && value.trim() !== '';
const key = (value) => String(value ?? '').normalize('NFKC').trim().toLowerCase().replace(/\s+/gu, ' ');
const albumKey = (value) => key(value).replace(/\s+-\s+(?:single|ep)$/, '');
const artistKey = (value) => key(value).replace(/\s*[,、]\s*/gu, ',');
const within = (root, target) => {
  const relative = path.relative(root, target);
  return relative !== '..' && !relative.startsWith(`..${path.sep}`) && !path.isAbsolute(relative);
};
const sameFile = (entry, stat) => entry.size === stat.size && entry.mtimeMs === stat.mtimeMs;

function run(binary, args) {
  const executable = path.resolve(values.bin, `${binary}${isWindows ? '.exe' : ''}`);
  const result = spawnSync(executable, args, { encoding: 'utf8', windowsHide: true,
    maxBuffer: 8 * 1024 * 1024, timeout: 120_000 });
  if (result.error) throw result.error;
  if (result.status !== 0) throw new Error(result.stderr.trim() || `${binary}: ${result.status}`);
  return result.stdout;
}

function probe(file) {
  const { format, streams } = JSON.parse(run('ffprobe', [
    '-v', 'error', '-show_format', '-show_streams', '-of', 'json', file,
  ]));
  const tags = Object.fromEntries(Object.entries(format.tags ?? {}).map(([name, value]) => [name.toLowerCase(), value]));
  return {
    tags,
    duration: Number(format.duration),
    cover: streams.some((stream) => stream.disposition?.attached_pic === 1),
    audioStreams: streams.filter((stream) => stream.codec_type === 'audio').length,
  };
}

async function* musicFiles(directory) {
  const entries = await fs.readdir(directory, { withFileTypes: true });
  for (const entry of entries.sort((left, right) => left.name.localeCompare(right.name))) {
    const file = path.join(directory, entry.name);
    if (entry.isDirectory()) yield* musicFiles(file);
    if (entry.isFile() && /\.(mp3|flac)$/i.test(entry.name) && !entry.name.startsWith('.moyin-')) yield file;
  }
}

async function fetchResource(url, types, cap) {
  const response = await fetch(url, { redirect: 'error', signal: AbortSignal.timeout(12_000),
    headers: { 'User-Agent': 'MoyinLibraryTags/1.0 (https://github.com/xiaoyebaba/moyin)' } });
  if (!response.ok) throw new Error(`${new URL(url).hostname}: HTTP ${response.status}`);
  const type = response.headers.get('content-type')?.split(';')[0];
  const reader = response.body.getReader();
  try {
    if (!types.includes(type)) throw new Error(`Unexpected content type: ${type}`);
    const chunks = [];
    let length = 0;
    while (true) {
      const { done, value } = await reader.read();
      if (done) return Buffer.concat(chunks, length);
      length += value.length;
      if (length > cap) throw new Error('Response exceeds size limit');
      chunks.push(value);
    }
  } finally {
    await reader.cancel().catch(() => {});
  }
}

async function requestJson(base, params) {
  const url = new URL(base);
  url.search = new URLSearchParams(params);
  const payload = await fetchResource(url, ['application/json', 'text/javascript'], 4 * 1024 * 1024);
  return JSON.parse(payload.toString('utf8'));
}

const closeDuration = (left, right) => Number.isFinite(right) && Math.abs(left - right) <= 3;
const sameTrack = (title, artist, tags) => key(title) === key(tags.title) && artistKey(artist) === artistKey(tags.artist);
let lastStoreRequest = 0;

async function proposedRelease(tags, duration) {
  await delay(Math.max(0, 3300 - (Date.now() - lastStoreRequest)));
  lastStoreRequest = Date.now();
  const response = await requestJson('https://itunes.apple.com/search', {
    term: `${tags.title} ${tags.artist}`, country: values.country.toUpperCase(), entity: 'song', limit: '30',
  });
  const candidates = response.results.filter((item) =>
    sameTrack(item.trackName, item.artistName, tags) && closeDuration(duration, item.trackTimeMillis / 1000) &&
    isPresent(item.collectionName) && (!isPresent(tags.album) || albumKey(tags.album) === albumKey(item.collectionName)));
  const albums = [...new Set(candidates.map((item) => key(item.collectionName)))];
  const editions = [...new Set(candidates.map((item) => item.collectionId))];
  if (albums.length !== 1 || editions.length !== 1) {
    return { albums: [...new Set(candidates.map((item) => item.collectionName))] };
  }
  return { release: candidates[0] };
}

async function localLyrics(file) {
  const sidecar = file.slice(0, -path.extname(file).length) + '.lrc';
  const stat = await fs.lstat(sidecar).catch((error) => {
    if (error.code !== 'ENOENT') throw error;
    return null;
  });
  if (!stat?.isFile() || stat.size > 256 * 1024) return '';
  const bytes = await fs.readFile(sidecar);
  let encoding = 'utf-8';
  if (bytes[0] === 255 && bytes[1] === 254) encoding = 'utf-16le';
  if (bytes[0] === 254 && bytes[1] === 255) encoding = 'utf-16be';
  try { return new TextDecoder(encoding, { fatal: true }).decode(bytes).trim(); }
  catch { return ''; }
}

async function localCover(file) {
  const stem = file.slice(0, -path.extname(file).length);
  for (const extension of ['.jpg', '.jpeg', '.png']) {
    const cover = stem + extension;
    const stat = await fs.lstat(cover).catch((error) => {
      if (error.code !== 'ENOENT') throw error;
      return null;
    });
    if (stat?.isFile() && stat.size <= 8 * 1024 * 1024) return path.basename(cover);
  }
  return null;
}

async function proposedLyrics(tags, duration, album) {
  const results = await requestJson('https://lrclib.net/api/search', {
    track_name: tags.title, artist_name: tags.artist,
  });
  const matches = results.filter((item) => sameTrack(item.trackName, item.artistName, tags) &&
    closeDuration(duration, item.duration) && timed.test(item.syncedLyrics ?? ''));
  const albumMatches = matches.filter((item) => isPresent(album) && albumKey(item.albumName) === albumKey(album));
  const finalists = albumMatches.length ? albumMatches : matches;
  const distinct = new Set(finalists.map((item) => item.syncedLyrics.trim()));
  return distinct.size === 1 ? finalists[0] : null;
}

async function preview(file) {
  const { size, mtimeMs } = await fs.stat(file);
  const { tags, duration, cover } = probe(file);
  const entry = { file: path.relative(library, file), size, mtimeMs,
    title: tags.title, artist: tags.artist, album: tags.album, duration,
    fields: {}, sources: {}, issues: [] };
  if (!cover) {
    const image = await localCover(file);
    if (image) {
      entry.localCover = image;
      entry.sources.cover = 'local image';
    }
  }
  const existingLyrics = Object.entries(tags).filter(([name, value]) => lyricField.test(name) && isPresent(value));
  const hasTimedLyrics = existingLyrics.some(([, value]) => timed.test(value));
  if (!hasTimedLyrics) {
    const local = await localLyrics(file);
    if (timed.test(local) || (!existingLyrics.length && isPresent(local))) {
      entry.fields.lyrics = local;
      entry.sources.lyrics = 'local LRC';
    }
  }
  if (!isPresent(tags.title) || !isPresent(tags.artist) || !Number.isFinite(duration)) {
    entry.issues.push('Missing title, artist or duration');
    return entry;
  }
  const artistParts = tags.artist.split(/\s+[-–—]\s+/u).map((value) => value.trim());
  if (!isPresent(tags.album) && artistParts.length === 2 && artistParts.every(isPresent)) {
    [entry.fields.artist, entry.fields.album] = artistParts;
    entry.sources.artist = 'split existing artist tag';
    entry.sources.album = 'split existing artist tag';
  }
  if (!values.online) return entry;
  const lookup = { ...tags, ...entry.fields };
  if (['album', 'album_artist', 'date', 'track', 'disc', 'genre'].some((field) => !isPresent(tags[field])) || !cover) {
    const { release, albums } = await proposedRelease(lookup, duration);
    if (release) {
      const candidates = {
        album: release.collectionName, album_artist: release.collectionArtistName ?? release.artistName,
        date: release.releaseDate?.slice(0, 10), genre: release.primaryGenreName,
        track: release.trackNumber ? `${release.trackNumber}/${release.trackCount || release.trackNumber}` : '',
        disc: release.discNumber ? `${release.discNumber}/${release.discCount || release.discNumber}` : '',
      };
      for (const [field, value] of Object.entries(candidates)) {
        if (!isPresent(lookup[field]) && isPresent(value)) entry.fields[field] = value;
      }
      if (!cover && !entry.localCover && isPresent(release.artworkUrl100)) {
        entry.cover = release.artworkUrl100.replace(/100x100bb(?=\.)/, '600x600bb');
      }
      entry.sources.release = `iTunes ${release.collectionId}`;
    } else {
      entry.issues.push(albums.length ? `Ambiguous release: ${albums.join(' / ')}` : 'No exact release match');
    }
  }
  if (!hasTimedLyrics && !timed.test(entry.fields.lyrics ?? '')) {
    const match = await proposedLyrics(lookup, duration, entry.fields.album ?? tags.album);
    if (match) {
      entry.fields.lyrics = match.syncedLyrics.trim();
      entry.sources.lyrics = `LRCLIB ${match.id}`;
    } else {
      entry.issues.push('No unique synchronized lyric match');
    }
  }
  return entry;
}

const escapeTag = (value) => value.replace(/[\\=;#\n]/g, '\\$&');
const audioHash = (file) => run('ffmpeg', ['-v', 'error', '-i', file, '-map', '0:a', '-c', 'copy', '-f', 'streamhash', '-']);
async function fileHash(file) {
  const hash = createHash('sha256');
  for await (const chunk of createReadStream(file)) hash.update(chunk);
  return hash.digest('hex');
}

async function apply(entry, backupRoot) {
  const file = path.resolve(library, entry.file);
  if (!within(library, file) || !within(library, await fs.realpath(file)) ||
      !(await fs.lstat(file)).isFile() || !/\.(mp3|flac)$/i.test(file)) throw new Error('Invalid source path');
  const backup = path.resolve(backupRoot, entry.file);
  if (!within(backupRoot, backup)) throw new Error('Invalid backup path');
  if (!sameFile(entry, await fs.stat(file))) return false;
  await fs.mkdir(path.dirname(backup), { recursive: true });
  if (!within(backupRoot, await fs.realpath(path.dirname(backup)))) throw new Error('Backup path escapes its root');
  const scratch = `.moyin-${randomUUID()}`;
  const output = path.join(path.dirname(file), scratch + path.extname(file));
  const metadata = path.join(path.dirname(file), `${scratch}.ffmeta`);
  const coverFile = path.join(path.dirname(file), `${scratch}.jpg`);
  try {
    const before = probe(file);
    if (before.audioStreams !== 1) throw new Error('Expected exactly one audio stream');
    const sourceHash = await fileHash(file);
    const tags = { ...before.tags };
    if (entry.fields.lyrics) {
      for (const name of Object.keys(tags).filter((name) => lyricField.test(name))) {
        if (!timed.test(tags[name])) delete tags[name];
      }
    }
    Object.assign(tags, entry.fields);
    await fs.writeFile(metadata, ';FFMETADATA1\n' + Object.entries(tags).map(([field, value]) =>
      `${escapeTag(field)}=${escapeTag(value.replace(/\r\n?/g, '\n'))}\n`).join(''), { flag: 'wx' });
    const mp3 = path.extname(file).toLowerCase() === '.mp3';
    const options = ['-v', 'error', '-n', '-i', file, '-f', 'ffmetadata', '-i', metadata];
    const addCover = !before.cover && (entry.localCover || entry.cover);
    if (addCover && entry.localCover) {
      const local = path.join(path.dirname(file), entry.localCover);
      if (await localCover(file) !== entry.localCover) throw new Error('Local artwork changed since preview');
      options.push('-i', local);
    } else if (addCover) {
      const url = new URL(entry.cover);
      if (url.protocol !== 'https:' || !/^[\w-]+\.mzstatic\.com$/.test(url.hostname)) throw new Error('Invalid artwork URL');
      const bytes = await fetchResource(url, ['image/jpeg'], 8 * 1024 * 1024);
      await fs.writeFile(coverFile, bytes, { flag: 'wx' });
      options.push('-i', coverFile);
    }
    options.push('-map', '0', '-map_metadata', '1', '-c', 'copy');
    if (mp3) options.push('-id3v2_version', '3');
    if (addCover) {
      options.push('-map', '2:v:0', '-disposition:v:0', 'attached_pic',
        '-metadata:s:v:0', 'title=Album cover', '-metadata:s:v:0', 'comment=Cover (front)');
    }
    run('ffmpeg', [...options, output]);
    const after = probe(output);
    if (after.audioStreams !== 1 || audioHash(file) !== audioHash(output) ||
        ((before.cover || addCover) && !after.cover)) throw new Error('Audio or artwork verification failed');
    for (const [field, value] of Object.entries(tags)) {
      if (field === 'encoder') continue;
      const actual = field === 'lyrics'
        ? Object.entries(after.tags).find(([name]) => lyricField.test(name))?.[1]
        : after.tags[field];
      if (actual?.replace(/\r\n?/g, '\n') !== value.replace(/\r\n?/g, '\n')) {
        throw new Error(`Tag verification failed: ${field}`);
      }
    }
    try { await fs.copyFile(file, backup, 1); }
    catch (error) { if (error.code !== 'EEXIST') throw error; }
    if (sourceHash !== await fileHash(backup) || sourceHash !== await fileHash(file)) {
      throw new Error('Source changed or backup differs');
    }
    await fs.rename(output, file);
    return true;
  } finally {
    await Promise.all([output, metadata, coverFile].map((file) => fs.unlink(file).catch(() => {})));
  }
}

function parseReport(text) {
  const rows = text.split(/\r?\n/).filter(Boolean).map((line) => JSON.parse(line));
  const header = rows.shift();
  if (header && (header.library !== library || header.version !== 1)) throw new Error('Report belongs to another library or version');
  return [header, new Map(rows.map((entry) => [entry.file, entry]))];
}

const [header, previousByFile] = parseReport(await fs.readFile(report, 'utf8').catch((error) => {
  if (error.code !== 'ENOENT') throw error;
  return '';
}));
const fromFiles = values.from ? parseReport(await fs.readFile(values.from, 'utf8'))[1] : null;
let backupRoot;
let lock;
let lockPath;
if (mode === 'apply') {
  if (!header) throw new Error('Create a preview first');
  await fs.mkdir(values.backup, { recursive: true });
  backupRoot = await fs.realpath(values.backup);
  if (within(library, backupRoot) || within(backupRoot, library)) throw new Error('Backup and music directories must be separate');
  lockPath = path.join(library, '.moyin-tag-apply.lock');
  lock = await fs.open(lockPath, 'wx');
} else if (!header) {
  await fs.mkdir(path.dirname(report), { recursive: true });
  await fs.writeFile(report, JSON.stringify({ library, version: 1 }) + '\n', { flag: 'wx' });
}

let done = 0;
let failures = 0;
try {
  if (mode === 'preview') {
    let attempted = 0;
    for await (const file of musicFiles(library)) {
      if (attempted >= limit || failures >= 3) break;
      const relative = path.relative(library, file);
      if (fromFiles && !fromFiles.has(relative)) continue;
      const existing = previousByFile.get(relative);
      if (existing && (!values.online || existing.online) && sameFile(existing, await fs.stat(file))) continue;
      attempted++;
      try {
        const entry = await preview(file);
        entry.online = !!values.online;
        await fs.appendFile(report, `${JSON.stringify(entry)}\n`);
        done++;
      } catch (error) {
        failures++;
        console.error(`Skipped ${path.relative(library, file)} — ${error.message}`);
      }
    }
  } else {
    for (const entry of previousByFile.values()) {
      if (done >= limit || failures >= 3) break;
      if (!entry.cover && !entry.localCover && !Object.keys(entry.fields).length) continue;
      try {
        if (await apply(entry, backupRoot)) done++;
        else console.error(`Skipped ${entry.file} — source changed since preview`);
      } catch (error) {
        failures++;
        console.error(`Skipped ${entry.file} — ${error.message}`);
      }
    }
  }
} finally {
  if (lock) {
    await lock.close();
    await fs.unlink(lockPath);
  }
}
console.log(`${mode}: ${done} processed, ${failures} errors${failures >= 3 ? ' (stopped after three errors)' : ''}`);
if (failures) process.exitCode = 1;
