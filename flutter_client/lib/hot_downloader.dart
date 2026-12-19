import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'subsonic.dart';

class OnlineSong {
  const OnlineSong(this.data);

  final Json data;

  String get platform => text(data, 'platform');
  String get title => text(data, 'title');
  String get artist => text(data, 'artist');
  String get album => text(data, 'album');
  String get coverUrl => text(data, 'coverUrl');
  bool get supportsBackupDownload => data['backupDownload'] == true;
  List<Json> get qualities => objects(data['qualities']);
  String get preferredQuality =>
      qualities.isEmpty ? '' : text(qualities.first, 'quality');
}

class HotDownloaderError implements Exception {
  const HotDownloaderError(this.message);
  final String message;

  @override
  String toString() => message;
}

class ImportJob {
  const ImportJob(this.data);

  final Json data;
  String get id => text(data, 'id');
  String get state => text(data, 'state');
  String get trackId => text(data, 'trackId');
  bool get pending => state != 'ready' && state != 'failed' && id.isNotEmpty;
  String get label => switch (state) {
    'ready' => '已入库',
    'queued' => '已加入入库队列',
    'downloading' => '正在下载',
    'tagging' => '正在校验并写入标签',
    'indexing' => '等待 Navidrome 索引',
    _ => '入库失败',
  };
  String get message => text(data, 'message');
}

class HotDownloaderClient {
  HotDownloaderClient(String address, this.token)
    : base = _normalize(address),
      http = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  final Uri base;
  final String token;
  final HttpClient http;

  static Uri _normalize(String address) {
    final uri = Uri.tryParse(address.trim().replaceFirst(RegExp(r'/+$'), ''));
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            uri.host != 'localhost' &&
            uri.host != '127.0.0.1')) {
      throw const HotDownloaderError('请输入有效的在线下载服务地址');
    }
    return uri;
  }

  Future<List<OnlineSong>> search(String platform, String keyword) async {
    final result = await _request('POST', '/api/music/songs/search', {
      'platform': platform,
      'keyword': keyword,
      'page': 1,
      'limit': 8,
    });
    return objects(result['songs'])
        .map(OnlineSong.new)
        .where((song) => song.title.isNotEmpty && song.qualities.isNotEmpty)
        .toList();
  }

  Future<String> download(OnlineSong song) async {
    final quality = song.preferredQuality;
    if (quality.isEmpty) {
      throw const HotDownloaderError('这首歌没有可用的下载音质');
    }
    final result = await _request('POST', '/api/tasks', {
      'song': song.data,
      'desiredQuality': quality,
      'duplicateAction': 'cancel',
    });
    return switch (result['outcome']) {
      'created' => '已加入下载队列',
      'existing' => '这首歌已在下载队列中',
      'cancelled' => '已取消下载',
      'needs_confirmation' => '服务器发现同名文件，请先在下载服务中处理',
      _ => throw const HotDownloaderError('下载服务返回了无法识别的结果'),
    };
  }

  Future<Json> searchImport(String keyword) =>
      _request('POST', '/moyin/import/search', {'keyword': keyword});

  Future<ImportJob> startImport(
    String choice, {
    bool useBackup = false,
  }) async => ImportJob(
    (await _request('POST', '/moyin/import/jobs', {
          'choice': choice,
          if (useBackup) 'method': 'backup',
        }))['job']
        as Json,
  );

  Future<ImportJob> importStatus(String id) async => ImportJob(
    (await _request(
          'GET',
          '/moyin/import/jobs/${Uri.encodeComponent(id)}',
        ))['job']
        as Json,
  );

  Future<Json> _request(String method, String path, [Json? body]) async {
    try {
      final request = await http.openUrl(method, base.replace(path: path));
      request.followRedirects = false;
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $token')
        ..set(HttpHeaders.acceptHeader, 'application/json');
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 25),
      );
      final contents = await utf8
          .decodeStream(response)
          .timeout(const Duration(seconds: 25));
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        throw const HotDownloaderError('在线下载服务令牌无效');
      }
      final decoded = jsonDecode(contents);
      if (decoded is! Json) {
        throw const HotDownloaderError('在线下载服务返回的数据格式无效');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HotDownloaderError(
          text(decoded, 'error').isNotEmpty
              ? text(decoded, 'error')
              : '在线下载服务返回 HTTP ${response.statusCode}',
        );
      }
      return decoded;
    } on HotDownloaderError {
      rethrow;
    } on TimeoutException {
      throw const HotDownloaderError('在线下载服务请求超时，请稍后重试');
    } on SocketException {
      throw const HotDownloaderError('无法连接在线下载服务，请检查地址和网络');
    } on HandshakeException {
      throw const HotDownloaderError('在线下载服务 HTTPS 证书验证失败');
    } on FormatException {
      throw const HotDownloaderError('在线下载服务返回了无效数据');
    } on HttpException {
      throw const HotDownloaderError('在线下载服务连接中断，请稍后重试');
    }
  }

  void close() => http.close(force: true);
}
