class LyricLine {
  const LyricLine(this.text, [this.timeMs]);

  final String text;
  final int? timeMs;
}

class Lyrics {
  const Lyrics(this.lines);

  final List<LyricLine> lines;
  bool get synced => lines.isNotEmpty && lines.first.timeMs != null;

  static final _timestamp = RegExp(r'^\[(\d+):([0-5]?\d)(?:[.:](\d{1,3}))?\]');
  static final _tag = RegExp(
    r'^\s*\[([a-z]+):([^\]]*)\]\s*$',
    caseSensitive: false,
  );

  factory Lyrics.fromText(String raw) {
    final timed = <LyricLine>[];
    final plain = <LyricLine>[];
    var offset = 0;
    for (final row
        in raw.replaceFirst('\ufeff', '').split(RegExp(r'\r\n?|\n'))) {
      var value = row.trim();
      final tag = _tag.firstMatch(value);
      if (tag != null) {
        if (tag[1]!.toLowerCase() == 'offset') {
          offset = int.tryParse(tag[2]!.trim()) ?? 0;
        }
        continue;
      }
      final starts = <int>[];
      while (true) {
        final match = _timestamp.firstMatch(value);
        if (match == null) break;
        starts.add(
          (int.parse(match[1]!) * 60 + int.parse(match[2]!)) * 1000 +
              int.parse((match[3] ?? '').padRight(3, '0')),
        );
        value = value.substring(match.end).trimLeft();
      }
      if (value.isEmpty) continue;
      plain.add(LyricLine(value));
      for (final time in starts) {
        timed.add(LyricLine(value, time));
      }
    }
    return timed.isEmpty ? Lyrics(plain) : Lyrics.timed(timed, offset: offset);
  }

  factory Lyrics.timed(List<LyricLine> lines, {int offset = 0}) {
    final grouped = <int, List<String>>{};
    for (final line in lines) {
      final time = line.timeMs;
      if (time == null || line.text.isEmpty) continue;
      final adjusted = time + offset;
      (grouped[adjusted < 0 ? 0 : adjusted] ??= []).add(line.text);
    }
    final starts = grouped.keys.toList()..sort();
    return Lyrics([
      for (final start in starts) LyricLine(grouped[start]!.join('\n'), start),
    ]);
  }

  int activeIndex(Duration position) {
    if (!synced) return -1;
    var left = 0;
    var right = lines.length;
    while (left < right) {
      final middle = (left + right) ~/ 2;
      if (lines[middle].timeMs! <= position.inMilliseconds) {
        left = middle + 1;
      } else {
        right = middle;
      }
    }
    return left - 1;
  }
}
