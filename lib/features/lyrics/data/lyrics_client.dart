import 'dart:async';

import '../domain/lrc_parser.dart';
import '../domain/lyric_line.dart';
import '../domain/ttml_parser.dart';
import 'better_lyrics_source.dart';
import 'lrclib_client.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_result.dart';
import 'lyricsplus_source.dart';
import 'netease_lyrics_source.dart';
import 'singer_attribution.dart';

export 'lyrics_result.dart';

/// Multi-source lyrics resolver prioritizing syllable- and word-accurate timing:
/// 1. Syllable / Word sync: LyricsPlus (Apple Music / Musixmatch), NetEase YRC,
///    BetterLyrics (Apple Music TTML).
/// 2. Line sync: LRCLIB, LyricsPlus line fallback, NetEase LRC.
/// 3. Plain text fallback.
///
/// Providers are queried in parallel; unreachable sources fail gracefully.
class LyricsClient {
  final NeteaseLyricsSource _netease;
  final LrclibSource _lrclib;
  final LyricsPlusSource? _lyricsPlus;
  final BetterLyricsSource? _betterLyrics;
  final LyricsOvhSource? _lyricsOvh;
  final Map<String, LyricsResult?> _cache = {};
  final LyricsDiskCache _diskCache;

  /// When [netease] or [lrclib] fixtures are injected (such as in unit tests),
  /// extra live network sources remain disabled unless explicitly passed.
  LyricsClient({
    NeteaseLyricsSource? netease,
    LrclibSource? lrclib,
    LyricsPlusSource? lyricsPlus,
    BetterLyricsSource? betterLyrics,
    LyricsOvhSource? lyricsOvh,
    LyricsDiskCache? diskCache,
  }) : _netease = netease ?? NeteaseLyricsSource(),
       _lrclib = lrclib ?? LrclibSource(),
       _lyricsPlus =
           lyricsPlus ??
           (netease == null && lrclib == null ? LyricsPlusSource() : null),
       _betterLyrics =
           betterLyrics ??
           (netease == null && lrclib == null ? BetterLyricsSource() : null),
       _lyricsOvh =
           lyricsOvh ??
           (netease == null && lrclib == null ? LyricsOvhSource() : null),
       _diskCache = diskCache ?? LyricsDiskCache();

  static final _noise = [
    RegExp(
      r'[\(\[]\s*(official\s*)?(music\s*)?(video|audio|clip|visualizer)\s*[\)\]]',
      caseSensitive: false,
    ),
    RegExp(
      r'[\(\[]\s*(lyrics?|lyric video|текст)\s*[\)\]]',
      caseSensitive: false,
    ),
    RegExp(
      r'[\(\[]\s*(hd|hq|4k|ncs( release)?|free (dl|download)|out now)\s*[\)\]]',
      caseSensitive: false,
    ),
    RegExp(r'[\(\[]\s*(feat|ft|prod)\b.*?[\)\]]', caseSensitive: false),
    RegExp(r'\s(feat|ft)\.?\s.*$', caseSensitive: false),
  ];

  /// Strips "Artist - " prefixes and upload noise from SoundCloud-style titles.
  static String cleanTrackTitle(String rawTitle, String rawArtist) {
    var title = rawTitle
        .replaceAll('"', '')
        .replaceAll('«', '')
        .replaceAll('»', '');
    final artist = rawArtist.trim().toLowerCase();

    if (title.contains(' - ') || title.contains(' – ')) {
      final parts = title.split(RegExp(r'\s[-–]\s'));
      final first = parts.first.trim().toLowerCase();
      if (parts.length >= 2 &&
          (first == artist ||
              artist.contains(first) ||
              first.contains(artist.split(RegExp(r'[,&]')).first.trim()))) {
        title = parts.sublist(1).join(' - ');
      }
    }

    for (final reg in _noise) {
      title = title.replaceAll(reg, '');
    }
    return title.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String cacheKey({
    required String trackName,
    required String artistName,
    Duration? duration,
    String? trackKey,
    LyricsSourcePreference source = LyricsSourcePreference.auto,
  }) {
    final metadataKey =
        '${trackName.trim().toLowerCase()}::${artistName.trim().toLowerCase()}::${duration?.inMilliseconds ?? 0}';
    final base = trackKey == null ? metadataKey : '$trackKey::$metadataKey';
    return source == LyricsSourcePreference.auto
        ? base
        : '$base::source=${source.name}';
  }

  /// Parses a user-supplied `.ttml`, `.yrc`, `.lrc`, or plain lyrics file.
  static LyricsResult? parseCustomLyrics(String raw, {Duration? duration}) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.contains('<tt')) {
      final doc = TtmlParser.parse(trimmed);
      if (doc.lines.isNotEmpty) {
        return LyricsResult(
          plainLyrics: doc.lines.map((l) => l.text).join('\n'),
          lines: doc.lines,
          isRealSync: !LrcParser.looksUnsynced(doc.lines),
          hasWordSync: doc.hasWordSync,
          sourceDurationMs: doc.sourceDurationMs,
          sourceName: 'Local TTML',
          songWriters: doc.songWriters,
          precision: !doc.hasWordSync
              ? LyricsSyncPrecision.line
              : doc.hasSyllableSync
              ? LyricsSyncPrecision.syllable
              : LyricsSyncPrecision.word,
        );
      }
    }

