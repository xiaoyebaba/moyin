import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yinliu_flutter/lyric_sources.dart';
import 'package:yinliu_flutter/subsonic.dart';
import 'package:yinliu_flutter/updates.dart';

void main() {
  test('Automatic matching selects timed lyrics for the correct recording', () {
    const song = Song({
      'title': '示例曲目',
      'artist': '示例歌手',
      'album': '示例专辑',
      'duration': 180,
    });
    const plain = (
      title: '示例曲目',
      artist: '示例歌手',
      album: '示例专辑',
      duration: 180,
      raw: '无时间戳',
    );
    const correct = (
      title: '示例曲目',
      artist: '示例歌手',
      album: '示例专辑',
      duration: 181,
      raw: '[00:03]目标歌词',
    );
    const otherRecording = (
      title: '示例曲目',
      artist: '示例歌手',
      album: '现场专辑',
      duration: 200,
      raw: '[00:03]不同录音',
    );
    const otherArtist = (
      title: '示例曲目',
      artist: '另一位歌手',
      album: '示例专辑',
      duration: 180,
      raw: '[00:03]同名歌曲',
    );
    expect(
      bestOnlineLyrics(song, [
        otherArtist,
        plain,
        otherRecording,
        correct,
      ], timedOnly: true),
      correct.raw,
    );
    expect(
      bestOnlineLyrics(song, [
        plain,
        otherRecording,
        otherArtist,
      ], timedOnly: true),
      isNull,
    );
    expect(bestOnlineLyrics(song, [plain], timedOnly: false), plain.raw);
  });

  testWidgets('Imports UTF-8 lyrics from the selected document', (
    tester,
  ) async {
    const sample = '[00:05]本机同步歌词';
    String? imported;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(androidBridge, (call) async {
      expect(call.method, 'pickLyrics');
      return Uint8List.fromList(utf8.encode(sample));
    });
    addTearDown(() => messenger.setMockMethodCallHandler(androidBridge, null));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                imported = await chooseLyrics(
                  context,
                  const Song({'title': '示例'}),
                );
              },
              child: const Text('选择来源'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('选择来源'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '导入 LRC / TXT'));
    await tester.pumpAndSettle();
    expect(imported, sample);
  });
}
