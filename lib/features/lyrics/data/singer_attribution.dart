import 'package:dio/dio.dart';

import '../domain/lyric_line.dart';
import 'lyrics_match.dart';
import 'lyrics_result.dart';

/// Queries `api.lyrics.ovh` (public non-gated lyrics text endpoint) to obtain
/// plain lyrics containing inline section/performer markers such as
/// `(The Kid LAROI)` or `(Justin Bieber)` on multi-artist tracks.
class LyricsOvhSource {
  static const _defaultBaseUrl = 'https://api.lyrics.ovh/v1';

  final Dio _dio;
  final String baseUrl;

  LyricsOvhSource({Dio? dio, this.baseUrl = _defaultBaseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(milliseconds: 2500),
              receiveTimeout: const Duration(milliseconds: 3500),
              headers: const {
                'User-Agent':
                    'Hook-Music-Player/1.0 (https://github.com/hook)',
                'Accept': 'application/json',
              },
            ),
          );

  Future<String?> fetch({
    required String artist,
    required String title,
  }) async {
    final cleanArtist = artist.trim();
    final cleanTitle = title.trim();
    if (cleanArtist.isEmpty || cleanTitle.isEmpty) return null;
    try {
      final url =
          '$baseUrl/${Uri.encodeComponent(cleanArtist)}/${Uri.encodeComponent(cleanTitle)}';
      final res = await _dio.get<dynamic>(
        url,
        options: Options(validateStatus: (s) => s != null && s < 500),
      );
      if (res.statusCode != 200 || res.data is! Map) return null;
      final text = (res.data as Map)['lyrics'] as String?;
      if (text == null || text.trim().isEmpty) return null;
      return text;
    } catch (_) {
      return null;
    }
  }

  void close() => _dio.close(force: true);
}

/// Resolves who is singing each lyric line / section when tracks have multiple
/// vocalists, featured artists, TTML agents, or section-performer headers.
class SingerAttribution {
  static final _artistSplit = RegExp(
    r'\s*(?:,|&|\+|/|;|\bfeat\.?|\bft\.?|\bwith\b|\bx\b|\band\b|\bи\b)\s*',
    caseSensitive: false,
  );
  static final _titleFeat = RegExp(
    r'[\(\[]\s*(?:feat|ft|with)\.?\s+([^\)\]]+)[\)\]]|\b(?:feat|ft)\.?\s+([^\(\[\)\]]+)$',
    caseSensitive: false,
  );
  static final _bracketSection = RegExp(r'^\[([^\]]{2,80})\]$');
  static final _parenHeader = RegExp(r'^\(([^()]{2,64})\)$');
  static final _sectionKeywords = RegExp(
    r'\b(?:intro|verse|pre-?chorus|chorus|post-?chorus|bridge|outro|hook|refrain|interlude|solo|part|интро|куплет|предприпев|припев|постприпев|бридж|аутро|скит|часть)\b',
    caseSensitive: false,
  );
  static final _groupWords = RegExp(
    r'^(?:all|both|everyone|together|choir|ensemble|crowd|вместе|все)$',
    caseSensitive: false,
  );

