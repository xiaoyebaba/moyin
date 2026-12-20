import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'lyrics.dart';

typedef Json = Map<String, dynamic>;

List<Json> objects(Object? value) => switch (value) {
  List<Object?> items => items.whereType<Json>().toList(),
  Json item => [item],
  _ => [],
};

String text(Json item, String key) => item[key]?.toString() ?? '';

class Song {
  const Song(this.data);

  final Json data;
  String get id => text(data, 'id');
  String get title => text(data, 'title');
  String get artist => text(data, 'artist');
  String get album => text(data, 'album');
  String get cover => text(data, 'coverArt');
  int get seconds => int.tryParse(text(data, 'duration')) ?? 0;
  bool get isLocal => text(data, 'source') == 'device';
  String get localUri => text(data, 'localUri');
  String get localAlbumId => text(data, 'localAlbumId');
}

class ServerLogin {
  ServerLogin(String address, String user, this.password)
    : base = normalize(address),
      username = user.trim() {
    if (username.isEmpty || password.isEmpty) {
      throw const ServerError('请输入用户名和密码');
    }
  }

  final Uri base;
  final String username;
  final String password;

  static Uri normalize(String address) {
    final uri = Uri.tryParse(address.trim().replaceFirst(RegExp(r'/+$'), ''));
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ServerError('请输入以 HTTP 或 HTTPS 开头的服务器地址');
    }
    return uri;
  }

  Json toJson() => {
    'address': base.toString(),
    'username': username,
    'password': password,
  };
}

class ServerError implements Exception {
  const ServerError(this.message, {this.code, this.httpStatus});
  final String message;
  final int? code;
  final int? httpStatus;
  @override
  String toString() => message;
}

class Subsonic {
  Subsonic(this.login);