    final yrcLines = LrcParser.parseYrc(trimmed);
    if (yrcLines.isNotEmpty && !LrcParser.looksUnsynced(yrcLines)) {
      return LyricsResult(
        plainLyrics: yrcLines.map((l) => l.text).join('\n'),
        lines: yrcLines,
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Local YRC',
        precision: LyricsSyncPrecision.word,
      );
    }

    final lrcLines = LrcParser.parse(trimmed);
    if (lrcLines.isNotEmpty && !LrcParser.looksUnsynced(lrcLines)) {
      final hasWordSync = lrcLines.every(
        (line) =>
            line.hasRealWordTimings &&
            line.backingVocals.every((backing) => backing.hasRealWordTimings),
      );
      return LyricsResult(
        plainLyrics: lrcLines.map((l) => l.text).join('\n'),
        lines: lrcLines,
        isRealSync: true,
        hasWordSync: hasWordSync,
        sourceName: 'Local LRC',
        precision: hasWordSync
            ? LyricsSyncPrecision.word
            : LyricsSyncPrecision.line,
      );
    }

    return LyricsResult(
      plainLyrics: trimmed,
      lines: LrcParser.synthesizeFromPlainText(
        trimmed,
        duration ?? const Duration(minutes: 3),
      ),
      sourceName: 'Local',
      precision: LyricsSyncPrecision.unsynced,
    );
  }

  /// Stores user-imported lyrics into memory and disk cache for this track.
  Future<void> saveCustomLyrics({
    required String trackName,
    required String artistName,
    Duration? duration,
    String? trackKey,
    LyricsSourcePreference source = LyricsSourcePreference.auto,
    required LyricsResult result,
  }) async {
    if (result.isEmpty) return;
    final key = cacheKey(
      trackName: trackName,
      artistName: artistName,
      duration: duration,
      trackKey: trackKey,
      source: source,
    );
    _cache[key] = result;
    await _diskCache.write(key, result);
  }

  Future<LyricsResult?> fetchLyrics({
    required String trackName,
    required String artistName,
    Duration? duration,
    String? trackKey,
    LyricsSourcePreference source = LyricsSourcePreference.auto,
  }) async {
    final key = cacheKey(
      trackName: trackName,
      artistName: artistName,
      duration: duration,
      trackKey: trackKey,
      source: source,
    );
    if (_cache.containsKey(key)) return _cache[key];
    if (_cache.length >= 100) _cache.remove(_cache.keys.first);
    final saved = await _diskCache.read(key);
    if (saved != null) return _cache[key] = saved;

    final cleaned = cleanTrackTitle(trackName, artistName);
    final title = cleaned.isNotEmpty ? cleaned : trackName;
    final known = duration != null && duration > Duration.zero
        ? duration
        : null;

    Future<LyricsResult> remember(LyricsResult result) async {
      final enriched = await SingerAttribution.enrich(
        result: result,
        title: title,
        rawTitle: trackName,
        artistName: artistName,
        ovhSource: _lyricsOvh,
      );
      _cache[key] = enriched;
      await _diskCache.write(key, enriched);
      return enriched;
    }

    Future<LyricsResult?> queryLyricsPlus(String sourceFilter) {
      if (_lyricsPlus == null) return Future<LyricsResult?>.value(null);
      return _lyricsPlus
          .fetch(
            title: title,
            artist: artistName,
            duration: known,
            sourceFilter: sourceFilter,
          )
          .timeout(const Duration(seconds: 9), onTimeout: () => null)
          .catchError((Object _) => null);
    }

    Future<LyricsResult?> queryBetterLyrics() {
      if (_betterLyrics == null) return Future<LyricsResult?>.value(null);
      return _betterLyrics
          .fetch(title: title, artist: artistName, duration: known)
          .timeout(const Duration(seconds: 7), onTimeout: () => null)
          .catchError((Object _) => null);
    }

    Future<NeteaseLyrics?> queryNetease() => _netease
        .fetch(title: title, artist: artistName, duration: known)
        .timeout(const Duration(seconds: 12), onTimeout: () => null)
        .catchError((Object _) => null);

    Future<LrclibLyrics?> queryLrclib() => _lrclib
        .fetch(title: title, artist: artistName, duration: known)
        .timeout(const Duration(seconds: 12), onTimeout: () => null)
        .catchError((Object _) => null);

    final (
      LyricsResult? effectivePlus,
      LyricsResult? effectiveBetter,
      NeteaseLyrics? netease,
      LrclibLyrics? lrclib,
    ) = switch (source) {
      LyricsSourcePreference.auto => await (
        queryLyricsPlus(LyricsPlusSource.defaultSources),
        queryBetterLyrics(),
        queryNetease(),
        queryLrclib(),
      ).wait,
      LyricsSourcePreference.appleMusic => await (
        queryLyricsPlus('apple'),
        queryBetterLyrics(),
        Future<NeteaseLyrics?>.value(null),
        Future<LrclibLyrics?>.value(null),
      ).wait,
      LyricsSourcePreference.musixmatch => (
        await queryLyricsPlus('musixmatch,musixmatch-word'),
        null,
        null,
        null,
      ),
      LyricsSourcePreference.spotify => (
        await queryLyricsPlus('spotify'),
        null,
        null,
        null,
      ),
      LyricsSourcePreference.netease => (null, null, await queryNetease(), null),
      LyricsSourcePreference.lrclib => (null, null, null, await queryLrclib()),
    };

    final candidates = <({LyricsResult result, bool verified})>[
      if (effectivePlus != null && effectivePlus.hasWordSync)
        (result: effectivePlus, verified: true),
      if (effectiveBetter != null && effectiveBetter.hasWordSync)
        (result: effectiveBetter, verified: false),
    ];

    final yrc = netease?.yrc;
    if (yrc != null && yrc.trim().isNotEmpty) {
      final lines = LrcParser.parseYrc(yrc);
      if (lines.isNotEmpty && !LrcParser.looksUnsynced(lines)) {
        candidates.add((
          result: LyricsResult(
            plainLyrics: lrclib?.plain ?? lines.map((l) => l.text).join('\n'),
            lines: lines,
            isRealSync: true,
            hasWordSync: true,
            sourceDurationMs: netease?.durationMs,
            sourceName: 'NetEase',
            precision: LyricsSyncPrecision.word,
          ),
          verified: true,
        ));
      }
    }

    if (effectivePlus != null &&
        effectivePlus.isRealSync &&
        !effectivePlus.hasWordSync) {
      candidates.add((result: effectivePlus, verified: true));
    }
    if (effectiveBetter != null &&
        effectiveBetter.isRealSync &&
        !effectiveBetter.hasWordSync) {
      candidates.add((result: effectiveBetter, verified: false));
    }
    final lineCandidates = <(String? text, int? dur, String source)>[
      (lrclib?.synced, lrclib?.durationMs, 'LRCLIB'),
      (netease?.lrc, netease?.durationMs, 'NetEase'),
    ];
    for (final (synced, durMs, src) in lineCandidates) {
      if (synced == null || synced.trim().isEmpty) continue;
      final lines = LrcParser.parse(synced);
      if (lines.isEmpty || LrcParser.looksUnsynced(lines)) continue;
      candidates.add((
        result: LyricsResult(
          plainLyrics: lrclib?.plain,
          lines: lines,
          isRealSync: true,
          hasWordSync: lines.every(
            (line) =>
                line.hasRealWordTimings &&
                line.backingVocals.every(
                  (backing) => backing.hasRealWordTimings,
                ),
          ),
          sourceDurationMs: durMs,
          sourceName: src,
          precision: LyricsSyncPrecision.line,
        ),
        verified: true,
      ));
    }

    final filtered = _filterByDuration(candidates, known);
    if (filtered.isNotEmpty) {
      filtered.sort(
        (a, b) => _rank(
          b.result,
          verified: b.verified,
          playingDuration: known,
        ).compareTo(
          _rank(a.result, verified: a.verified, playingDuration: known),
        ),
      );
      final best = filtered.first.result;
      return remember(
        LyricsResult(
          plainLyrics: lrclib?.plain ?? best.plainLyrics,
          lines: best.lines,
          isRealSync: best.isRealSync,
          hasWordSync: best.hasWordSync,
          sourceDurationMs: best.sourceDurationMs ?? lrclib?.durationMs,
          sourceName: best.sourceName,
          songWriters: best.songWriters,
          precision: best.precision,
        ),
      );
    }

    // 3. Unsynced plain text fallback (including plain LyricsPlus hits).
    final plain =
        effectivePlus?.plainLyrics ??
        effectiveBetter?.plainLyrics ??
        lrclib?.plain ??
        _plainFromLrc(netease?.lrc);
    if (plain != null && plain.trim().isNotEmpty) {
      return remember(
        LyricsResult(
          plainLyrics: plain,
          lines: LrcParser.synthesizeFromPlainText(
            plain,
            known ?? const Duration(minutes: 3),
          ),
          sourceName:
              effectivePlus?.sourceName ??
              effectiveBetter?.sourceName ??
              (lrclib?.plain != null ? 'LRCLIB' : 'NetEase'),
          precision: LyricsSyncPrecision.unsynced,
        ),
      );
    }

    // Not cached: a provider may simply have been unreachable this time.
    return null;
  }

  static List<({LyricsResult result, bool verified})> _filterByDuration(
    List<({LyricsResult result, bool verified})> candidates,
    Duration? playingDuration,
  ) {
    if (playingDuration == null ||
        playingDuration <= Duration.zero ||
        candidates.isEmpty) {
      return candidates;
    }
    final playSec = playingDuration.inSeconds;
    bool withinTolerance(({LyricsResult result, bool verified}) c) {
      final ms = c.result.sourceDurationMs;
      if (ms == null || ms <= 0) return true;
      return (playSec - (ms / 1000).round()).abs() <= 12;
    }

    final close = candidates.where(withinTolerance).toList();
    if (close.isNotEmpty) return close;

    // Only keep >12 s mismatches when the playing audio is longer (intro gap),
    // never when the lyrics source is significantly longer (extended remix).
    return [
      for (final c in candidates)
        if ((c.result.sourceDurationMs ?? 0) <= 0 ||
            playSec - (c.result.sourceDurationMs! / 1000).round() <= 90 &&
                playSec >= (c.result.sourceDurationMs! / 1000).round())
          c,
    ];
  }

  static int _rank(
    LyricsResult result, {
    required bool verified,
    Duration? playingDuration,
  }) {
    var score = 0;
    if (verified) score += 25;
    if (result.effectivePrecision == LyricsSyncPrecision.syllable) score += 40;
    if (result.hasWordSync) score += 30;
    if (result.songWriters.isNotEmpty) score += 10;
    if (result.lines.any((l) => l.songPart != null)) score += 10;
    if (result.lines.any((l) => l.backingVocals.isNotEmpty)) score += 5;
    if (result.sourceName == 'Apple Music') score += 5;
    if (result.sourceName == 'LRCLIB') score += 3;

    if (playingDuration != null &&
        playingDuration > Duration.zero &&
        result.sourceDurationMs != null &&
        result.sourceDurationMs! > 0) {
      final diffSec =
          (playingDuration.inSeconds - (result.sourceDurationMs! / 1000).round())
              .abs();
      if (diffSec <= 3) {
        score += 45;
      } else if (diffSec <= 7) {
        score += 20;
      } else if (diffSec <= 12) {
        score += 5;
      } else {
        score -= 60;
      }
    }
    return score;
  }

  static String? _plainFromLrc(String? lrc) {
    if (lrc == null) return null;
    final text = lrc
        .split('\n')
        .map((l) => l.replaceAll(RegExp(r'\[[^\]]*\]'), '').trim())
        .where((l) => l.isNotEmpty && !l.startsWith('{'))
        .join('\n');
    return text.isEmpty ? null : text;
  }

  void close() {
    _netease.close();
    _lrclib.close();
    _lyricsPlus?.close();
    _betterLyrics?.close();
    _lyricsOvh?.close();
  }
}
