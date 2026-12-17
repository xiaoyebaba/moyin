import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'lyrics.dart';
import 'subsonic.dart';
import 'updates.dart';

class _Match {
  const _Match({
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.raw,
    required this.synced,
  });

  final String title;
  final String artist;
  final String album;
  final int duration;
  final String raw;
  final bool synced;

  factory _Match.fromJson(Json item) {
    final synced = text(item, 'syncedLyrics').trim();
    return _Match(
      title: text(item, 'trackName'),
      artist: text(item, 'artistName'),
      album: text(item, 'albumName'),
      duration: double.tryParse(text(item, 'duration'))?.round() ?? 0,
      raw: synced.isEmpty ? text(item, 'plainLyrics').trim() : synced,
      synced: synced.isNotEmpty,
    );
  }
}

Future<List<_Match>> _search(String title, String artist) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
  try {
    return await (() async {
      final request = await client.getUrl(
        Uri.https('lrclib.net', '/api/search', {
          'track_name': title,
          if (artist.isNotEmpty) 'artist_name': artist,
        }),
      );
      request.headers.set(
        'User-Agent',
        'Moyin (https://github.com/xiaoyebaba/moyin)',
      );
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        throw const HttpException('Lyrics unavailable');
      }
      return objects(jsonDecode(await utf8.decoder.bind(response).join()))
          .map(_Match.fromJson)
          .where((item) => item.raw.isNotEmpty)
          .toList();
    })().timeout(const Duration(seconds: 12));
  } finally {
    client.close(force: true);
  }
}

Future<String?> findOnlineLyrics(Song song, {required bool timedOnly}) async {
  final title = song.title.trim();
  final artist = song.artist.trim();
  if (title.isEmpty || artist.isEmpty) return null;
  final matches = await _search(title, artist);
  return bestOnlineLyrics(
    song,
    matches.map(
      (match) => (
        title: match.title,
        artist: match.artist,
        album: match.album,
        duration: match.duration,
        raw: match.raw,
      ),
    ),
    timedOnly: timedOnly,
  );
}

String? bestOnlineLyrics(
  Song song,
  Iterable<
    ({String title, String artist, String album, int duration, String raw})
  >
  matches, {
  required bool timedOnly,
}) {
  String normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final title = normalize(song.title);
  final artist = normalize(song.artist);
  final album = normalize(song.album);
  String? best;
  var bestScore = -1;
  for (final match in matches) {
    if (title != normalize(match.title) || artist != normalize(match.artist)) {
      continue;
    }
    final sameAlbum = album.isNotEmpty && album == normalize(match.album);
    final hasDuration = song.seconds > 0 && match.duration > 0;
    final difference = (song.seconds - match.duration).abs();
    if (hasDuration ? difference > 4 : !sameAlbum) continue;
    final lyrics = Lyrics.fromText(match.raw);
    if (lyrics.lines.isEmpty || (timedOnly && !lyrics.synced)) continue;
    final score =
        (lyrics.synced ? 20 : 0) +
        (sameAlbum ? 10 : 0) +
        (hasDuration ? 5 - difference : 0);
    if (score > bestScore) {
      best = match.raw;
      bestScore = score;
    }
  }
  return best;
}

Future<String?> chooseLyrics(BuildContext context, Song song) async {
  final source = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Wrap(
        children: [
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: const Text('导入 LRC / TXT'),
            onTap: () => Navigator.pop(context, 'file'),
          ),
          ListTile(
            leading: const Icon(Icons.search),
            title: const Text('在线搜索歌词'),
            onTap: () => Navigator.pop(context, 'online'),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || source == null) return null;
  if (source == 'online') {
    return showDialog<String>(
      context: context,
      builder: (_) => _OnlineLyrics(song),
    );
  }
  final bytes = await androidBridge.invokeMethod<Uint8List>('pickLyrics');
  if (bytes == null) return null;
  final decoded = _decode(bytes);
  if (decoded.contains('\u0000')) {
    throw const FormatException('Expected a text file');
  }
  return decoded;
}

String _decode(Uint8List bytes) {
  if (bytes.length >= 2) {
    final little = bytes[0] == 255 && bytes[1] == 254;
    final big = bytes[0] == 254 && bytes[1] == 255;
    if (little || big) {
      if (bytes.length.isOdd) throw const FormatException('Invalid UTF-16');
      return String.fromCharCodes([
        for (var index = 2; index < bytes.length; index += 2)
          if (little)
            bytes[index] | (bytes[index + 1] << 8)
          else
            (bytes[index] << 8) | bytes[index + 1],
      ]);
    }
  }
  return utf8.decode(bytes);
}

class _OnlineLyrics extends StatefulWidget {
  const _OnlineLyrics(this.song);
  final Song song;

  @override
  State<_OnlineLyrics> createState() => _OnlineLyricsState();
}

class _OnlineLyricsState extends State<_OnlineLyrics> {
  late final title = TextEditingController(text: widget.song.title);
  late final artist = TextEditingController(
    text: widget.song.artist.split(RegExp(r'\s+[-–—]\s+')).first,
  );
  Future<List<_Match>>? matches;

  @override
  void dispose() {
    title.dispose();
    artist.dispose();
    super.dispose();
  }

  void search() {
    if (title.text.trim().isEmpty) return;
    FocusScope.of(context).unfocus();
    final pending = _search(title.text.trim(), artist.text.trim()).then((
      items,
    ) {
      final seconds = widget.song.seconds;
      if (seconds > 0) {
        items.sort(
          (left, right) => (left.duration - seconds).abs().compareTo(
            (right.duration - seconds).abs(),
          ),
        );
      }
      return items.take(16).toList();
    });
    setState(() {
      matches = pending;
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('在线搜歌词'),
    content: SizedBox(
      width: 360,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('点击「搜索」会把下方填写的歌名和歌手发送给 LRCLIB。'),
            const SizedBox(height: 12),
            TextField(
              controller: title,
              decoration: const InputDecoration(labelText: '歌名'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: artist,
              decoration: const InputDecoration(labelText: '歌手（可留空）'),
            ),
            if (matches != null)
              FutureBuilder<List<_Match>>(
                future: matches,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) return const Text('在线搜索失败，请稍后重试。');
                  final items = snapshot.requireData;
                  if (items.isEmpty) return const Text('没有找到歌词。可修改歌名、歌手后重试。');
                  return Column(
                    children: [
                      for (final item in items)
                        ListTile(
                          title: Text(item.title),
                          subtitle: Text(
                            '${item.artist} · ${item.duration ~/ 60}:${(item.duration % 60).toString().padLeft(2, '0')} · ${item.synced ? '同步' : '文本'}',
                          ),
                          onTap: () => Navigator.pop(context, item.raw),
                        ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
      FilledButton(onPressed: search, child: const Text('搜索')),
    ],
  );
}
