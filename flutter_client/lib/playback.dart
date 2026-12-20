import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'subsonic.dart';

class Playback extends ChangeNotifier {
  Playback(this.server, this.preferences) {
    _indexSubscription = player.currentIndexStream.listen((next) {
      if (_loaded && !loading && next != null && next != _attemptIndex) {
        _attemptIndex = next;
        _reconnected = false;
        _cancelBufferTimer();
        _watchBuffering(player.playerState);
      }
      notifyListeners();
    });
    _stateSubscription = player.playerStateStream.listen(_watchBuffering);
    _errorSubscription = player.errorStream.listen((_) {
      unawaited(_interrupted());
    });
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (player.playing) unawaited(save());
    });
  }

  final Subsonic server;
  final SharedPreferencesAsync preferences;
  final player = AudioPlayer();
  static const _streamTimeout = Duration(seconds: 15);
  late final StreamSubscription<int?> _indexSubscription;
  late final StreamSubscription<PlayerState> _stateSubscription;
  late final StreamSubscription<PlayerException> _errorSubscription;
  late final Timer _timer;
  Timer? _bufferTimer;
  int? _attemptIndex;
  bool _reconnected = false;
  List<Song> queue = [];
  int _resumeIndex = 0;
  Duration _resumePosition = Duration.zero;
  bool loading = false;
  bool _loaded = false;
  bool _closing = false;
  String? error;

  String get _key => 'playback.${server.login.base}.${server.login.username}';
  String get _saveDataKey => '$_key.saveData';
  int get index => _loaded ? player.currentIndex ?? _resumeIndex : _resumeIndex;
  Song? get current => index < queue.length ? queue[index] : null;
  Duration get position => _loaded ? player.position : _resumePosition;

  Future<bool> get saveData async =>
      await preferences.getBool(_saveDataKey) ?? false;

  Future<void> setSaveData(bool value) =>
      preferences.setBool(_saveDataKey, value);

  void _cancelBufferTimer() {
    _bufferTimer?.cancel();
    _bufferTimer = null;
  }

  void _watchBuffering(PlayerState state) {
    if (_closing ||
        loading ||
        !_loaded ||
        !state.playing ||
        state.processingState != ProcessingState.buffering) {
      _cancelBufferTimer();
      return;
    }
    _bufferTimer ??= Timer(_streamTimeout, () {
      _bufferTimer = null;
      unawaited(_interrupted());
    });
  }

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
    if (start < 0 || start >= songs.length || loading || _closing) return;
    _reconnected = false;
    await _open(start, at, songs: songs);
  }

  Future<void> _open(int start, Duration at, {List<Song>? songs}) async {
    loading = true;
    _cancelBufferTimer();
    error = null;
    try {
      await save();
      if (_closing) return;
      _loaded = false;
      if (songs != null) queue = List.of(songs);
      _resumeIndex = start;
      _resumePosition = at;
      _attemptIndex = start;
      notifyListeners();
      await player.stop();
      if (_closing) return;
      if (songs != null) {
        final lowBitrate = await saveData;
        if (_closing) return;
        await player.setAudioSources(
          [
            for (final song in queue)
              AudioSource.uri(
                song.isLocal
                    ? Uri.parse(song.localUri)
                    : server.stream(song, saveData: lowBitrate),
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
          preload: false,
          initialIndex: start,
          initialPosition: at,
        );
      } else {
        await player.seek(at, index: start);
      }
      if (_closing) return;
      try {
        await player.load().timeout(_streamTimeout);
      } on TimeoutException {
        if (_reconnected || _closing) rethrow;
        _reconnected = true;
        await player.stop();
        if (_closing) return;
        await player.seek(at, index: start);
        await player.load().timeout(_streamTimeout);
      }
      if (_closing) return;
      _loaded = true;
      unawaited(save());
    } on TimeoutException {
      if (!_closing) await _stopWithError('连接音频超时，请检查网络后重试');
    } on Exception {
      if (!_closing) await _stopWithError('无法打开音频流，请检查网络或音频格式');
    } finally {
      loading = false;
      if (!_closing) {
        if (_loaded) {
          unawaited(_requestNotificationPermission());
          _start();
        }
        notifyListeners();
      }
    }
  }

  Future<void> _requestNotificationPermission() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel('moyin/android')
          .invokeMethod<bool>('requestNotificationPermission');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }

  Future<void> _stopWithError(String message) async {
    _cancelBufferTimer();
    _loaded = false;
    await player.stop();
    if (!_closing) error = message;
  }

  Future<void> _interrupted() async {
    if (_closing || loading || !_loaded) return;
    if (!_reconnected && player.playing) {
      _reconnected = true;
      await _open(index, position);
      return;
    }
    loading = true;
    _resumeIndex = index;
    _resumePosition = position;
    try {
      await save();
      if (!_closing) await _stopWithError('播放中断，请检查网络后重试');
    } finally {
      loading = false;
      if (!_closing) notifyListeners();
    }
  }

  void _start() =>
      unawaited(player.play().onError((error, stack) => _interrupted()));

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
    _cancelBufferTimer();
    unawaited(save());
    unawaited(_indexSubscription.cancel());
    unawaited(_stateSubscription.cancel());
    unawaited(_errorSubscription.cancel());
    unawaited(player.dispose());
    super.dispose();
  }
}
