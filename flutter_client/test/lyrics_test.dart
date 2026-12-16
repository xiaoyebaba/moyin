import 'package:flutter_test/flutter_test.dart';
import 'package:yinliu_flutter/lyrics.dart';

void main() {
  test('LRC sorts timestamps and keeps lines with matching times together', () {
    final lyrics = Lyrics.fromText('''
[ar:示例]
[00:02.5][00:04]重复一句
[00:01.250]第一句
[00:02.50]一句翻译
''');
    expect(lyrics.synced, isTrue);
    expect(lyrics.lines.map((line) => line.timeMs), [1250, 2500, 4000]);
    expect(lyrics.lines[1].text, '重复一句\n一句翻译');
    expect(lyrics.activeIndex(const Duration(milliseconds: 1249)), -1);
    expect(lyrics.activeIndex(const Duration(milliseconds: 2500)), 1);
    expect(lyrics.activeIndex(const Duration(seconds: 8)), 2);
  });

  test('Plain lyrics remain readable without an active line', () {
    final lyrics = Lyrics.fromText('[ti:示例]\r\n第一行\r\n第二行');
    expect(lyrics.lines.map((line) => line.text), ['第一行', '第二行']);
    expect(lyrics.synced, isFalse);
    expect(lyrics.activeIndex(const Duration(seconds: 2)), -1);
  });
}
