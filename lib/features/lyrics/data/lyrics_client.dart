import 'dart:async';
import 'dart:convert';

import '../domain/lrc_parser.dart';
import '../domain/lyric_line.dart';
import '../domain/ttml_parser.dart';
import 'better_lyrics_source.dart';
import 'community_lyrics_sources.dart';
import 'lrclib_client.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_result.dart';
import 'lyricsplus_source.dart';
import 'netease_lyrics_source.dart';
import 'singer_attribution.dart';

export 'lyrics_result.dart';

/// Latency budget for automatic lyrics resolution.
///
/// A result is returned once its sync tier is decided — every provider that
/// could beat it has settled, or a short grace window expired — while slower
/// providers keep running and upgrade the cache afterwards.
class LyricsTimeouts {
  const LyricsTimeouts({
    this.lyricsPlus = const Duration(seconds: 9),
    this.betterLyrics = const Duration(seconds: 7),
    this.netease = const Duration(seconds: 12),
    this.lrclib = const Duration(seconds: 12),
    this.qqMusic = const Duration(seconds: 9),
    this.kugou = const Duration(seconds: 12),
    this.genius = const Duration(seconds: 9),
    this.wordSyncGrace = const Duration(milliseconds: 600),
    this.lineSyncGrace = const Duration(milliseconds: 1200),
    this.plainTextGrace = const Duration(milliseconds: 2500),
    this.totalBudget = const Duration(seconds: 6),
    this.providerCooldown = const Duration(minutes: 2),
  });

  final Duration lyricsPlus;
  final Duration betterLyrics;
  final Duration netease;
  final Duration lrclib;
  final Duration qqMusic;
  final Duration kugou;
  final Duration genius;

  /// How long a word-synced hit waits for the remaining word-tier providers
  /// (LyricsPlus, BetterLyrics, NetEase YRC) before it is shown.
  final Duration wordSyncGrace;

  /// How long a line-synced hit waits for a word-synced provider to land.
  final Duration lineSyncGrace;

  /// How long a plain-text fallback waits for any synced provider.
  final Duration plainTextGrace;

  /// Hard cap on the automatic pick when nothing usable has arrived yet.
  final Duration totalBudget;

  /// How long a provider that timed out or errored is skipped.
  final Duration providerCooldown;
}

/// Multi-source lyrics resolver prioritizing syllable- and word-accurate timing:
/// 1. Syllable / Word sync: LyricsPlus (Apple Music / Musixmatch), NetEase YRC,
///    BetterLyrics (Apple Music TTML).
/// 2. Line sync: LRCLIB, QQ Music, Kugou, LyricsPlus line fallback, NetEase LRC.
/// 3. Plain text fallback: Genius, Lyrics+, LRCLIB, catalog LRC text.
///
/// Providers are queried in parallel; unreachable sources fail gracefully.
class LyricsClient {
  final NeteaseLyricsSource _netease;
  final LrclibSource _lrclib;
  final LyricsPlusSource? _lyricsPlus;
  final BetterLyricsSource? _betterLyrics;
  final LyricsOvhSource? _lyricsOvh;
  final QqMusicLyricsSource? _qqMusic;
  final KugouLyricsSource? _kugou;
  final GeniusLyricsSource? _genius;
  final Map<String, LyricsResult?> _cache = {};
  final Map<String, Future<LyricsResult?>> _inFlight = {};
  final Map<String, DateTime> _coolUntil = {};
  final Map<String, int> _cacheRevision = {};
  final LyricsDiskCache _diskCache;
  final LyricsTimeouts _timeouts;
  Future<void> _writeQueue = Future<void>.value();
  int _revisionCounter = 0;
  bool _closed = false;

