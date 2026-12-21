import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data' show Endian;

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shazam_signature/shazam_signature_generator.dart';
import 'package:uuid/uuid.dart';

import '../extractor/artist_identity.dart';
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
    final matches = data['matches'];
    if (matches is! List) throw const FormatException();
    if (matches.isEmpty) return null;
    final track = data['track'];
    if (track is! Map) return null;
    final artist = (track['subtitle'] as String?)?.trim() ?? '';
    final title = (track['title'] as String?)?.trim() ?? '';
    if (artist.isEmpty || title.isEmpty) return null;
    final first = matches.first;
    final offset = first is Map ? first['offset'] : null;
    return IdentifiedSong(
      artist,
      title,
      offset is num && offset.isFinite && offset > 0
          ? Duration(milliseconds: (offset * 1000).round())
          : Duration.zero,
    );
  }

  MediaTrack? match(Iterable<MediaTrack> tracks) {
    String credits(String name) => ArtistIdentity.credits(name).join(' & ');
    final target = MediaTrack(
      id: '',
      artist: credits(artist),
      title: title,
      duration: Duration.zero,
      artworkUrl: '',
      source: TrackSource.spotify,
    );
    MediaTrack? fallback;
    for (final track in tracks) {
      if (track.duration.inSeconds <= 30) continue;
      final candidate = track.copyWith(
        artist: credits(track.artist),
        duration: Duration.zero,
      );
      if (!StreamResolver.isPlayableMatch(target, candidate)) continue;
      if (StreamResolver.isPlayableMatch(candidate, target)) return track;
      // Some catalogs include additional guest credits. Keep the same
      // title, recording variant and all performers returned by recognition.
      if (StreamResolver.isCatalogMetadataMatch(target, candidate)) {
        fallback ??= track;
      }
    }
    return fallback;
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
  final Set<CancelToken> _requests = {};

  Future<Uint8List> sample({
    void Function(double)? onLevel,
    void Function(Uint8List)? onPartialSample,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'level') {
        onLevel?.call(call.arguments as double);
      } else if (call.method == 'partial') {
        final pcm = call.arguments;
        if (pcm is Uint8List && pcm.isNotEmpty) onPartialSample?.call(pcm);
      }
    });
    try {
      final pcm = await _channel.invokeMethod<Uint8List>('sample');
      if (pcm == null) throw PlatformException(code: 'unavailable');
      return pcm;
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  /// Only the spectral fingerprint leaves the device. Run DSP off the UI thread.
  static String fingerprint(Uint8List pcm) {
    if (pcm.isEmpty || pcm.length.isOdd) throw const FormatException();
    final input = ByteData.sublistView(pcm);
    var peak = 0;
    var energy = 0.0;
    for (var i = 0; i < pcm.length; i += 2) {
      final value = input.getInt16(i, Endian.little);
      peak = math.max(peak, value.abs());
      energy += value * value;
    }
    if (energy < 16 * (pcm.length ~/ 2)) return '';
    final gain = (30000 / peak).clamp(1.0, 24.0);
    if (gain > 1) {
      final normalized = ByteData(pcm.length);
      for (var i = 0; i < pcm.length; i += 2) {
        final value = input.getInt16(i, Endian.little);
        normalized.setInt16(i, (value * gain).round(), Endian.little);
      }
      return ShazamSignatureGenerator.fromI16(normalized.buffer.asUint8List());
    }
    return ShazamSignatureGenerator.fromI16(pcm);
  }

  Future<IdentifiedSong?> identify(Uint8List clip) async {
    return identifyShazam(clip);
  }

  /// Runs one Shazam request while the microphone can keep capturing a longer
  /// sample. A short early request must not cancel the full-sample request.
  Future<IdentifiedSong?> identifyShazam(Uint8List clip) async {
    final token = CancelToken();
    _requests.add(token);
    try {
      final signature = await Isolate.run(() => fingerprint(clip));
      if (token.isCancelled) return null;
      if (signature.isEmpty) throw PlatformException(code: 'silent');
      const uuid = Uuid();
      final response = await _client.post<String>(
        'https://amp.shazam.com/discovery/v5/en-US/US/android/-/tag/'
        '${uuid.v4()}/${uuid.v4()}',
        queryParameters: const {
          'sync': 'true',
          'webv3': 'true',
          'sampling': 'true',
          'shazamapiversion': 'v3',
        },
        data: {
          'signature': {
            'uri': signature,
            // 16-bit mono at 16 kHz.
            'samplems': clip.length ~/ 32,
          },
        },
        options: Options(
          headers: const {'User-Agent': 'Hook/0.6.3 (Android)'},
          responseType: ResponseType.plain,
        ),
        cancelToken: token,
      );
      return IdentifiedSong.parse(jsonDecode(response.data!));
    } finally {
      _requests.remove(token);
    }
  }

  void cancel() {
    cancelRequests();
    stopSampling();
  }

  void cancelRequests() {
    for (final request in _requests.toList()) {
      request.cancel();
    }
  }

  void stopSampling() {
    _channel.invokeMethod<void>('cancel').ignore();
  }

  void dispose() {
    cancel();
    _client.close(force: true);
  }
}
