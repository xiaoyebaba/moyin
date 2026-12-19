import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yinliu_flutter/hot_downloader.dart';

void main() {
  late HttpServer server;
  late HotDownloaderClient client;
  final requests = <Map<String, Object?>>[];

  setUp(() async {
    requests.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    client = HotDownloaderClient(
      'http://${server.address.address}:${server.port}',
      'test-access-token-123456',
    );
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final payload = body.isEmpty ? <String, dynamic>{} : jsonDecode(body);
      requests.add({
        'path': request.uri.path,
        'authorization': request.headers.value(HttpHeaders.authorizationHeader),
        'payload': payload,
      });
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (request.uri.path == '/api/music/songs/search') {
        response.write(
          jsonEncode({
            'songs': [
              {
                'platform': 'qqmusic',
                'id': 12,
                'mid': 'song-mid',
                'title': 'Sample',
                'artist': 'Artist',
                'album': 'Album',
                'coverUrl': '',
                'mediaMid': '',
                'qualities': [
                  {
                    'quality': '320kmp3',
                    'filename': 'sample.mp3',
                    'size': 1000,
                  },
                ],
              },
            ],
            'has_more': false,
          }),
        );
      } else if (request.uri.path == '/moyin/import/search') {
        response.write(
          jsonEncode({
            'job': {'id': 'fixture', 'state': 'queued'},
            'songs': [],
          }),
        );
      } else if (request.uri.path == '/moyin/import/jobs/fixture') {
        response.write(
          jsonEncode({
            'job': {'id': 'fixture', 'state': 'ready', 'trackId': 'nav-track'},
          }),
        );
      } else if (request.uri.path == '/moyin/import/jobs') {
        response.write(
          jsonEncode({
            'job': {'id': 'fixture', 'state': 'queued'},
          }),
        );
      } else if (request.uri.path == '/api/tasks') {
        response.write(
          jsonEncode({
            'outcome': 'created',
            'task': {'id': 'id'},
          }),
        );
      } else {
        response.statusCode = HttpStatus.notFound;
        response.write(jsonEncode({'error': 'not found'}));
      }
      await response.close();
    });
  });

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  test('a missing track can be queued and polled until indexed', () async {
    final result = await client.searchImport('Sample - Artist');
    expect(result['job']['id'], 'fixture');
    expect(requests.first['payload'], {'keyword': 'Sample - Artist'});
    final indexed = await client.importStatus('fixture');
    expect(indexed.pending, isFalse);
    expect(indexed.trackId, 'nav-track');
  });

  test('backup download is requested only when explicitly selected', () async {
    expect(const OnlineSong({}).supportsBackupDownload, isFalse);
    expect(
      const OnlineSong({'backupDownload': true}).supportsBackupDownload,
      isTrue,
    );
    await client.startImport('choice-id');
    await client.startImport('choice-id', useBackup: true);
    expect(requests.first['payload'], {'choice': 'choice-id'});
    expect(requests.last['payload'], {
      'choice': 'choice-id',
      'method': 'backup',
    });
  });

  test(
    'search uses the authenticated server API and parses candidates',
    () async {
      final result = await client.search('qqmusic', 'Sample Artist');

      expect(result, hasLength(1));
      expect(result.single.title, 'Sample');
      expect(result.single.preferredQuality, '320kmp3');
      expect(requests.single['path'], '/api/music/songs/search');
      expect(
        requests.single['authorization'],
        'Bearer test-access-token-123456',
      );
    },
  );

  test(
    'download submits the chosen candidate without overwriting duplicates',
    () async {
      final song = OnlineSong({
        'platform': 'qqmusic',
        'id': 12,
        'mid': 'song-mid',
        'title': 'Sample',
        'artist': 'Artist',
        'album': 'Album',
        'qualities': [
          {'quality': '320kmp3', 'filename': 'sample.mp3', 'size': 1000},
        ],
      });

      expect(await client.download(song), '已加入下载队列');
      expect(requests.single['path'], '/api/tasks');
      final payload = requests.single['payload'] as Map<String, dynamic>;
      expect(payload['song']['mid'], 'song-mid');
      expect(payload['desiredQuality'], '320kmp3');
      expect(payload['duplicateAction'], 'cancel');
    },
  );
}