  /// When [netease] or [lrclib] fixtures are injected (such as in unit tests),
  /// extra live network sources remain disabled unless explicitly passed.
  LyricsClient({
    NeteaseLyricsSource? netease,
    LrclibSource? lrclib,
    LyricsPlusSource? lyricsPlus,
    BetterLyricsSource? betterLyrics,
    LyricsOvhSource? lyricsOvh,
    QqMusicLyricsSource? qqMusic,
    KugouLyricsSource? kugou,
    GeniusLyricsSource? genius,
    LyricsDiskCache? diskCache,
    LyricsTimeouts? timeouts,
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
       _qqMusic =
           qqMusic ??
           (netease == null && lrclib == null ? QqMusicLyricsSource() : null),
       _kugou =
           kugou ??
           (netease == null && lrclib == null ? KugouLyricsSource() : null),
       _genius =
           genius ??
           (netease == null && lrclib == null ? GeniusLyricsSource() : null),
       _diskCache = diskCache ?? LyricsDiskCache(),
       _timeouts = timeouts ?? const LyricsTimeouts();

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
    _cacheRevision[key] = ++_revisionCounter;
    await _enqueueWrite(key, result);
  }

  Future<LyricsResult?> fetchLyrics({
    required String trackName,
    required String artistName,
    Duration? duration,
    String? trackKey,
    LyricsSourcePreference source = LyricsSourcePreference.auto,
  }) {
    final key = cacheKey(
      trackName: trackName,
      artistName: artistName,
      duration: duration,
      trackKey: trackKey,
      source: source,
    );
    if (_cache.containsKey(key)) return Future.value(_cache[key]);
    final running = _inFlight[key];
    if (running != null) return running;
    final future = _resolve(
      key: key,
      trackName: trackName,
      artistName: artistName,
      duration: duration,
      source: source,
    ).whenComplete(() {
      // Block body so the callback returns void: returning the removed future
      // would make whenComplete wait on itself forever.
      _inFlight.remove(key);
    });
    _inFlight[key] = future;
    return future;
  }

  Future<LyricsResult?> _resolve({
    required String key,
    required String trackName,
    required String artistName,
    required Duration? duration,
    required LyricsSourcePreference source,
  }) async {
    if (_cache.containsKey(key)) return _cache[key];
    if (_cache.length >= 100) {
      final oldest = _cache.keys.first;
      _cache.remove(oldest);
      _cacheRevision.remove(oldest);
    }
    final saved = await _diskCache.read(key);
    if (saved != null) return _cache[key] = saved;
    if (_cache.containsKey(key)) return _cache[key];

    final cleaned = cleanTrackTitle(trackName, artistName);
    final title = cleaned.isNotEmpty ? cleaned : trackName;
    final known = duration != null && duration > Duration.zero ? duration : null;

    Future<LyricsResult> remember(LyricsResult result) => _remember(
      key: key,
      result: result,
      title: title,
      rawTitle: trackName,
      artistName: artistName,
    );

    Future<LyricsResult?> queryLyricsPlus(String sourceFilter) {
      final source = _lyricsPlus;
      if (source == null) return Future<LyricsResult?>.value(null);
      return _querySource(
        'lyricsPlus',
        () => source.fetch(
          title: title,
          artist: artistName,
          duration: known,
          sourceFilter: sourceFilter,
        ),
        _timeouts.lyricsPlus,
      );
    }

    Future<LyricsResult?> queryBetterLyrics() {
      final source = _betterLyrics;
      if (source == null) return Future<LyricsResult?>.value(null);
      return _querySource(
        'betterLyrics',
        () => source.fetch(title: title, artist: artistName, duration: known),
        _timeouts.betterLyrics,
      );
    }

    Future<NeteaseLyrics?> queryNetease() => _querySource(
      'netease',
      () => _netease.fetch(title: title, artist: artistName, duration: known),
      _timeouts.netease,
    );

    Future<LrclibLyrics?> queryLrclib() => _querySource(
      'lrclib',
      () => _lrclib.fetch(title: title, artist: artistName, duration: known),
      _timeouts.lrclib,
    );

    Future<CommunityLyrics?> queryQq() {
      final source = _qqMusic;
      if (source == null) return Future<CommunityLyrics?>.value(null);
      return _querySource(
        'qq',
        () => source.fetch(title: title, artist: artistName, duration: known),
        _timeouts.qqMusic,
      );
    }

    Future<CommunityLyrics?> queryKugou() {
      final source = _kugou;
      if (source == null) return Future<CommunityLyrics?>.value(null);
      return _querySource(
        'kugou',
        () => source.fetch(title: title, artist: artistName, duration: known),
        _timeouts.kugou,
      );
    }

    Future<CommunityLyrics?> queryGenius() {
      final source = _genius;
      if (source == null) return Future<CommunityLyrics?>.value(null);
      return _querySource(
        'genius',
        () => source.fetch(title: title, artist: artistName, duration: known),
        _timeouts.genius,
      );
    }

    if (source == LyricsSourcePreference.auto) {
      return _resolveAuto(
        known: known,
        remember: remember,
        queryLyricsPlus: queryLyricsPlus,
        queryBetterLyrics: queryBetterLyrics,
        queryNetease: queryNetease,
        queryLrclib: queryLrclib,
        queryQq: queryQq,
        queryKugou: queryKugou,
        queryGenius: queryGenius,
      );
    }

    final results = _SourceResults();
    switch (source) {
      case LyricsSourcePreference.auto:
        break;
      case LyricsSourcePreference.appleMusic:
        final plusFuture = queryLyricsPlus('apple');
        final betterFuture = queryBetterLyrics();
        results.plus = await plusFuture;
        results.better = await betterFuture;
      case LyricsSourcePreference.musixmatch:
        results.plus = await queryLyricsPlus('musixmatch,musixmatch-word');
      case LyricsSourcePreference.spotify:
        results.plus = await queryLyricsPlus('spotify');
      case LyricsSourcePreference.netease:
        results.netease = await queryNetease();
      case LyricsSourcePreference.lrclib:
        results.lrclib = await queryLrclib();
      case LyricsSourcePreference.qqMusic:
        results.qq = await queryQq();
      case LyricsSourcePreference.kugou:
        results.kugou = await queryKugou();
      case LyricsSourcePreference.genius:
        results.genius = await queryGenius();
    }
    final best = _pickBest(results, known);
    if (best == null) return null;
    return remember(best.result);
  }

  Future<T?> _querySource<T>(
    String id,
    Future<T?> Function() run,
    Duration timeout,
  ) async {
    final coolingUntil = _coolUntil[id];
    if (coolingUntil != null) {
      if (DateTime.now().isBefore(coolingUntil)) return null;
      _coolUntil.remove(id);
    }
    try {
      return await run().timeout(timeout);
    } on TimeoutException {
      _coolDown(id);
      return null;
    } catch (_) {
      _coolDown(id);
      return null;
    }
  }

  void _coolDown(String id) {
    final cooldown = _timeouts.providerCooldown;
    if (cooldown > Duration.zero) {
      _coolUntil[id] = DateTime.now().add(cooldown);
    }
  }

  static const _wordTierIds = {'lyricsPlus', 'betterLyrics', 'netease'};
  static const _lineTierIds = {
    'lyricsPlus',
    'betterLyrics',
    'netease',
    'lrclib',
    'qq',
    'kugou',
  };

  Future<LyricsResult?> _resolveAuto({
    required Duration? known,
    required Future<LyricsResult> Function(LyricsResult) remember,
    required Future<LyricsResult?> Function(String) queryLyricsPlus,
    required Future<LyricsResult?> Function() queryBetterLyrics,
    required Future<NeteaseLyrics?> Function() queryNetease,
    required Future<LrclibLyrics?> Function() queryLrclib,
    required Future<CommunityLyrics?> Function() queryQq,
    required Future<CommunityLyrics?> Function() queryKugou,
    required Future<CommunityLyrics?> Function() queryGenius,
  }) {
    final results = _SourceResults();
    final pending = <String>{};
    final completer = Completer<LyricsResult?>();
    final startedAt = DateTime.now();
    final firstReached = <_LyricsTier, DateTime>{};
    Timer? wake;
    var finalized = false;
    int? baselineRank;

    void recordReached(_LyricsTier tier, DateTime now) {
      if (tier == _LyricsTier.none) return;
      firstReached.putIfAbsent(_LyricsTier.plain, () => now);
      if (tier.index >= _LyricsTier.lineSync.index) {
        firstReached.putIfAbsent(_LyricsTier.lineSync, () => now);
      }
      if (tier == _LyricsTier.wordSync) {
        firstReached.putIfAbsent(_LyricsTier.wordSync, () => now);
      }
    }

    void upgradeInBackground() {
      if (_closed) return;
      final candidate = _pickBest(results, known);
      if (candidate == null) return;
      if (baselineRank != null && candidate.rank <= baselineRank!) return;
      baselineRank = candidate.rank;
      unawaited(
        remember(candidate.result).then<void>(
          (_) {},
          onError: (Object _) {},
        ),
      );
    }

    void finalize() {
      if (finalized) return;
      finalized = true;
      wake?.cancel();
      wake = null;
      final best = _pickBest(results, known);
      if (best == null) {
        completer.complete(null);
        return;
      }
      baselineRank = best.rank;
      remember(best.result).then(
        (saved) {
          if (!completer.isCompleted) completer.complete(saved);
        },
        onError: (Object _) {
          if (!completer.isCompleted) completer.complete(best.result);
        },
      );
    }

    void evaluate() {
      if (finalized) return;
      if (_closed) {
        wake?.cancel();
        wake = null;
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final now = DateTime.now();
      final tier = _tierOf(_pickBest(results, known)?.result);
      recordReached(tier, now);
      wake?.cancel();
      wake = null;
      final wakeAt = _autoWakeAt(
        tier: tier,
        pending: pending,
        startedAt: startedAt,
        firstReached: firstReached,
        now: now,
      );
      if (wakeAt == null) {
        // Defer to the next event-loop turn so providers answering in the
        // same turn (bursts of HTTP responses, stubs) are still included.
        wake = Timer(Duration.zero, () {
          wake = null;
          if (finalized || _closed) return;
          final now2 = DateTime.now();
          final tier2 = _tierOf(_pickBest(results, known)?.result);
          recordReached(tier2, now2);
          final again = _autoWakeAt(
            tier: tier2,
            pending: pending,
            startedAt: startedAt,
            firstReached: firstReached,
            now: now2,
          );
          if (again == null) {
            finalize();
          } else {
            evaluate();
          }
        });
        return;
      }
      final delay = wakeAt.difference(now);
      wake = Timer(delay.isNegative ? Duration.zero : delay, () {
        wake = null;
        evaluate();
      });
    }

    void onSettled() {
      if (_closed) return;
      if (finalized) {
        upgradeInBackground();
        return;
      }
      evaluate();
    }

    void track<T>(
      String id,
      Future<T?> future,
      void Function(T? value) store,
    ) {
      pending.add(id);
      future.then((value) {
        store(value);
        pending.remove(id);
        onSettled();
      });
    }

    track<LyricsResult>(
      'lyricsPlus',
      queryLyricsPlus(LyricsPlusSource.defaultSources),
      (v) => results.plus = v,
    );
    track<LyricsResult>(
      'betterLyrics',
      queryBetterLyrics(),
      (v) => results.better = v,
    );
    track<NeteaseLyrics>('netease', queryNetease(), (v) => results.netease = v);
    track<LrclibLyrics>('lrclib', queryLrclib(), (v) => results.lrclib = v);
    track<CommunityLyrics>('qq', queryQq(), (v) => results.qq = v);
    track<CommunityLyrics>('kugou', queryKugou(), (v) => results.kugou = v);
    track<CommunityLyrics>('genius', queryGenius(), (v) => results.genius = v);
    return completer.future;
  }

  DateTime? _autoWakeAt({
    required _LyricsTier tier,
    required Set<String> pending,
    required DateTime startedAt,
    required Map<_LyricsTier, DateTime> firstReached,
    required DateTime now,
  }) {
    final budgetEnd = startedAt.add(_timeouts.totalBudget);
    DateTime capped(DateTime at) => at.isAfter(budgetEnd) ? budgetEnd : at;
    bool past(DateTime? at, Duration grace) =>
        at != null && !now.isBefore(capped(at.add(grace)));

    switch (tier) {
      case _LyricsTier.none:
        if (pending.isEmpty || !now.isBefore(budgetEnd)) return null;
        return budgetEnd;
      case _LyricsTier.plain:
        final first = firstReached[_LyricsTier.plain];
        if (pending.isEmpty || first == null ||
            past(first, _timeouts.plainTextGrace)) {
          return null;
        }
        return capped(first.add(_timeouts.plainTextGrace));
      case _LyricsTier.lineSync:
        final first = firstReached[_LyricsTier.lineSync];
        if (!pending.any(_lineTierIds.contains) || first == null ||
            past(first, _timeouts.lineSyncGrace)) {
          return null;
        }
        return capped(first.add(_timeouts.lineSyncGrace));
      case _LyricsTier.wordSync:
        final first = firstReached[_LyricsTier.wordSync];
        if (!pending.any(_wordTierIds.contains) || first == null ||
            past(first, _timeouts.wordSyncGrace)) {
          return null;
        }
        return capped(first.add(_timeouts.wordSyncGrace));
    }
  }

  static _LyricsTier _tierOf(LyricsResult? result) {
    if (result == null) return _LyricsTier.none;
    if (!result.isRealSync) return _LyricsTier.plain;
    if (result.hasWordSync) return _LyricsTier.wordSync;
    return _LyricsTier.lineSync;
  }

  ({LyricsResult result, int rank})? _pickBest(
    _SourceResults r,
    Duration? known,
  ) {
    final effectivePlus = r.plus;
    final effectiveBetter = r.better;
    final netease = r.netease;
    final lrclib = r.lrclib;
    final qq = r.qq;
    final kugou = r.kugou;
    final genius = r.genius;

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
      (qq?.synced, qq?.durationMs, 'QQ Music'),
      (kugou?.synced, kugou?.durationMs, 'Kugou'),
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
      int rankOf(({LyricsResult result, bool verified}) c) =>
          _rank(c.result, verified: c.verified, playingDuration: known);
      filtered.sort((a, b) => rankOf(b).compareTo(rankOf(a)));
      final best = filtered.first;
      return (
        result: LyricsResult(
          plainLyrics: lrclib?.plain ?? best.result.plainLyrics,
          lines: best.result.lines,
          isRealSync: best.result.isRealSync,
          hasWordSync: best.result.hasWordSync,
          sourceDurationMs: best.result.sourceDurationMs ?? lrclib?.durationMs,
          sourceName: best.result.sourceName,
          songWriters: best.result.songWriters,
          precision: best.result.precision,
        ),
        rank: rankOf(best),
      );
    }

    // 3. Unsynced plain text fallback (including plain LyricsPlus/Genius hits).
    final plainCandidates = <(String?, String)>[
      (
        effectivePlus?.plainLyrics,
        effectivePlus?.sourceName ?? 'Lyrics+',
      ),
      (
        effectiveBetter?.plainLyrics,
        effectiveBetter?.sourceName ?? 'Apple Music',
      ),
      (lrclib?.plain, 'LRCLIB'),
      (genius?.plain, 'Genius'),
      (_plainFromLrc(qq?.synced), 'QQ Music'),
      (_plainFromLrc(kugou?.synced), 'Kugou'),
      (_plainFromLrc(netease?.lrc), 'NetEase'),
    ];
    for (final (candidate, sourceLabel) in plainCandidates) {
      if (candidate == null || candidate.trim().isEmpty) continue;
      return (
        result: LyricsResult(
          plainLyrics: candidate,
          lines: LrcParser.synthesizeFromPlainText(
            candidate,
            known ?? const Duration(minutes: 3),
          ),
          sourceName: sourceLabel,
          precision: LyricsSyncPrecision.unsynced,
        ),
        rank: 0,
      );
    }
    return null;
  }

  Future<LyricsResult> _remember({
    required String key,
    required LyricsResult result,
    required String title,
    required String rawTitle,
    required String artistName,
  }) async {
    // Only local attribution runs before returning; the slow lyrics.ovh
    // lookup continues in the background and upgrades the cached copy.
    final enriched = await SingerAttribution.enrich(
      result: result,
      title: title,
      rawTitle: rawTitle,
      artistName: artistName,
    );
    _cache[key] = enriched;
    final revision = ++_revisionCounter;
    _cacheRevision[key] = revision;
    _scheduleExternalEnrichment(
      key: key,
      revision: revision,
      base: enriched,
      title: title,
      rawTitle: rawTitle,
      artistName: artistName,
    );
    await _enqueueWrite(key, enriched);
    return enriched;
  }

  Future<void> _enqueueWrite(String key, LyricsResult result) {
    final next = _writeQueue.then((_) => _diskCache.write(key, result));
    _writeQueue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  void _scheduleExternalEnrichment({
    required String key,
    required int revision,
    required LyricsResult base,
    required String title,
    required String rawTitle,
    required String artistName,
  }) {
    final ovh = _lyricsOvh;
    if (ovh == null) return;
    unawaited(() async {
      try {
        final enriched = await SingerAttribution.enrich(
          result: base,
          title: title,
          rawTitle: rawTitle,
          artistName: artistName,
          ovhSource: ovh,
        );
        if (_closed || _cacheRevision[key] != revision) return;
        if (jsonEncode(enriched.toJson()) == jsonEncode(base.toJson())) return;
        _cache[key] = enriched;
        _cacheRevision[key] = ++_revisionCounter;
        await _enqueueWrite(key, enriched);
      } catch (_) {
        // Attribution is best-effort.
      }
    }());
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
    _closed = true;
    _netease.close();
    _lrclib.close();
    _lyricsPlus?.close();
    _betterLyrics?.close();
    _lyricsOvh?.close();
    _qqMusic?.close();
    _kugou?.close();
    _genius?.close();
  }
}

enum _LyricsTier { none, plain, lineSync, wordSync }

class _SourceResults {
  LyricsResult? plus;
  LyricsResult? better;
  NeteaseLyrics? netease;
  LrclibLyrics? lrclib;
  CommunityLyrics? qq;
  CommunityLyrics? kugou;
  CommunityLyrics? genius;
}