  /// Extracts display-cased individual artist names from [artistName] plus
  /// any `(feat. X)` / `(with X)` credits inside [title].
  static List<String> extractArtists(String title, String artistName) {
    final candidates = <String>[];
    final seen = <String>{};

    void addChunk(String raw) {
      for (final piece in raw.split(_artistSplit)) {
        final clean = piece
            .replaceAll(RegExp(r'^[\(\[\s]+|[\)\]\s]+$'), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (clean.length < 2) continue;
        final key = LyricsMatch.compact(clean);
        if (key.length < 2 || !seen.add(key)) continue;
        candidates.add(clean);
      }
    }

    addChunk(artistName);
    for (final match in _titleFeat.allMatches(title)) {
      final featured = match.group(1) ?? match.group(2);
      if (featured != null) addChunk(featured);
    }
    return candidates;
  }

  /// Parses section/performer markers from plain lyrics such as:
  /// - `[Verse 1: Justin Bieber]` / `[Припев: Скриптонит]`
  /// - `(The Kid LAROI)` / `(The Kid LAROI & Justin Bieber)`
  static List<({String? performer, String text})> parseAnnotatedLines(
    String rawText, {
    List<String> knownArtists = const [],
  }) {
    final compactArtists = [
      for (final artist in knownArtists) LyricsMatch.translitCompact(artist),
    ];
    final out = <({String? performer, String text})>[];
    String? currentPerformer;
    final rawLines = rawText.replaceAll('\r\n', '\n').split('\n');

    bool matchesKnownArtist(String candidate) {
      if (compactArtists.isEmpty) return false;
      final parts = candidate
          .split(RegExp(r'\s*(?:,|&|\band\b|\bx\b|/)\s*', caseSensitive: false))
          .map(LyricsMatch.translitCompact)
          .where((p) => p.length >= 2)
          .toList();
      if (parts.isEmpty) return false;
      return parts.any(
        (part) => compactArtists.any(
          (known) =>
              part == known ||
              (known.length >= 4 && part.contains(known)) ||
              (part.length >= 4 && known.contains(part)),
        ),
      );
    }

    String? normalizeHeaderPerformer(String raw, {required bool strictKnown}) {
      final clean = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (clean.isEmpty) return null;
      if (_groupWords.hasMatch(clean)) {
        if (knownArtists.length >= 2) {
          return knownArtists.take(2).join(' & ');
        }
        return clean;
      }
      if (strictKnown && !matchesKnownArtist(clean)) return null;
      return clean;
    }

    for (var i = 0; i < rawLines.length; i++) {
      final line = rawLines[i].trim();
      if (line.isEmpty) continue;

      final bracket = _bracketSection.firstMatch(line);
      if (bracket != null) {
        final inner = bracket.group(1)!.trim();
        final sepMatch = RegExp(r'\s*(?::|—|–|-)\s*').firstMatch(inner);
        if (sepMatch != null && sepMatch.start > 0) {
          final before = inner.substring(0, sepMatch.start).trim();
          final after = inner.substring(sepMatch.end).trim();
          if (_sectionKeywords.hasMatch(before) && after.isNotEmpty) {
            final p = normalizeHeaderPerformer(after, strictKnown: false);
            if (p != null) currentPerformer = p;
          } else {
            final p = normalizeHeaderPerformer(inner, strictKnown: true);
            if (p != null) currentPerformer = p;
          }
        } else if (!_sectionKeywords.hasMatch(inner)) {
          final p = normalizeHeaderPerformer(inner, strictKnown: true);
          if (p != null) currentPerformer = p;
        }
        continue;
      }

      final paren = _parenHeader.firstMatch(line);
      if (paren != null) {
        final prevBlank = i == 0 || rawLines[i - 1].trim().isEmpty;
        final inner = paren.group(1)!.trim();
        if (prevBlank || matchesKnownArtist(inner)) {
          final p = normalizeHeaderPerformer(inner, strictKnown: true);
          if (p != null) {
            currentPerformer = p;
            continue;
          }
        }
      }

      // Handle inline `Artist: line text` prefixes when matching a track artist.
      final inlineColon = line.indexOf(':');
      var cleanLine = line;
      if (inlineColon > 1 && inlineColon < 42) {
        final speaker = line.substring(0, inlineColon).trim();
        final rest = line.substring(inlineColon + 1).trim();
        if (!_sectionKeywords.hasMatch(speaker) &&
            rest.isNotEmpty &&
            matchesKnownArtist(speaker)) {
          final p = normalizeHeaderPerformer(speaker, strictKnown: true);
          if (p != null) {
            currentPerformer = p;
            cleanLine = rest;
          }
        }
      }

      out.add((performer: currentPerformer, text: cleanLine));
    }
    return out;
  }

  /// Enriches [result] lines with `performer` labels where multi-artist or
  /// explicit performer metadata is available.
  static Future<LyricsResult> enrich({
    required LyricsResult result,
    required String title,
    required String artistName,
    String? rawTitle,
    LyricsOvhSource? ovhSource,
  }) async {
    if (!result.isRealSync || result.lines.isEmpty) return result;

    final artists = extractArtists(rawTitle ?? title, artistName);
    final distinctVoices = <String>{
      for (final l in result.lines)
        if (!l.isBacking && (l.singer?.trim().isNotEmpty ?? false))
          l.singer!.trim(),
    };
    final distinctPlacements = <LyricPlacement>{
      for (final l in result.lines)
        if (!l.isBacking) l.placement,
    };
    final existingPerformers = <String>{
      for (final l in result.lines)
        if (l.performer?.trim().isNotEmpty ?? false) l.performer!.trim(),
    };

    final isMultiVoiceTrack =
        artists.length >= 2 ||
        distinctVoices.length >= 2 ||
        distinctPlacements.length >= 2 ||
        existingPerformers.length >= 2;
    if (!isMultiVoiceTrack) {
      // Drop solitary redundant performer tags so solo tracks stay clean.
      if (existingPerformers.length <= 1 &&
          result.lines.any((l) => l.performer != null)) {
        return _withLines(result, [
          for (final l in result.lines) _clearPerformer(l),
        ]);
      }
      return result;
    }

    String? annotationText = result.plainLyrics;
    var parsedAnnotated = annotationText == null || annotationText.trim().isEmpty
        ? const <({String? performer, String text})>[]
        : parseAnnotatedLines(annotationText, knownArtists: artists);

    var hasHeaderAttribution = parsedAnnotated.any((e) => e.performer != null);
    if (!hasHeaderAttribution &&
        ovhSource != null &&
        artists.length >= 2 &&
        existingPerformers.length < 2) {
      var ovh = await ovhSource.fetch(artist: artists.first, title: title);
      if (ovh == null || ovh.trim().isEmpty) {
        ovh = await ovhSource.fetch(
          artist: artists.take(2).join(' & '),
          title: title,
        );
      }
      if (ovh != null && ovh.trim().isNotEmpty) {
        final ovhParsed = parseAnnotatedLines(ovh, knownArtists: artists);
        if (ovhParsed.any((e) => e.performer != null)) {
          parsedAnnotated = ovhParsed;
          hasHeaderAttribution = true;
        }
      }
    }

    final linePerformers = List<String?>.generate(
      result.lines.length,
      (i) => result.lines[i].performer,
    );

    if (hasHeaderAttribution) {
      _alignPerformers(result.lines, parsedAnnotated, linePerformers);
    }

    // Propagate strong performer consensus per TTML agent id (`v1`, `v2`, ...).
    if (distinctVoices.length >= 2) {
      final votes = <String, Map<String, int>>{};
      for (var i = 0; i < result.lines.length; i++) {
        final singer = result.lines[i].singer?.trim();
        final performer = linePerformers[i];
        if (singer == null || singer.isEmpty || performer == null) continue;
        final bucket = votes.putIfAbsent(singer, () => <String, int>{});
        bucket[performer] = (bucket[performer] ?? 0) + 1;
      }

      final resolvedBySinger = <String, String>{};
      for (final entry in votes.entries) {
        final sorted = entry.value.entries.toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        if (sorted.isNotEmpty) {
          resolvedBySinger[entry.key] = sorted.first.key;
        }
      }

      // Fallback assignment from split track artists by agent/placement order.
      if (artists.length >= 2) {
        final soloAgents = <String>[];
        for (final l in result.lines) {
          final s = l.singer?.trim();
          if (s == null || s.isEmpty || l.isBacking) continue;
          final lower = s.toLowerCase();
          if (lower == 'v1000' ||
              lower == 'both' ||
              lower == 'duet' ||
              l.placement == LyricPlacement.center) {
            resolvedBySinger.putIfAbsent(s, () => artists.take(2).join(' & '));
            continue;
          }
          if (!soloAgents.contains(s)) soloAgents.add(s);
        }
        var artistCursor = 0;
        for (final agent in soloAgents) {
          if (resolvedBySinger.containsKey(agent)) {
            artistCursor++;
            continue;
          }
          if (artistCursor < artists.length) {
            resolvedBySinger[agent] = artists[artistCursor];
            artistCursor++;
          }
        }
      }

      for (var i = 0; i < result.lines.length; i++) {
        final existing = linePerformers[i];
        if (existing != null && existing.isNotEmpty) continue;
        final singer = result.lines[i].singer?.trim();
        if (singer != null && resolvedBySinger.containsKey(singer)) {
          linePerformers[i] = resolvedBySinger[singer];
        }
      }
    }

    final finalUnique = linePerformers.whereType<String>().toSet();
    if (finalUnique.length < 2 && artists.length < 2) {
      return result;
    }

    final updated = <LyricLine>[
      for (var i = 0; i < result.lines.length; i++)
        result.lines[i].copyWith(
          performer: linePerformers[i],
          backingVocals: [
            for (final b in result.lines[i].backingVocals)
              b.performer != null || linePerformers[i] == null
                  ? b
                  : b.copyWith(performer: linePerformers[i]),
          ],
        ),
    ];
    return _withLines(result, updated);
  }

  static void _alignPerformers(
    List<LyricLine> lines,
    List<({String? performer, String text})> annotated,
    List<String?> out,
  ) {
    final annCompact = [
      for (final a in annotated) LyricsMatch.compact(a.text),
    ];
    var cursor = 0;
    for (var i = 0; i < lines.length; i++) {
      if (out[i] != null) continue;
      final target = LyricsMatch.compact(lines[i].text);
      if (target.length < 3) continue;

      final searchEnd = (cursor + 18).clamp(0, annotated.length);
      int? matchedIdx;
      for (var j = cursor; j < searchEnd; j++) {
        final cand = annCompact[j];
        if (cand.length < 3) continue;
        if (cand == target ||
            (target.length >= 6 && cand.contains(target)) ||
            (cand.length >= 6 && target.contains(cand))) {
          matchedIdx = j;
          break;
        }
      }
      if (matchedIdx != null) {
        cursor = matchedIdx + 1;
        if (annotated[matchedIdx].performer case final String p) {
          out[i] = p;
        }
      }
    }
  }

  static LyricsResult _withLines(LyricsResult result, List<LyricLine> lines) =>
      LyricsResult(
        plainLyrics: result.plainLyrics,
        lines: lines,
        isRealSync: result.isRealSync,
        hasWordSync: result.hasWordSync,
        sourceDurationMs: result.sourceDurationMs,
        sourceName: result.sourceName,
        songWriters: result.songWriters,
        precision: result.precision,
      );

  static LyricLine _clearPerformer(LyricLine line) => LyricLine(
    startTime: line.startTime,
    endTime: line.endTime,
    text: line.text,
    words: line.words,
    hasRealWordTimings: line.hasRealWordTimings,
    singer: line.singer,
    placement: line.placement,
    isBacking: line.isBacking,
    backingVocals: [for (final b in line.backingVocals) _clearPerformer(b)],
    songPart: line.songPart,
  );
}
