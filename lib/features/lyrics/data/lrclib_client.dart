import 'package:dio/dio.dart';
import 'package:hook/core/constants/api_constants.dart';

import 'lyrics_match.dart';

class LrclibLyrics {
  final String? synced;
  final String? plain;

  /// Duration of the record these lyrics were matched against.
  final int? durationMs;

  const LrclibLyrics({this.synced, this.plain, this.durationMs});

  bool get hasSynced => synced != null && synced!.trim().isNotEmpty;
  bool get isEmpty => !hasSynced && (plain == null || plain!.trim().isEmpty);
}

/// LRCLIB: community line-synced lyrics.
class LrclibSource {
  final Dio _dio;

  LrclibSource({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: {
                'User-Agent': 'Hook-Music-Player/1.0 (https://github.com/hook)',
              },
            ));

  Future<LrclibLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async {
    // The /get endpoint fuzzy-matches server-side and happily returns a
    // different song with the same title — score its metadata locally
    // before trusting it.
    final exact = _scored(
      await _getRecord(title, artist, duration),
      wantTitle: title,
      wantArtist: artist,
      wantDuration: duration,
    );
    if (exact != null && exact.hasSynced) return exact;

    final searched = await _search(title, artist, duration);
    if (searched != null && (searched.hasSynced || exact == null)) {
      return searched;
    }
    return exact;
  }

  static int? _durationMsOf(Map record) {
    final raw = (record['duration'] as num?)?.toDouble();
    if (raw == null || !raw.isFinite || raw <= 0) return null;
    return (raw * 1000).round();
  }

  static LrclibLyrics? _scored(
    Map? record, {
    required String wantTitle,
    required String wantArtist,
    Duration? wantDuration,
  }) {
    if (record == null) return null;
    final durationMs = _durationMsOf(record);
    final score = LyricsMatch.score(
      wantTitle: wantTitle,
      wantArtist: wantArtist,
      wantDuration: wantDuration,
      title: record['trackName'] as String? ?? '',
      artists: [record['artistName'] as String? ?? ''],
      duration: Duration(milliseconds: durationMs ?? 0),
    );
    if (score == null) return null;
    final lyrics = _fromRecord(record);
    return lyrics.isEmpty
        ? null
        : LrclibLyrics(
            synced: lyrics.synced,
            plain: lyrics.plain,
            durationMs: durationMs,
          );
  }

  Future<Map?> _getRecord(
      String title, String artist, Duration? duration) async {
    try {
      final res = await _dio.get(
        '${ApiConstants.lrclibBaseUrl}/get',
        queryParameters: {
          'track_name': title,
          'artist_name': artist,
          if (duration != null && duration.inSeconds > 0)
            'duration': duration.inSeconds,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200 || res.data is! Map) return null;
      return res.data as Map;
    } catch (_) {
      return null;
    }
  }

  Future<LrclibLyrics?> _search(
      String title, String artist, Duration? duration) async {
    try {
      final res = await _dio.get(
        '${ApiConstants.lrclibBaseUrl}/search',
        queryParameters: {'track_name': title, 'artist_name': artist},
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200 || res.data is! List) return null;

      LrclibLyrics? best;
      var bestScore = double.negativeInfinity;
      for (final item in res.data as List) {
        if (item is! Map) continue;
        final itemDurationMs = _durationMsOf(item);
        var s = LyricsMatch.score(
          wantTitle: title,
          wantArtist: artist,
          wantDuration: duration,
          title: item['trackName'] as String? ?? '',
          artists: [item['artistName'] as String? ?? ''],
          duration: Duration(milliseconds: itemDurationMs ?? 0),
        );
        if (s == null) continue;
        final lyrics = _fromRecord(item);
        if (lyrics.isEmpty) continue;
        if (lyrics.hasSynced) s += 1;
        if (s > bestScore) {
          bestScore = s;
          best = LrclibLyrics(
            synced: lyrics.synced,
            plain: lyrics.plain,
            durationMs: itemDurationMs,
          );
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  static LrclibLyrics _fromRecord(Map record) => LrclibLyrics(
        synced: record['syncedLyrics'] as String?,
        plain: record['plainLyrics'] as String?,
      );

  void close() => _dio.close(force: true);
}
