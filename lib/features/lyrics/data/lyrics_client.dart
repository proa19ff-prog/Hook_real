import 'dart:async';

import '../domain/lrc_parser.dart';
import '../domain/lyric_line.dart';
import 'better_lyrics_source.dart';
import 'lrclib_client.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_result.dart';
import 'lyricsplus_source.dart';
import 'netease_lyrics_source.dart';

export 'lyrics_result.dart';

/// Multi-source lyrics resolver prioritizing syllable- and word-accurate timing:
/// 1. Syllable / Word sync: LyricsPlus (Apple Music / Musixmatch), BetterLyrics
///    (Apple Music TTML), NetEase YRC.
/// 2. Line sync: LRCLIB, LyricsPlus line fallback, NetEase LRC.
/// 3. Plain text fallback.
///
/// Providers are queried in parallel; unreachable sources fail gracefully.
class LyricsClient {
  final NeteaseLyricsSource _netease;
  final LrclibSource _lrclib;
  final LyricsPlusSource? _lyricsPlus;
  final BetterLyricsSource? _betterLyrics;
  final Map<String, LyricsResult?> _cache = {};
  final LyricsDiskCache _diskCache;

  /// When [netease] or [lrclib] fixtures are injected (such as in unit tests),
  /// extra live network sources remain disabled unless explicitly passed.
  LyricsClient({
    NeteaseLyricsSource? netease,
    LrclibSource? lrclib,
    LyricsPlusSource? lyricsPlus,
    BetterLyricsSource? betterLyrics,
    LyricsDiskCache? diskCache,
  }) : _netease = netease ?? NeteaseLyricsSource(),
       _lrclib = lrclib ?? LrclibSource(),
       _lyricsPlus =
           lyricsPlus ??
           (netease == null && lrclib == null ? LyricsPlusSource() : null),
       _betterLyrics =
           betterLyrics ??
           (netease == null && lrclib == null ? BetterLyricsSource() : null),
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

  Future<LyricsResult?> fetchLyrics({
    required String trackName,
    required String artistName,
    Duration? duration,
    String? trackKey,
  }) async {
    final metadataKey =
        '${trackName.trim().toLowerCase()}::${artistName.trim().toLowerCase()}::${duration?.inMilliseconds ?? 0}';
    final key = trackKey == null ? metadataKey : '$trackKey::$metadataKey';
    if (_cache.containsKey(key)) return _cache[key];
    if (_cache.length >= 100) _cache.remove(_cache.keys.first);
    final saved = await _diskCache.read(key);
    if (saved != null) return _cache[key] = saved;

    Future<LyricsResult> remember(LyricsResult result) async {
      _cache[key] = result;
      await _diskCache.write(key, result);
      return result;
    }

    final cleaned = cleanTrackTitle(trackName, artistName);
    final title = cleaned.isNotEmpty ? cleaned : trackName;
    final known = duration != null && duration > Duration.zero
        ? duration
        : null;

    final lyricsPlusFuture = _lyricsPlus == null
        ? Future<LyricsResult?>.value(null)
        : _lyricsPlus
              .fetch(title: title, artist: artistName, duration: known)
              .timeout(const Duration(seconds: 9), onTimeout: () => null)
              .catchError((Object _) => null);

    final betterLyricsFuture = _betterLyrics == null
        ? Future<LyricsResult?>.value(null)
        : _betterLyrics
              .fetch(title: title, artist: artistName, duration: known)
              .timeout(const Duration(seconds: 7), onTimeout: () => null)
              .catchError((Object _) => null);

    final neteaseFuture = _netease
        .fetch(title: title, artist: artistName, duration: known)
        .timeout(const Duration(seconds: 12), onTimeout: () => null)
        .catchError((Object _) => null);

    final lrclibFuture = _lrclib
        .fetch(title: title, artist: artistName, duration: known)
        .timeout(const Duration(seconds: 12), onTimeout: () => null)
        .catchError((Object _) => null);

    final (lyricsPlus, betterLyrics, netease, lrclib) = await (
      lyricsPlusFuture,
      betterLyricsFuture,
      neteaseFuture,
      lrclibFuture,
    ).wait;

    // 1. Prefer rich syllable/word-synced sources (Apple Music / Musixmatch /
    // BetterLyrics TTML / NetEase YRC).
    final wordCandidates = <LyricsResult>[
      if (betterLyrics != null && betterLyrics.hasWordSync) betterLyrics,
      if (lyricsPlus != null && lyricsPlus.hasWordSync) lyricsPlus,
    ];

    final yrc = netease?.yrc;
    if (yrc != null && yrc.trim().isNotEmpty) {
      final lines = LrcParser.parseYrc(yrc);
      if (lines.isNotEmpty && !LrcParser.looksUnsynced(lines)) {
        wordCandidates.add(
          LyricsResult(
            plainLyrics: lrclib?.plain ?? lines.map((l) => l.text).join('\n'),
            lines: lines,
            isRealSync: true,
            hasWordSync: true,
            sourceDurationMs: netease?.durationMs,
            sourceName: 'NetEase',
            precision: LyricsSyncPrecision.word,
          ),
        );
      }
    }

    if (wordCandidates.isNotEmpty) {
      wordCandidates.sort((a, b) => _rank(b).compareTo(_rank(a)));
      final best = wordCandidates.first;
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

    // 2. Line-synced fallback (LRCLIB, LyricsPlus line-sync, NetEase LRC).
    final lineCandidates = <(String? text, int? dur, String source)>[
      (lrclib?.synced, lrclib?.durationMs, 'LRCLIB'),
      (netease?.lrc, netease?.durationMs, 'NetEase'),
    ];
    for (final (synced, durMs, source) in lineCandidates) {
      if (synced == null || synced.trim().isEmpty) continue;
      final lines = LrcParser.parse(synced);
      if (lines.isEmpty || LrcParser.looksUnsynced(lines)) continue;
      return remember(
        LyricsResult(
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
          sourceName: source,
          precision: LyricsSyncPrecision.line,
        ),
      );
    }

    if (lyricsPlus != null && lyricsPlus.isRealSync) {
      return remember(lyricsPlus);
    }

    // 3. Unsynced plain text fallback.
    final plain = lrclib?.plain ?? _plainFromLrc(netease?.lrc);
    if (plain != null && plain.trim().isNotEmpty) {
      return remember(
        LyricsResult(
          plainLyrics: plain,
          lines: LrcParser.synthesizeFromPlainText(
            plain,
            known ?? const Duration(minutes: 3),
          ),
          sourceName: lrclib?.plain != null ? 'LRCLIB' : 'NetEase',
          precision: LyricsSyncPrecision.unsynced,
        ),
      );
    }

    // Not cached: a provider may simply have been unreachable this time.
    return null;
  }

  static int _rank(LyricsResult result) {
    var score = 0;
    if (result.effectivePrecision == LyricsSyncPrecision.syllable) score += 40;
    if (result.hasWordSync) score += 30;
    if (result.songWriters.isNotEmpty) score += 10;
    if (result.lines.any((l) => l.songPart != null)) score += 10;
    if (result.lines.any((l) => l.backingVocals.isNotEmpty)) score += 5;
    if (result.sourceName == 'Apple Music') score += 5;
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
  }
}
