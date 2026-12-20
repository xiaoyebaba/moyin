import 'package:flutter/services.dart';

import 'subsonic.dart';

abstract final class LocalMusic {
  static const _channel = MethodChannel('moyin/android');
  static final _artwork = <String, Future<Uint8List?>>{};

  static Future<bool> requestAccess() async =>
      await _channel.invokeMethod<bool>('requestLocalAudioPermission') ?? false;

  static Future<List<Song>> songs() async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'listLocalSongs',
    );
    return [
      for (final row in rows ?? const <Map<Object?, Object?>>[])
        Song(Map<String, dynamic>.from(row)),
    ];
  }

  static Future<Uint8List?> artwork(String albumId) => _artwork.putIfAbsent(
    albumId,
    () => _channel.invokeMethod<Uint8List>('localAudioArtwork', {
      'albumId': albumId,
    }),
  );
}
