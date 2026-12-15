import 'dart:convert';

import 'package:dio/dio.dart';

import 'lyrics_match.dart';

/// Lyrics record from a community catalog: optional synced LRC, optional plain
/// text, plus the duration of the search hit they were matched against.
class CommunityLyrics {
  final String? synced;
  final String? plain;
  final int? durationMs;

  const CommunityLyrics({this.synced, this.plain, this.durationMs});

  bool get hasSynced => synced != null && synced!.trim().isNotEmpty;
  bool get isEmpty => !hasSynced && (plain == null || plain!.trim().isEmpty);
}

final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#\d+|[a-zA-Z]+);');

/// Decodes the handful of HTML entities lyrics catalogs embed in text/API
/// payloads without pulling in a full HTML parser.
String decodeHtmlEntities(String input) {
  if (!input.contains('&')) return input;
  return input.replaceAllMapped(_entity, (m) {
    final body = m.group(1)!;
    if (body.startsWith('#x') || body.startsWith('#X')) {
      final code = int.tryParse(body.substring(2), radix: 16);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    }
    if (body.startsWith('#')) {
      final code = int.tryParse(body.substring(1));
      return code == null ? m.group(0)! : String.fromCharCode(code);
    }
    return switch (body.toLowerCase()) {
      'amp' => '&',
      'lt' => '<',
      'gt' => '>',
      'quot' => '"',
      'apos' => "'",
      'nbsp' => ' ',
      'ndash' => '–',
      'mdash' => '—',
      _ => m.group(0)!,
    };
  });
}

dynamic _decodeJson(dynamic data) {
  if (data is! String) return data;
  var text = data.trim();
  final callback = RegExp(r'^[a-zA-Z_$][\w$]*\((.*)\)\s*;?$', dotAll: true);
  final wrapped = callback.firstMatch(text);
  if (wrapped != null) text = wrapped.group(1)!.trim();
  try {
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

String? _decodeBase64Text(String raw) {
  final compact = raw.replaceAll(RegExp(r'\s+'), '');
  if (compact.isEmpty) return null;
  try {
    return utf8.decode(base64.decode(compact));
  } catch (_) {
    return null;
  }
}

/// QQ Music: line-synced LRC for a large catalog, including Russian and
/// international releases that NetEase/LRCLIB may miss.
class QqMusicLyricsSource {
  static const _searchUrl =
      'https://c.y.qq.com/soso/fcgi-bin/client_search_cp';
  static const _lyricUrl =
      'https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg';

  final Dio _dio;

  QqMusicLyricsSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
                'Referer': 'https://y.qq.com/',
              },
            ),
          );

  Future<CommunityLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async {
    final queries = <String>{'$title $artist'.trim(), title.trim()};
    for (final query in queries) {
      final match = await _findSong(query, title, artist, duration);
      if (match == null) continue;
      final lyrics = await _lyrics(match.$1, durationMs: match.$2);
      if (lyrics != null && !lyrics.isEmpty) return lyrics;
    }
    return null;
  }

  Future<(String mid, int? durationMs)?> _findSong(
    String query,
    String title,
    String artist,
    Duration? duration,
  ) async {
    try {
      final res = await _dio.get<dynamic>(
        _searchUrl,
        queryParameters: {
          'w': query,
          'p': 1,
          'n': 10,
          'cr': 1,
          'new_json': 1,
          'format': 'json',
        },
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode != 200) return null;
      final data = _decodeJson(res.data);
      if (data is! Map) return null;
      final list = data['data']?['song']?['list'];
      if (list is! List) return null;

      (String, int?)? best;
      var bestScore = double.negativeInfinity;
      for (final item in list) {
        if (item is! Map) continue;
        final mid = (item['mid'] ?? item['songmid']) as String? ?? '';
        if (mid.isEmpty) continue;
        final name =
            (item['title'] ?? item['songname']) as String? ?? '';
        final artists = [
          for (final s in (item['singer'] as List? ?? const []))
            if (s is Map && s['name'] is String) s['name'] as String,
        ];
        final interval = (item['interval'] as num?)?.toInt() ?? 0;
        final durationMs = interval > 0 ? interval * 1000 : null;
        final score = LyricsMatch.score(
          wantTitle: title,
          wantArtist: artist,
          wantDuration: duration,
          title: name,
          artists: artists,
          duration: Duration(milliseconds: durationMs ?? 0),
        );
        if (score != null && score > bestScore) {
          bestScore = score;
          best = (mid, durationMs);
        }
      }
      return best;
    } catch (_) {
      return null;
    }
  }

  Future<CommunityLyrics?> _lyrics(String mid, {int? durationMs}) async {
    try {
      final res = await _dio.get<dynamic>(
        _lyricUrl,
        queryParameters: {
          'songmid': mid,
          'format': 'json',
          'nobase64': 1,
          'g_tk': 5381,
        },
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode != 200) return null;
      final data = _decodeJson(res.data);
      if (data is! Map) return null;
      var lyric = data['lyric'] as String?;
      if (lyric == null || lyric.trim().isEmpty) return null;
      lyric = decodeHtmlEntities(lyric);
      if (!lyric.contains('[') && !lyric.contains('<')) {
        // Some responses ignore nobase64 and ship base64-encoded LRC.
        lyric = _decodeBase64Text(lyric) ?? lyric;
      }
      if (!lyric.contains('[')) return null;
      return CommunityLyrics(synced: lyric, durationMs: durationMs);
    } catch (_) {
      return null;
    }
  }

  void close() => _dio.close(force: true);
}

