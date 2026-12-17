import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../extractor/models/media_track.dart';
import '../extractor/stream_resolver.dart';

final recognitionProvider = Provider.autoDispose((ref) {
  final service = MusicRecognition();
  ref.onDispose(service.dispose);
  return service;
});

class IdentifiedSong {
  const IdentifiedSong(this.artist, this.title, this.position);
  final String artist;
  final String title;
  final Duration position;

  static IdentifiedSong? parse(Map<String, dynamic> data) {
    if (data['status'] != 'success') throw const FormatException();
    final result = data['result'];
    if (result == null) return null;
    final artist = (result['artist'] as String).trim();
    final title = (result['title'] as String).trim();
    if (artist.isEmpty || title.isEmpty) return null;
    final time = RegExp(r'^(\d+):([0-5]\d)$')
        .firstMatch(result['timecode']?.toString() ?? '');
    return IdentifiedSong(
      artist,
      title,
      time == null
          ? Duration.zero
          : Duration(
              minutes: int.parse(time[1]!),
              seconds: int.parse(time[2]!),
            ),
    );
  }

  MediaTrack? match(Iterable<MediaTrack> tracks) {
    final target = MediaTrack(
      id: '',
      artist: artist,
      title: title,
      duration: Duration.zero,
      artworkUrl: '',
      source: TrackSource.spotify,
    );
    for (final track in tracks) {
      if (track.duration.inSeconds <= 30) continue;
      if (StreamResolver.isPlayableMatch(target, track) &&
          StreamResolver.isPlayableMatch(
            track.copyWith(duration: Duration.zero),
            target,
          )) {
        return track;
      }
    }
    return null;
  }

  Duration startPosition(MediaTrack track) =>
      position + const Duration(seconds: 2) < track.duration
      ? position
      : Duration.zero;
}

class MusicRecognition {
  static const _channel = MethodChannel('hook/recognition');
  final _client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 6),
      sendTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 12),
    ),
  );
  CancelToken? _request;

  Future<Uint8List> sample() async =>
      (await _channel.invokeMethod<Uint8List>('sample'))!;

  Future<IdentifiedSong?> identify(Uint8List clip) async {
    final token = _request = CancelToken();
    try {
      final result = await _client.post<Map<String, dynamic>>(
        'https://api.audd.io/',
        data: FormData.fromMap({
          // Public demo quota only. Do not distribute private keys in an APK.
          'api_token': 'test',
          'file': MultipartFile.fromBytes(clip, filename: 'sample.m4a'),
        }),
        cancelToken: token,
      );
      return IdentifiedSong.parse(result.data!);
    } finally {
      if (identical(_request, token)) _request = null;
    }
  }

  void cancel() {
    _request?.cancel();
    _channel.invokeMethod<void>('cancel').ignore();
  }

  void dispose() {
    cancel();
    _client.close(force: true);
  }
}
