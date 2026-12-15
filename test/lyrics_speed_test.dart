import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/lyrics/data/better_lyrics_source.dart';
import 'package:hook/features/lyrics/data/community_lyrics_sources.dart';
import 'package:hook/features/lyrics/data/lrclib_client.dart';
import 'package:hook/features/lyrics/data/lyrics_client.dart';
import 'package:hook/features/lyrics/data/lyrics_disk_cache.dart';
import 'package:hook/features/lyrics/data/lyricsplus_source.dart';
import 'package:hook/features/lyrics/data/netease_lyrics_source.dart';
import 'package:hook/features/lyrics/data/singer_attribution.dart';
import 'package:hook/features/lyrics/domain/lyric_line.dart';
import 'package:hook/features/lyrics/presentation/lyrics_preferences_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryDiskCache extends LyricsDiskCache {
  final Map<String, LyricsResult> store = {};

  @override
  Future<LyricsResult?> read(String key) async => store[key];

  @override
  Future<void> write(String key, LyricsResult result) async {
    if (!result.isEmpty) store[key] = result;
  }
}

class _StubPlus extends LyricsPlusSource {
  _StubPlus(this.onFetch);
  final Future<LyricsResult?> Function() onFetch;
  int calls = 0;

  @override
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
    String sourceFilter = LyricsPlusSource.defaultSources,
  }) {
    calls++;
    return onFetch();
  }
}

class _StubBetter extends BetterLyricsSource {
  _StubBetter(this.onFetch);
  final Future<LyricsResult?> Function() onFetch;
  int calls = 0;

  @override
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) {
    calls++;
    return onFetch();
  }
}

class _StubNetease extends NeteaseLyricsSource {
  _StubNetease(this.onFetch);
  final Future<NeteaseLyrics?> Function() onFetch;
  int calls = 0;

  @override
  Future<NeteaseLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) {
    calls++;
    return onFetch();
  }
}

class _StubLrclib extends LrclibSource {
  _StubLrclib(this.onFetch);
  final Future<LrclibLyrics?> Function() onFetch;
  int calls = 0;

  @override
  Future<LrclibLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) {
    calls++;
    return onFetch();
  }
}

class _StubKugou extends KugouLyricsSource {
  _StubKugou(this.onFetch);
  final Future<CommunityLyrics?> Function() onFetch;
  int calls = 0;

  @override
  Future<CommunityLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) {
    calls++;
    return onFetch();
  }
}

class _StubOvh extends LyricsOvhSource {
  _StubOvh(this.onFetch);
  final Future<String?> Function() onFetch;
  int calls = 0;

  @override
  Future<String?> fetch({required String artist, required String title}) {
    calls++;
    return onFetch();
  }
}

class _FakeAudioService extends Fake implements AudioPlayerService {
  final _track = StreamController<MediaTrack?>.broadcast();
  final _resolved = StreamController<Duration?>.broadcast();
  MediaTrack? current;
  Duration? resolved;

  void emitResolvedDuration(Duration duration) {
    resolved = duration;
    _resolved.add(duration);
  }

  void emitTrack(MediaTrack track) {
    current = track;
    _track.add(track);
  }

  @override
  MediaTrack? get currentTrack => current;

  @override
  Duration? get resolvedDuration => resolved;

  @override
  Stream<MediaTrack?> get currentTrackStream => _track.stream;

  @override
  Stream<Duration?> get resolvedDurationStream => _resolved.stream;

  @override
  List<MediaTrack> get trackQueue => current == null ? const [] : [current!];

  @override
  Future<void> dispose() async {
    await _track.close();
    await _resolved.close();
  }
}

const _fastTimings = LyricsTimeouts(
  wordSyncGrace: Duration(milliseconds: 60),
  lineSyncGrace: Duration(milliseconds: 60),
  plainTextGrace: Duration(milliseconds: 80),
  totalBudget: Duration(seconds: 2),
  providerCooldown: Duration(seconds: 5),
);

const _appleWord = LyricsResult(
  plainLyrics: 'Hello there\nWorld now',
  isRealSync: true,
  hasWordSync: true,
  sourceDurationMs: 180000,
  sourceName: 'Apple Music',
  precision: LyricsSyncPrecision.syllable,
  lines: [
    LyricLine(
      startTime: Duration(seconds: 1),
      endTime: Duration(seconds: 4),
      text: 'Hello there',
      hasRealWordTimings: true,
      words: [
        LyricWord(
          text: 'Hello ',
          startTime: Duration(seconds: 1),
          endTime: Duration(milliseconds: 2500),
        ),
        LyricWord(
          text: 'there',
          startTime: Duration(milliseconds: 2500),
          endTime: Duration(seconds: 4),
        ),
      ],
    ),
    LyricLine(
      startTime: Duration(seconds: 5),
      endTime: Duration(seconds: 8),
      text: 'World now',
      hasRealWordTimings: true,
      words: [
        LyricWord(
          text: 'World ',
          startTime: Duration(seconds: 5),
          endTime: Duration(milliseconds: 6500),
        ),
        LyricWord(
          text: 'now',
          startTime: Duration(milliseconds: 6500),
          endTime: Duration(seconds: 8),
        ),
      ],
    ),
  ],
);