/// Kugou Music: public lyric catalog (LRC delivered base64-encoded).
class KugouLyricsSource {
  static const _searchUrls = [
    'https://mobilecdn.kugou.com/api/v3/search/song',
    'https://msearchcdn.kugou.com/api/v3/search/song',
  ];
  static const _lyricSearchUrl = 'https://krcs.kugou.com/search';
  static const _lyricDownloadUrl = 'https://krcs.kugou.com/download';

  final Dio _dio;

  KugouLyricsSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
                'Referer': 'https://www.kugou.com/',
              },
            ),
          );

  Future<CommunityLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async {
    final queries = <String>{'$title $artist'.trim(), title.trim()};
    for (final query in queries) {
      final song = await _findSong(query, title, artist, duration);
      if (song == null) continue;
      final lyrics = await _lyrics(song.$1, song.$2, song.$3);
      if (lyrics != null && !lyrics.isEmpty) return lyrics;
    }
    return null;
  }

  Future<(String hash, int? durationMs, int? albumAudioId)?> _findSong(
    String query,
    String title,
    String artist,
    Duration? duration,
  ) async {
    for (final url in _searchUrls) {
      try {
        final res = await _dio.get<dynamic>(
          url,
          queryParameters: {
            'format': 'json',
            'keyword': query,
            'page': 1,
            'pagesize': 10,
            'showtype': 1,
          },
          options: Options(validateStatus: (s) => s != null && s < 500),
        );
        if (res.statusCode != 200) continue;
        final data = _decodeJson(res.data);
        if (data is! Map) continue;
        final list = data['data']?['info'];
        if (list is! List) continue;

        (String, int?, int?)? best;
        var bestScore = double.negativeInfinity;
        for (final item in list) {
          if (item is! Map) continue;
          final hash = item['hash'] as String? ?? '';
          if (hash.isEmpty) continue;
          var name = item['songname'] as String? ?? '';
          final filename = item['filename'] as String? ?? '';
          if (name.isEmpty && filename.contains(' - ')) {
            name = filename.substring(filename.indexOf(' - ') + 3);
          }
          final singer =
              item['singername'] as String? ??
              (filename.contains(' - ')
                  ? filename.substring(0, filename.indexOf(' - '))
                  : '');
          final seconds = (item['duration'] as num?)?.toInt() ?? 0;
          final durationMs = seconds > 0 ? seconds * 1000 : null;
          final score = LyricsMatch.score(
            wantTitle: title,
            wantArtist: artist,
            wantDuration: duration,
            title: name,
            artists: [singer],
            duration: Duration(milliseconds: durationMs ?? 0),
          );
          if (score != null && score > bestScore) {
            bestScore = score;
            best = (
              hash,
              durationMs,
              (item['album_audio_id'] as num?)?.toInt(),
            );
          }
        }
        if (best != null) return best;
      } catch (_) {
        continue;
      }
    }
    return null;
  }

  Future<CommunityLyrics?> _lyrics(
    String hash,
    int? durationMs,
    int? albumAudioId,
  ) async {
    try {
      final res = await _dio.get<dynamic>(
        _lyricSearchUrl,
        queryParameters: {
          'ver': 1,
          'man': 'yes',
          'client': 'mobi',
          'keyword': '',
          'duration': durationMs ?? 0,
          'hash': hash,
          if (albumAudioId != null) 'album_audio_id': albumAudioId,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200) return null;
      final data = _decodeJson(res.data);
      if (data is! Map) return null;
      final candidates = data['candidates'];
      if (candidates is! List || candidates.isEmpty) return null;

      for (final candidate in candidates) {
        if (candidate is! Map) continue;
        final id = candidate['id'];
        final accesskey = candidate['accesskey'] as String? ?? '';
        if (id == null || accesskey.isEmpty) continue;
        final text = await _download(id.toString(), accesskey, durationMs);
        if (text != null && !text.isEmpty) return text;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<CommunityLyrics?> _download(
    String id,
    String accesskey,
    int? durationMs,
  ) async {
    try {
      final res = await _dio.get<dynamic>(
        _lyricDownloadUrl,
        queryParameters: {
          'ver': 1,
          'client': 'pc',
          'id': id,
          'accesskey': accesskey,
          'fmt': 'lrc',
          'charset': 'utf8',
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200) return null;
      final data = _decodeJson(res.data);
      if (data is! Map) return null;
      final content = data['content'] as String? ?? '';
      if (content.trim().isEmpty) return null;
      final synced = _decodeBase64Text(content) ?? content;
      if (!synced.contains('[')) return null;
      return CommunityLyrics(synced: synced, durationMs: durationMs);
    } catch (_) {
      return null;
    }
  }

  void close() => _dio.close(force: true);
}

/// Genius: community plain-text lyrics scraped from the public song pages.
class GeniusLyricsSource {
  static const _searchUrl = 'https://genius.com/api/search/multi';
  static const _webBase = 'https://genius.com';

  final Dio _dio;

  GeniusLyricsSource({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 9),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
                'Accept': 'application/json, text/html;q=0.9',
              },
            ),
          );

  Future<CommunityLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async {
    final hits = await _search(title, artist);
    for (final url in hits) {
      final text = await _pageLyrics(url);
      if (text != null && text.trim().isNotEmpty) {
        return CommunityLyrics(plain: text);
      }
    }
    return null;
  }

  Future<List<String>> _search(String title, String artist) async {
    try {
      final res = await _dio.get<dynamic>(
        _searchUrl,
        queryParameters: {'per_page': 5, 'q': '$title $artist'.trim()},
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200) return const [];
      final data = _decodeJson(res.data);
      if (data is! Map) return const [];
      final sections = data['response']?['sections'];
      if (sections is! List) return const [];

      final scored = <({double score, String url})>[];
      for (final section in sections) {
        if (section is! Map) continue;
        final sectionHits = section['hits'];
        if (sectionHits is! List) continue;
        for (final hit in sectionHits) {
          if (hit is! Map) continue;
          if ((hit['type'] as String? ?? '') != 'song') continue;
          final result = hit['result'];
          if (result is! Map) continue;
          final path = result['url'] as String? ?? '';
          if (path.isEmpty) continue;
          final primary = result['primary_artist'];
          final artistName = primary is Map
              ? (primary['name'] as String? ?? '')
              : '';
          final score = LyricsMatch.score(
            wantTitle: title,
            wantArtist: artist,
            wantDuration: null,
            title: (result['title'] as String? ??
                    result['title_with_featured'] as String? ??
                    ''),
            artists: [artistName],
            duration: null,
          );
          if (score == null) continue;
          final url = path.startsWith('http') ? path : '$_webBase$path';
          scored.add((score: score, url: url));
        }
      }
      scored.sort((a, b) => b.score.compareTo(a.score));
      return scored.take(2).map((e) => e.url).toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<String?> _pageLyrics(String url) async {
    try {
      final res = await _dio.get<dynamic>(
        url,
        options: Options(
          responseType: ResponseType.plain,
          validateStatus: (s) => s != null && s < 500,
        ),
      );
      if (res.statusCode != 200 || res.data is! String) return null;
      return extractLyrics(res.data as String);
    } catch (_) {
      return null;
    }
  }

  /// Extracts lyrics text from a Genius song page: every
  /// `data-lyrics-container="true"` block in document order.
  static String? extractLyrics(String html) {
    final opens = RegExp(
      r'<div[^>]*\bdata-lyrics-container="true"[^>]*>',
      caseSensitive: false,
    );
    if (!opens.hasMatch(html)) return null;
    final chunks = <String>[];
    for (final match in opens.allMatches(html)) {
      final start = match.end;
      var depth = 1;
      var cursor = start;
      final tag = RegExp(r'<(/?)div\b[^>]*>', caseSensitive: false);
      while (depth > 0) {
        final next = tag.firstMatch(html.substring(cursor));
        if (next == null) break;
        if (next.group(1) == '/') {
          depth--;
          if (depth == 0) {
            chunks.add(html.substring(start, cursor + next.start));
            break;
          }
        } else {
          depth++;
        }
        cursor += next.end;
      }
    }
    if (chunks.isEmpty) return null;

    final lines = <String>[];
    for (final chunk in chunks) {
      var text = chunk
          .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
          .replaceAll(
            RegExp(r'</?(?:div|p|h[1-6])\b[^>]*>', caseSensitive: false),
            '\n',
          )
          .replaceAll(RegExp(r'<[^>]+>'), '');
      text = decodeHtmlEntities(text);
      for (final raw in text.split('\n')) {
        final line = raw.replaceAll('\u00a0', ' ').trimRight();
        lines.add(line);
      }
    }
    final cleaned = lines
        .map((l) => l.trim())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  void close() => _dio.close(force: true);
}