  final ServerLogin login;
  final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);
  static final _random = Random.secure();

  Uri endpoint(String method, [Map<String, String> params = const {}]) {
    final salt = List.generate(
      8,
      (_) => _random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final token = md5.convert(utf8.encode('${login.password}$salt')).toString();
    return login.base.replace(
      path: '${login.base.path}/rest/$method.view',
      queryParameters: {
        'u': login.username,
        't': token,
        's': salt,
        'v': '1.16.1',
        'c': 'yinliu-flutter',
        'f': 'json',
        ...params,
      },
    );
  }

  Future<Json> request(
    String method, [
    Map<String, String> params = const {},
  ]) async {
    try {
      return await _request(
        method,
        params,
      ).timeout(const Duration(seconds: 18));
    } on TimeoutException {
      throw const ServerError('服务器响应超时，请检查地址和网络');
    } on HandshakeException {
      throw const ServerError('HTTPS 证书验证失败');
    } on IOException {
      throw const ServerError('无法连接服务器，请检查地址、端口和网络');
    } on FormatException {
      throw const ServerError('服务器返回的数据格式无效');
    }
  }

  Future<Json> _request(String method, Map<String, String> params) async {
    final request = await _http.getUrl(endpoint(method, params));
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw ServerError(
        '服务器返回 HTTP ${response.statusCode}',
        httpStatus: response.statusCode,
      );
    }
    final decoded = jsonDecode(await utf8.decoder.bind(response).join());
    final envelope = decoded is Json ? decoded['subsonic-response'] : null;
    if (envelope is! Json) {
      throw const ServerError('该地址没有返回 Subsonic API 响应');
    }
    if (envelope['status'] != 'ok') {
      final error = envelope['error'];
      final code = error is Json ? text(error, 'code') : '';
      throw ServerError(switch (code) {
        '40' || '41' || '42' => '账号验证失败，请检查用户名和密码',
        '50' => '当前账号无权执行此操作',
        '70' => '服务器找不到该项目',
        '' => '服务器拒绝了请求',
        _ => '服务器拒绝了请求（错误码 $code）',
      }, code: int.tryParse(code));
    }
    return envelope;
  }

  Future<List<Json>> albums({
    String type = 'alphabeticalByName',
    int offset = 0,
    int size = 40,
  }) async {
    final result = await request('getAlbumList2', {
      'type': type,
      'size': '$size',
      'offset': '$offset',
    });
    return objects(result['albumList2']?['album']);
  }

  Future<List<Json>> artists() async {
    final result = await request('getArtists');
    return [
      for (final group in objects(result['artists']?['index']))
        ...objects(group['artist']),
    ];
  }

  Future<List<Json>> artistAlbums(String id) async {
    final result = await request('getArtist', {'id': id});
    return objects(result['artist']?['album']);
  }

  Future<List<Json>> playlists() async {
    final result = await request('getPlaylists');
    return objects(result['playlists']?['playlist']);
  }

  Future<List<Song>> playlistSongs(String id) =>
      songs('getPlaylist', 'playlist', 'entry', {'id': id});

  Future<void> createPlaylist(String name, {String? songId}) async {
    await request('createPlaylist', {'name': name, 'songId': ?songId});
  }

  Future<void> addToPlaylist(String id, String songId) async {
    await request('updatePlaylist', {'playlistId': id, 'songIdToAdd': songId});
  }

  Future<List<Song>> songs(
    String method,
    String container,
    String entry, [
    Map<String, String> params = const {},
  ]) async {
    final result = await request(method, params);
    return objects(result[container]?[entry])
        .map(Song.new)
        .where((song) => song.id.isNotEmpty)
        .toList();
  }

  Future<Json> search(String query) async {
    final result = await request('search3', {
      'query': query,
      'songCount': '40',
      'albumCount': '20',
      'artistCount': '15',
    });
    return result['searchResult3'] as Json? ?? {};
  }

  Future<Lyrics> lyrics(Song song) async {
    Lyrics? plain;
    try {
      final result = await request('getLyricsBySongId', {'id': song.id});
      for (final group in objects(result['lyricsList']?['structuredLyrics'])) {
        final lines = objects(group['line'])
            .map(
              (line) => LyricLine(
                text(line, 'value').trim(),
                int.tryParse(text(line, 'start')),
              ),
            )
            .where((line) => line.text.isNotEmpty)
            .toList();
        final offset = int.tryParse(text(group, 'offset')) ?? 0;
        final lyrics =
            group['synced'] == true && lines.any((line) => line.timeMs != null)
            ? Lyrics.timed(lines, offset: offset)
            : Lyrics.fromText(lines.map((line) => line.text).join('\n'));
        if (lyrics.synced) return lyrics;
        if (lyrics.lines.isNotEmpty) plain ??= lyrics;
      }
    } on ServerError catch (error) {
      if (!_lyricsUnavailable(error)) rethrow;
    }
    if (plain != null) return plain;
    if (song.title.trim().isEmpty) return const Lyrics([]);
    try {
      final result = await request('getLyrics', {
        'artist': song.artist,
        'title': song.title,
      });
      final item = result['lyrics'];
      final value = item is Json
          ? text(item, 'value')
          : item is String
          ? item
          : '';
      return Lyrics.fromText(value);
    } on ServerError catch (error) {
      if (!_lyricsUnavailable(error)) rethrow;
      return const Lyrics([]);
    }
  }

  static bool _lyricsUnavailable(ServerError error) =>
      error.code == 0 ||
      error.code == 20 ||
      error.code == 70 ||
      error.httpStatus == HttpStatus.notFound ||
      error.httpStatus == HttpStatus.notImplemented;

  Uri stream(Song song, {bool saveData = false}) => endpoint('stream', {
    'id': song.id,
    'format': saveData ? 'mp3' : 'raw',
    if (saveData) 'maxBitRate': '96',
  });
  Uri cover(String id, int size) =>
      endpoint('getCoverArt', {'id': id, 'size': '$size'});
  void close() => _http.close(force: true);
}