void main() {
  test('auto mode returns word-synced lyrics before a slow provider settles',
      () async {
    final slowNetease = _StubNetease(() async {
      await Future<void>.delayed(const Duration(milliseconds: 800));
      return null;
    });
    final client = LyricsClient(
      lyricsPlus: _StubPlus(() async => _appleWord),
      betterLyrics: _StubBetter(() async => null),
      netease: slowNetease,
      lrclib: _StubLrclib(() async => null),
      diskCache: _MemoryDiskCache(),
      timeouts: _fastTimings,
    );
    addTearDown(client.close);

    final watch = Stopwatch()..start();
    final result = await client.fetchLyrics(
      trackName: 'Song',
      artistName: 'Artist',
      duration: const Duration(seconds: 180),
      trackKey: 'yt:early',
    );
    expect(watch.elapsedMilliseconds, lessThan(500));
    expect(result!.sourceName, 'Apple Music');
    expect(result.hasWordSync, isTrue);
    expect(slowNetease.calls, 1);
  });

  test('a late word-synced result upgrades the cache in the background',
      () async {
    final disk = _MemoryDiskCache();
    final plus = _StubPlus(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      return _appleWord;
    });
    final lrclib = _StubLrclib(
      () async => const LrclibLyrics(
        synced: '[00:01.00]Hello there\n[00:05.00]World now',
        plain: 'Hello there\nWorld now',
        durationMs: 180000,
      ),
    );
    final client = LyricsClient(
      lyricsPlus: plus,
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: lrclib,
      diskCache: disk,
      timeouts: _fastTimings,
    );
    addTearDown(client.close);

    const duration = Duration(seconds: 180);
    final watch = Stopwatch()..start();
    final first = await client.fetchLyrics(
      trackName: 'Song',
      artistName: 'Artist',
      duration: duration,
      trackKey: 'yt:upgrade',
    );
    expect(watch.elapsedMilliseconds, lessThan(200));
    expect(first!.sourceName, 'LRCLIB');
    expect(first.hasWordSync, isFalse);

    await Future<void>.delayed(const Duration(milliseconds: 450));
    expect(plus.calls, 1);
    expect(lrclib.calls, 1);

    final second = await client.fetchLyrics(
      trackName: 'Song',
      artistName: 'Artist',
      duration: duration,
      trackKey: 'yt:upgrade',
    );
    expect(second!.sourceName, 'Apple Music');
    expect(second.hasWordSync, isTrue);
    expect(plus.calls, 1);
    final key = LyricsClient.cacheKey(
      trackName: 'Song',
      artistName: 'Artist',
      duration: duration,
      trackKey: 'yt:upgrade',
    );
    expect(disk.store[key]!.sourceName, 'Apple Music');
  });

  test('a failing provider is skipped during its cooldown', () async {
    final kugou = _StubKugou(() async => throw StateError('kugou down'));
    final plus = _StubPlus(() async => _appleWord);
    final client = LyricsClient(
      lyricsPlus: plus,
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      kugou: kugou,
      diskCache: _MemoryDiskCache(),
      timeouts: const LyricsTimeouts(
        wordSyncGrace: Duration(milliseconds: 40),
        lineSyncGrace: Duration(milliseconds: 40),
        totalBudget: Duration(seconds: 2),
        providerCooldown: Duration(milliseconds: 120),
      ),
    );
    addTearDown(client.close);

    await client.fetchLyrics(
      trackName: 'First',
      artistName: 'Artist',
      trackKey: 'yt:cool-1',
    );
    expect(kugou.calls, 1);

    await client.fetchLyrics(
      trackName: 'Second',
      artistName: 'Artist',
      trackKey: 'yt:cool-2',
    );
    expect(kugou.calls, 1);
    expect(plus.calls, 2);

    await Future<void>.delayed(const Duration(milliseconds: 180));
    await client.fetchLyrics(
      trackName: 'Third',
      artistName: 'Artist',
      trackKey: 'yt:cool-3',
    );
    expect(kugou.calls, 2);
  });

  test('a hanging provider times out and is cooled down', () async {
    final kugou = _StubKugou(() => Completer<CommunityLyrics?>().future);
    final client = LyricsClient(
      lyricsPlus: _StubPlus(() async => _appleWord),
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      kugou: kugou,
      diskCache: _MemoryDiskCache(),
      timeouts: const LyricsTimeouts(
        kugou: Duration(milliseconds: 80),
        wordSyncGrace: Duration(milliseconds: 40),
        lineSyncGrace: Duration(milliseconds: 40),
        totalBudget: Duration(seconds: 2),
        providerCooldown: Duration(seconds: 5),
      ),
    );
    addTearDown(client.close);

    final first = await client.fetchLyrics(
      trackName: 'First',
      artistName: 'Artist',
      trackKey: 'yt:hang-1',
    );
    expect(first!.sourceName, 'Apple Music');
    await Future<void>.delayed(const Duration(milliseconds: 160));
    expect(kugou.calls, 1);

    await client.fetchLyrics(
      trackName: 'Second',
      artistName: 'Artist',
      trackKey: 'yt:hang-2',
    );
    expect(kugou.calls, 1);
  });

  test('slow lyrics.ovh attribution no longer blocks the returned lyrics',
      () async {
    final ovh = _StubOvh(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
      return 'Artist One: Hello there\nArtist Two: World now';
    });
    final client = LyricsClient(
      lyricsPlus: _StubPlus(() async => _appleWord),
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      lyricsOvh: ovh,
      diskCache: _MemoryDiskCache(),
      timeouts: _fastTimings,
    );
    addTearDown(client.close);

    final watch = Stopwatch()..start();
    final first = await client.fetchLyrics(
      trackName: 'Duet',
      artistName: 'Artist One & Artist Two',
      duration: const Duration(seconds: 180),
      trackKey: 'yt:ovh',
    );
    expect(watch.elapsedMilliseconds, lessThan(200));
    expect(first!.sourceName, 'Apple Music');
    expect(first.lines.first.performer, isNull);
    expect(ovh.calls, 1);

    await Future<void>.delayed(const Duration(milliseconds: 450));
    final second = await client.fetchLyrics(
      trackName: 'Duet',
      artistName: 'Artist One & Artist Two',
      duration: const Duration(seconds: 180),
      trackKey: 'yt:ovh',
    );
    expect(second!.lines.first.performer, 'Artist One');
    expect(second.lines[1].performer, 'Artist Two');
    expect(ovh.calls, 1);
  });

  test('concurrent requests for the same track share one provider round',
      () async {
    final plus = _StubPlus(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      return _appleWord;
    });
    final client = LyricsClient(
      lyricsPlus: plus,
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      diskCache: _MemoryDiskCache(),
      timeouts: _fastTimings,
    );
    addTearDown(client.close);

    final results = await Future.wait([
      client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:shared',
      ),
      client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:shared',
      ),
    ]);
    expect(results[0], same(results[1]));
    expect(plus.calls, 1);
  });

  test('lyricsPrefetchProvider warms the cache for the playing track',
      () async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService(
      await SharedPreferences.getInstance(),
    );
    final plus = _StubPlus(() async => _appleWord);
    final client = LyricsClient(
      lyricsPlus: plus,
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      diskCache: _MemoryDiskCache(),
      timeouts: _fastTimings,
    );
    addTearDown(client.close);
    const track = MediaTrack(
      id: 'prefetch-1',
      title: 'Song',
      artist: 'Artist',
      duration: Duration(seconds: 180),
      artworkUrl: '',
      source: TrackSource.youtubeMusic,
    );
    final container = ProviderContainer(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        lyricsClientProvider.overrideWithValue(client),
        currentTrackProvider.overrideWithValue(track),
        resolvedTrackDurationProvider.overrideWithValue(track.duration),
      ],
    );
    addTearDown(container.dispose);

    container.read(lyricsPrefetchProvider);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(plus.calls, 1);

    final cached = await client.fetchLyrics(
      trackName: track.title,
      artistName: track.artist,
      duration: track.duration,
      trackKey: lyricsTrackIdOf(track),
    );
    expect(cached!.sourceName, 'Apple Music');
    expect(plus.calls, 1);
  });

  testWidgets('lyricsPrefetchProvider survives track and duration changes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    final plus = _StubPlus(() async => _appleWord);
    final client = LyricsClient(
      lyricsPlus: plus,
      betterLyrics: _StubBetter(() async => null),
      netease: _StubNetease(() async => null),
      lrclib: _StubLrclib(() async => null),
      diskCache: _MemoryDiskCache(),
      timeouts: _fastTimings,
    );
    addTearDown(client.close);
    final audio = _FakeAudioService();
    addTearDown(audio.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(audio),
          lyricsClientProvider.overrideWithValue(client),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            ref.watch(lyricsPrefetchProvider);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    const track = MediaTrack(
      id: 'prefetch-2',
      title: 'Song',
      artist: 'Artist',
      duration: Duration(seconds: 180),
      artworkUrl: '',
      source: TrackSource.youtubeMusic,
    );
    audio.emitResolvedDuration(track.duration);
    audio.emitTrack(track);
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(plus.calls, 1);

    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
