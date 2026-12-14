import 'package:dio/dio.dart';

import '../domain/lrc_parser.dart';
import '../domain/lyric_line.dart';
import '../domain/ttml_parser.dart';
import 'lyrics_result.dart';

/// Queries BetterLyrics public cached TTML endpoint (`lyrics-api.boidu.dev`).
/// Uncached tracks return 401/404 and fall through quietly to other providers.
class BetterLyricsSource {
  static const _defaultBaseUrl = 'https://lyrics-api.boidu.dev';

  final Dio _dio;
  final String baseUrl;

  BetterLyricsSource({Dio? dio, this.baseUrl = _defaultBaseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 7),
              headers: const {
                'User-Agent':
                    'Hook-Music-Player/1.0 (https://github.com/hook)',
                'Accept': 'application/json',
              },
            ),
          );

  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        '$baseUrl/getLyrics',
        queryParameters: {
          's': title,
          'a': artist,
          if (duration != null && duration.inSeconds > 0)
            'd': duration.inSeconds,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200 || res.data is! Map) return null;
      final ttml = (res.data as Map)['ttml'] as String?;
      if (ttml == null || ttml.trim().isEmpty) return null;

      final doc = TtmlParser.parse(ttml);
      if (doc.lines.isEmpty || LrcParser.looksUnsynced(doc.lines)) return null;

      // Guard against mismatch on duration when both durations are known.
      // BetterLyrics /getLyrics returns TTML without metadata fields, so keep
      // a tight 8 s tolerance against alternate versions/remixes.
      if (duration != null &&
          duration > Duration.zero &&
          doc.sourceDurationMs != null &&
          doc.sourceDurationMs! > 0) {
        final diffSec =
            (duration.inSeconds - (doc.sourceDurationMs! / 1000).round()).abs();
        if (diffSec > 8) return null;
      }

      return LyricsResult(
        plainLyrics: doc.lines.map((l) => l.text).join('\n'),
        lines: doc.lines,
        isRealSync: true,
        hasWordSync: doc.hasWordSync,
        sourceDurationMs: doc.sourceDurationMs,
        sourceName: 'Apple Music',
        songWriters: doc.songWriters,
        precision: !doc.hasWordSync
            ? LyricsSyncPrecision.line
            : doc.hasSyllableSync
            ? LyricsSyncPrecision.syllable
            : LyricsSyncPrecision.word,
      );
    } catch (_) {
      return null;
    }
  }

  void close() => _dio.close(force: true);
}
