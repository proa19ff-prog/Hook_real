import 'package:dio/dio.dart';

import '../domain/lrc_parser.dart';
import '../domain/lyric_line.dart';
import '../domain/ttml_parser.dart';
import 'lyrics_match.dart';
import 'lyrics_result.dart';

/// Public word- and syllable-synchronized lyrics aggregator serving Apple Music
/// TTML-derived JSON, Musixmatch word-sync, and Spotify line sync without
/// requiring user credentials.
class LyricsPlusSource {
  static const _defaultBaseUrl = 'https://lyricsplus.binimum.org';

  final Dio _dio;
  final String baseUrl;

  LyricsPlusSource({Dio? dio, this.baseUrl = _defaultBaseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: const {
                'User-Agent':
                    'Hook-Music-Player/1.0 (https://github.com/hook)',
                'Accept': 'application/json',
              },
            ),
          );

  static const defaultSources = 'apple,musixmatch,spotify,musixmatch-word';

  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
    String sourceFilter = defaultSources,
  }) async {
    try {
      final res = await _dio.get<dynamic>(
        '$baseUrl/v2/lyrics/get',
        queryParameters: {
          'title': title,
          'artist': artist,
          if (duration != null && duration.inSeconds > 0)
            'duration': duration.inSeconds,
          'source': sourceFilter,
        },
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200 || res.data is! Map) return null;
      return parsePayload(
        Map<String, dynamic>.from(res.data as Map),
        wantTitle: title,
        wantArtist: artist,
        wantDuration: duration,
      );
    } catch (_) {
      return null;
    }
  }

  /// Exposed for deterministic unit testing against recorded API payloads.
  static LyricsResult? parsePayload(
    Map<String, dynamic> data, {
    required String wantTitle,
    required String wantArtist,
    Duration? wantDuration,
  }) {
    final rawLines = data['lyrics'];
    if (rawLines is! List || rawLines.isEmpty) return null;

    final meta = data['metadata'] is Map
        ? Map<String, dynamic>.from(data['metadata'] as Map)
        : const <String, dynamic>{};

    final gotTitle = (meta['title'] as String? ?? '').trim();
    final gotArtist = (meta['artist'] as String? ?? '').trim();
    final totalDuration = TtmlParser.parseTime(
      meta['totalDuration']?.toString(),
    );

    if (gotTitle.isEmpty || gotArtist.isEmpty) return null;
    final matchScore = LyricsMatch.score(
      wantTitle: wantTitle,
      wantArtist: wantArtist,
      wantDuration: wantDuration,
      title: gotTitle,
      artists: [gotArtist],
      duration: totalDuration,
    );
    if (matchScore == null) return null;

    final type = (data['type'] as String? ?? '').toLowerCase();
    final rawSource = (meta['source'] as String? ?? '').trim();
    final sourceName = _friendlySourceName(rawSource);

    final songWriters = (meta['songWriters'] as List? ?? const [])
        .map((e) => e.toString().trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);

    final songParts = <int, String>{};
    final partsList = meta['songParts'] as List? ?? const [];
    for (var i = 0; i < partsList.length; i++) {
      final p = partsList[i];
      if (p is Map) {
        final name = (p['name'] as String? ?? '').trim();
        final divIndex = (p['divIndex'] as num?)?.toInt() ?? i;
        if (name.isNotEmpty) songParts[divIndex] = name;
      }
    }

    final agents = meta['agents'] is Map
        ? Map<String, dynamic>.from(meta['agents'] as Map)
        : const <String, dynamic>{};
    final placements = <String, LyricPlacement>{};

    String? performerFor(String? singer) {
      if (singer == null || singer.isEmpty) return null;
      final agentMeta = agents[singer];
      if (agentMeta is Map) {
        final candidate = TtmlParser.cleanAgentName(
          (agentMeta['name'] ?? agentMeta['alias'])?.toString(),
        );
        if (candidate != null) return candidate;
      }
      return TtmlParser.cleanAgentName(singer);
    }

    LyricPlacement placementFor(String? singer) {
      if (singer == null || singer.isEmpty) return LyricPlacement.left;
      if (placements.containsKey(singer)) return placements[singer]!;
      final agentMeta = agents[singer];
      final isGroup =
          agentMeta is Map &&
          (agentMeta['type']?.toString().toLowerCase() == 'group');
      final lower = singer.trim().toLowerCase();
      final resolved = switch (lower) {
        'v1' => LyricPlacement.left,
        'v2' => LyricPlacement.right,
        'v1000' || 'both' || 'duet' => LyricPlacement.center,
        _ when isGroup => LyricPlacement.center,
        _ =>
          placements.length.isEven
              ? LyricPlacement.left
              : LyricPlacement.right,
      };
      placements[singer] = resolved;
      return resolved;
    }

    final parsed = <LyricLine>[];
    var anyWordSync = false;
    var anySyllableSplit = false;

    for (var i = 0; i < rawLines.length; i++) {
      final item = rawLines[i];
      if (item is! Map) continue;
      final startMs = (item['time'] as num?)?.toInt();
      if (startMs == null) continue;
      final durMs = (item['duration'] as num?)?.toInt() ?? 0;
      final lineStart = Duration(milliseconds: startMs);

      Duration? nextStart;
      for (var j = i + 1; j < rawLines.length; j++) {
        final next = rawLines[j];
        if (next is Map && next['time'] is num) {
          nextStart = Duration(milliseconds: (next['time'] as num).toInt());
          break;
        }
      }

      final rawLineEnd = durMs > 0
          ? Duration(milliseconds: startMs + durMs)
          : (nextStart ?? lineStart + const Duration(seconds: 4));
      final lineEnd =
          (durMs > 0 && durMs < 600 && nextStart != null && nextStart > lineStart)
          ? nextStart
          : rawLineEnd;

      final element = item['element'] is Map
          ? Map<String, dynamic>.from(item['element'] as Map)
          : const <String, dynamic>{};
      final singer = (element['singer'] as String?)?.trim();
      final placement = placementFor(singer);
      final performer = performerFor(singer);
      final partIdx = (element['songPartIndex'] as num?)?.toInt();
      final songPart = partIdx == null ? null : songParts[partIdx];

      final syllabus = item['syllabus'] as List? ?? const [];
      final leadWords = <LyricWord>[];
      final bgWords = <LyricWord>[];

      for (final token in syllabus) {
        if (token is! Map) continue;
        final wText = token['text']?.toString() ?? '';
        if (wText.trim().isEmpty) continue;
        final wTime = (token['time'] as num?)?.toInt();
        final wDur = (token['duration'] as num?)?.toInt() ?? 0;
        if (wTime == null) continue;
        final start = Duration(milliseconds: wTime);
        final end = Duration(
          milliseconds: wDur > 0 ? wTime + wDur : wTime + 180,
        );
        final word = LyricWord(text: wText, startTime: start, endTime: end);
        if (token['isBackground'] == true) {
          bgWords.add(word);
        } else {
          leadWords.add(word);
        }
      }

      final isWordMode = type == 'word' || type == 'syllable';
      final hasRealWords = isWordMode && leadWords.isNotEmpty;
      final rawText = (item['text'] as String? ?? '').trim();
      final leadText = leadWords.isNotEmpty
          ? leadWords.map((w) => w.text).join().trim()
          : rawText;

      List<LyricWord> effectiveLeadWords;
      if (hasRealWords) {
        effectiveLeadWords = leadWords;
        anyWordSync = true;
        if (leadWords.any((w) => !w.endsWithWhitespace && w != leadWords.last)) {
          anySyllableSplit = true;
        }
      } else if (leadText.isNotEmpty) {
        effectiveLeadWords = LrcParser.estimateWords(
          leadText,
          lineStart,
          durMs > 0 ? lineEnd : nextStart,
        );
      } else {
        effectiveLeadWords = const [];
      }

      final backing = <LyricLine>[];
      if (bgWords.isNotEmpty) {
        final cleanBgWords = _stripParens(bgWords);
        final bgText = cleanBgWords.map((w) => w.text).join().trim();
        if (bgText.isNotEmpty) {
          final bgStart = cleanBgWords.first.startTime;
          final bgEnd = cleanBgWords.fold(
            bgStart,
            (end, w) => w.endTime > end ? w.endTime : end,
          );
          backing.add(
            LyricLine(
              startTime: bgStart,
              endTime: bgEnd,
              text: bgText,
              words: cleanBgWords,
              hasRealWordTimings: isWordMode,
              singer: singer,
              placement: placement,
              isBacking: true,
              songPart: songPart,
              performer: performer,
            ),
          );
        }
      }

      if (leadText.isEmpty && backing.isEmpty) continue;
      if (leadText.isEmpty) {
        parsed.addAll(backing);
        continue;
      }

      parsed.add(
        LyricLine(
          startTime: lineStart,
          endTime: lineEnd,
          text: leadText,
          words: effectiveLeadWords,
          hasRealWordTimings: hasRealWords,
          singer: singer,
          placement: placement,
          backingVocals: backing,
          songPart: songPart,
          performer: performer,
        ),
      );
    }

    if (parsed.isEmpty || LrcParser.looksUnsynced(parsed)) return null;

    return LyricsResult(
      plainLyrics: parsed.map((l) => l.text).join('\n'),
      lines: parsed,
      isRealSync: true,
      hasWordSync: anyWordSync,
      sourceDurationMs:
          totalDuration != null && totalDuration > Duration.zero
              ? totalDuration.inMilliseconds
              : null,
      sourceName: sourceName,
      songWriters: songWriters,
      precision: !anyWordSync
          ? LyricsSyncPrecision.line
          : (anySyllableSplit || type == 'syllable')
          ? LyricsSyncPrecision.syllable
          : LyricsSyncPrecision.word,
    );
  }

  static List<LyricWord> _stripParens(List<LyricWord> words) {
    if (words.isEmpty) return words;
    final joined = words.map((w) => w.text).join().trim();
    if (!(joined.startsWith('(') && joined.endsWith(')'))) return words;
    final clean = <LyricWord>[];
    for (var i = 0; i < words.length; i++) {
      var text = words[i].text;
      if (i == 0) text = text.replaceFirst('(', '');
      if (i == words.length - 1) {
        text = text.replaceFirst(RegExp(r'\)\s*$'), '');
      }
      if (text.trim().isNotEmpty) {
        clean.add(
          LyricWord(
            text: text,
            startTime: words[i].startTime,
            endTime: words[i].endTime,
          ),
        );
      }
    }
    return clean;
  }

  static String _friendlySourceName(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('apple') || lower == 'lrc.red') return 'Apple Music';
    if (lower.contains('musixmatch')) return 'Musixmatch';
    if (lower.contains('spotify')) return 'Spotify';
    return raw.isEmpty ? 'Lyrics+' : raw;
  }

  void close() => _dio.close(force: true);
}
