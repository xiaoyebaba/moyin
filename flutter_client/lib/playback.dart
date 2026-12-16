import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'subsonic.dart';

class Playback extends ChangeNotifier {
  Playback(this.server, this.preferences) {
    _indexSubscription = player.currentIndexStream.listen(
      (_) => notifyListeners(),
    );
    _errorSubscription = player.errorStream.listen((_) {
      error = '音频播放失败，请检查服务器和音频格式';
      notifyListeners();
    });
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (player.playing) unawaited(save());
    });
  }

  final Subsonic server;
  final SharedPreferencesAsync preferences;
  final player = AudioPlayer();
  late final StreamSubscription<int?> _indexSubscription;
  late final StreamSubscription<PlayerException> _errorSubscription;
  late final Timer _timer;
  List<Song> queue = [];
  int _resumeIndex = 0;
  Duration _resumePosition = Duration.zero;
  bool loading = false;
  bool _loaded = false;
  bool _closing = false;
  String? error;

  String get _key => 'playback.${server.login.base}.${server.login.username}';
  int get index => _loaded ? player.currentIndex ?? _resumeIndex : _resumeIndex;
  Song? get current => index < queue.length ? queue[index] : null;
  Duration get position => _loaded ? player.position : _resumePosition;

  Future<void> restore() async {
    try {
      final saved = await preferences.getString(_key);
      if (saved == null || _closing || loading || queue.isNotEmpty) return;
      final data = jsonDecode(saved) as Json;
      final songs = objects(data['songs']).map(Song.new).toList();
      if (songs.isEmpty) return;
      queue = songs;
      _resumeIndex = (data['index'] as int).clamp(0, songs.length - 1);
      _resumePosition = Duration(
        milliseconds: (data['position'] as int).clamp(
          0,
          const Duration(days: 5).inMilliseconds,
        ),
      );
      notifyListeners();
    } on Exception {
      queue = [];
    } on TypeError {
      queue = [];
    }
  }

  Future<void> save() async {
    if (queue.isEmpty || !_loaded) return;
    try {
      await preferences.setString(
        _key,
        jsonEncode({
          'songs': queue.map((song) => song.data).toList(),
          'index': index,
          'position': position.inMilliseconds,
        }),
      );
    } on Exception {
      return;
    }
  }

  Future<void> playQueue(
    List<Song> songs,
    int start, {
    Duration at = Duration.zero,
  }) async {
    if (songs.isEmpty || loading || _closing) return;
    loading = true;
    error = null;
    try {
      await save();
      _loaded = false;
      queue = List.of(songs);
      _resumeIndex = start;
      _resumePosition = at;
      if (!_closing) notifyListeners();
      await player.setAudioSources(
        [
          for (final song in songs)
            AudioSource.uri(
              server.stream(song),
              tag: MediaItem(
                id: song.id,
                title: song.title,
                artist: song.artist,
                album: song.album,
                duration: song.seconds > 0
                    ? Duration(seconds: song.seconds)
                    : null,
              ),
            ),
        ],
        initialIndex: start,
        initialPosition: at,
      );
      _loaded = true;
      unawaited(save());
      if (!_closing) _start();
    } on Exception {
      if (!_closing) error = '无法打开音频流，请检查服务器和音频格式';
    } finally {
      loading = false;
      if (!_closing) notifyListeners();
    }
  }

  void _start() => unawaited(
    player.play().onError((error, stack) {
      if (_closing) return;
      this.error = '音频播放失败，请稍后重试';
      notifyListeners();
    }),
  );

  Future<void> toggle() async {
    if (loading || current == null) return;
    if (!_loaded) {
      await playQueue(queue, index, at: position);
    } else if (player.playing &&
        player.processingState != ProcessingState.completed) {
      await player.pause();
      await save();
    } else {
      if (player.processingState == ProcessingState.completed) {
        await player.seek(Duration.zero);
      }
      _start();
    }
  }

  Future<void> seek(Duration at) async {
    if (loading || !_loaded) return;
    await player.seek(at);
    await save();
  }

  Future<void> skip(int target) async {
    if (target < 0 || target >= queue.length || loading) return;
    if (!_loaded) {
      await playQueue(queue, target);
    } else {
      await player.seek(Duration.zero, index: target);
      await save();
    }
  }

  Future<void> skipAdjacent({required bool previous}) async {
    final target = _loaded
        ? (previous ? player.previousIndex : player.nextIndex)
        : index + (previous ? -1 : 1);
    if (target != null) await skip(target);
  }

  Future<void> setShuffle(bool enabled) async {
    if (loading || !_loaded) return;
    if (enabled) await player.shuffle();
    await player.setShuffleModeEnabled(enabled);
  }

  Future<void> cycleLoop() async {
    if (loading || !_loaded) return;
    await player.setLoopMode(switch (player.loopMode) {
      LoopMode.off => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.off,
    });
  }

  @override
  void dispose() {
    _closing = true;
    _timer.cancel();
    unawaited(save());
    unawaited(_indexSubscription.cancel());
    unawaited(_errorSubscription.cancel());
    unawaited(player.dispose());
    super.dispose();
  }
}
