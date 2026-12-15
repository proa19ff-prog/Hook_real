import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/fullscreen_player.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/lyrics/data/better_lyrics_source.dart';
import 'package:hook/features/lyrics/data/lrclib_client.dart';
import 'package:hook/features/lyrics/data/lyrics_client.dart';
import 'package:hook/features/lyrics/data/lyrics_disk_cache.dart';
import 'package:hook/features/lyrics/data/lyricsplus_source.dart';
import 'package:hook/features/lyrics/data/netease_lyrics_source.dart';
import 'package:hook/features/lyrics/data/singer_attribution.dart';
import 'package:hook/features/lyrics/domain/lrc_parser.dart';
import 'package:hook/features/lyrics/domain/lyric_line.dart';
import 'package:hook/features/lyrics/domain/lyrics_timeline.dart';
import 'package:hook/features/lyrics/domain/ttml_parser.dart';
import 'package:hook/features/lyrics/presentation/karaoke_lyrics_view.dart';
import 'package:hook/features/lyrics/presentation/lyrics_preferences_provider.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakePlayer extends Fake implements AudioPlayer {
  Duration currentPosition = Duration.zero;

  @override
  Duration get position => currentPosition;
}

class _FakeAudioService extends Fake implements AudioPlayerService {
  final _FakePlayer _player = _FakePlayer();
  Duration? lastSeek;

  @override
  AudioPlayer get rawPlayer => _player;

  @override
  int get currentIndex => 0;

  @override
  List<MediaTrack> get trackQueue => const [];

  @override
  PlayerLoopMode get loopMode => PlayerLoopMode.off;

  @override
  bool get isShuffle => false;

  @override
  Future<void> togglePlayPause() async {}

  @override
  Future<void> next({bool auto = false}) async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> previousTrack() async {}

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
    _player.currentPosition = position;
  }
}

class _StubLyricsPlus extends LyricsPlusSource {
  final LyricsResult? result;
  _StubLyricsPlus(this.result);

  @override
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
    String sourceFilter = LyricsPlusSource.defaultSources,
  }) async => result;
}

class _StubBetterLyrics extends BetterLyricsSource {
  final LyricsResult? result;
  _StubBetterLyrics(this.result);

  @override
  Future<LyricsResult?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async => result;
}

class _MemoryDiskCache extends LyricsDiskCache {
  final Map<String, LyricsResult> store = {};

  @override
  Future<LyricsResult?> read(String key) async => store[key];

  @override
  Future<void> write(String key, LyricsResult result) async {
    if (!result.isEmpty) store[key] = result;
  }
}

class _StubNetease extends NeteaseLyricsSource {
  final NeteaseLyrics? result;
  _StubNetease(this.result);

  @override
  Future<NeteaseLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async => result;
}

class _StubLrclib extends LrclibSource {
  final LrclibLyrics? result;
  _StubLrclib(this.result);

  @override
  Future<LrclibLyrics?> fetch({
    required String title,
    required String artist,
    Duration? duration,
  }) async => result;
}

const _sampleTtml = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"><ttm:name type="full">Vocal 1</ttm:name></ttm:agent>
      <ttm:agent type="person" xml:id="v2"><ttm:name type="full">Vocal 2</ttm:name></ttm:agent>
      <ttm:agent type="group" xml:id="v1000"/>
      <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">
        <songwriters><songwriter>Abel Tesfaye</songwriter><songwriter>Max Martin</songwriter></songwriters>
      </iTunesMetadata>
    </metadata>
  </head>
  <body dur="3:20.000">
    <div begin="3.000" end="12.000" itunes:songPart="Verse">
      <p begin="3.000" end="6.500" ttm:agent="v1"><span begin="3.000" end="3.400">Long</span> <span begin="3.400" end="3.600">e</span><span begin="3.600" end="4.400">nough</span> <span ttm:role="x-bg">(<span begin="4.600" end="5.000">oh</span> <span begin="5.000" end="5.500">yeah</span>)</span></p>
    </div>
    <div begin="12.500" end="20.000" itunes:songPart="Chorus">
      <p begin="12.500" end="15.000" ttm:agent="v2"><span begin="12.500" end="13.200">Wait,</span> <span begin="14.200" end="15.000">hold</span></p>
      <p begin="15.500" end="18.000" ttm:agent="v1000"><span begin="15.500" end="18.000">Together &amp; free</span></p>
    </div>
  </body>
</tt>
''';

void main() {
  test(
    'TtmlParser parses syllables, sections, writers, agents, and backing',
    () {
      final doc = TtmlParser.parse(_sampleTtml);
      expect(doc.sourceDurationMs, 200000);
      expect(doc.songWriters, ['Abel Tesfaye', 'Max Martin']);
      expect(doc.hasWordSync, isTrue);
      expect(doc.hasSyllableSync, isTrue);
      expect(doc.lines, hasLength(3));

      final first = doc.lines[0];
      expect(first.songPart, 'Verse');
      expect(first.placement, LyricPlacement.left);
      expect(first.words.map((w) => w.text).toList(), [
        'Long ',
        'e',
        'nough ',
      ]);
      expect(first.backingVocals.single.text, 'oh yeah');
      expect(first.backingVocals.single.isBacking, isTrue);

      final second = doc.lines[1];
      expect(second.songPart, 'Chorus');
      expect(second.placement, LyricPlacement.right);

      final third = doc.lines[2];
      expect(third.placement, LyricPlacement.center);
      expect(third.text, 'Together & free');
    },
  );

  test(
    'groupWordClusters glues multi-syllable words and preserves CJK breaks',
    () {
      final words = [
        const LyricWord(
          text: 'I ',
          startTime: Duration.zero,
          endTime: Duration(milliseconds: 200),
        ),
        const LyricWord(
          text: 'e',
          startTime: Duration(milliseconds: 200),
          endTime: Duration(milliseconds: 400),
        ),
        const LyricWord(
          text: 'nough ',
          startTime: Duration(milliseconds: 400),
          endTime: Duration(milliseconds: 700),
        ),
        const LyricWord(
          text: '아파',
          startTime: Duration(milliseconds: 700),
          endTime: Duration(milliseconds: 900),
        ),
        const LyricWord(
          text: '트 ',
          startTime: Duration(milliseconds: 900),
          endTime: Duration(milliseconds: 1100),
        ),
      ];
      final clusters = groupWordClusters(words);
      expect(clusters, hasLength(3));
      expect(clusters[0].map((w) => w.text), ['I ']);
      expect(clusters[1].map((w) => w.text), ['e', 'nough ']);
      expect(clusters[2].map((w) => w.text), ['아파', '트 ']);

      // Two CJK ideographs stay grouped into a single compound word,
      // while ideograph <-> kana transitions (Japanese particles) split cleanly.
      final cjk = groupWordClusters(const [
        LyricWord(
          text: '你',
          startTime: Duration.zero,
          endTime: Duration(milliseconds: 200),
        ),
        LyricWord(
          text: '好',
          startTime: Duration(milliseconds: 200),
          endTime: Duration(milliseconds: 400),
        ),
      ]);
      expect(cjk, hasLength(1));

      final jpMixed = groupWordClusters(const [
        LyricWord(
          text: '愛',
          startTime: Duration.zero,
          endTime: Duration(milliseconds: 200),
        ),
        LyricWord(
          text: 'して',
          startTime: Duration(milliseconds: 200),
          endTime: Duration(milliseconds: 450),
        ),
      ]);
      expect(jpMixed, hasLength(2));

      // Long compound words up to 40 characters remain intact in one cluster.
      final longLatin = groupWordClusters(const [
        LyricWord(
          text: 'supercalifragil',
          startTime: Duration.zero,
          endTime: Duration(milliseconds: 400),
        ),
        LyricWord(
          text: 'isticexpialidocious',
          startTime: Duration(milliseconds: 400),
          endTime: Duration(milliseconds: 900),
        ),
      ]);
      expect(longLatin, hasLength(1));
    },
  );

  test('LyricsPlusSource matches Cyrillic artist via transliteration', () {
    final payload = {
      'type': 'Word',
      'metadata': {
        'source': 'lrc.red',
        'title': 'Группа крови',
        'artist': 'Viktor Tsoi, Kino',
        'songWriters': ['Виктор Цой'],
        'songParts': [
          {'name': 'Verse', 'divIndex': 0},
        ],
        'totalDuration': '3:55.172',
      },
      'lyrics': [
        {
          'time': 31992,
          'duration': 6778,
          'text': 'Тёплое место',
          'syllabus': [
            {'time': 31992, 'duration': 997, 'text': 'Тёплое '},
            {'time': 32989, 'duration': 2000, 'text': 'место'},
          ],
          'element': {'singer': 'v1', 'songPartIndex': 0},
        },
      ],
    };

    final parsed = LyricsPlusSource.parsePayload(
      payload,
      wantTitle: 'Группа крови',
      wantArtist: 'Кино',
      wantDuration: const Duration(minutes: 3, seconds: 55),
    );

    expect(parsed, isNotNull);
    expect(parsed!.hasWordSync, isTrue);
    expect(parsed.sourceName, 'Apple Music');
    expect(parsed.songWriters, ['Виктор Цой']);
    expect(parsed.lines.single.songPart, 'Verse');
  });

  test(
    'LyricsClient prefers syllable-synced source over line-synced LRCLIB',
    () async {
      final appleResult = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        songWriters: const ['Writer One'],
        precision: LyricsSyncPrecision.syllable,
        lines: const [
          LyricLine(
            startTime: Duration(seconds: 3),
            endTime: Duration(seconds: 6),
            text: 'Enough',
            hasRealWordTimings: true,
            songPart: 'Verse',
            words: [
              LyricWord(
                text: 'E',
                startTime: Duration(seconds: 3),
                endTime: Duration(milliseconds: 3500),
              ),
              LyricWord(
                text: 'nough',
                startTime: Duration(milliseconds: 3500),
                endTime: Duration(seconds: 6),
              ),
            ],
          ),
        ],
      );

      final client = LyricsClient(
        lyricsPlus: _StubLyricsPlus(appleResult),
        betterLyrics: _StubBetterLyrics(null),
        netease: _StubNetease(null),
        lrclib: _StubLrclib(
          const LrclibLyrics(
            synced: '[00:03.00]Enough',
            plain: 'Plain from LRCLIB',
            durationMs: 200,
          ),
        ),
      );
      addTearDown(client.close);

      final resolved = await client.fetchLyrics(
        trackName: 'Track',
        artistName: 'Artist',
      );
      expect(resolved!.sourceName, 'Apple Music');
      expect(resolved.effectivePrecision, LyricsSyncPrecision.syllable);
      expect(resolved.plainLyrics, 'Plain from LRCLIB');
    },
  );

  test(
    'buildLyricsTimeline and detectMidLinePause expose intro, mid-line, and interlude pauses',
    () {
      const lines = [
        LyricLine(
          startTime: Duration(seconds: 4),
          endTime: Duration(seconds: 8),
          text: 'I, I wait',
          hasRealWordTimings: true,
          songPart: 'Verse',
          words: [
            LyricWord(
              text: 'I, ',
              startTime: Duration(seconds: 4),
              endTime: Duration(seconds: 5),
            ),
            // 1.4s mid-line vocal stop
            LyricWord(
              text: 'I ',
              startTime: Duration(milliseconds: 6400),
              endTime: Duration(seconds: 7),
            ),
            LyricWord(
              text: 'wait',
              startTime: Duration(seconds: 7),
              endTime: Duration(seconds: 8),
            ),
          ],
        ),
        LyricLine(
          startTime: Duration(seconds: 12),
          endTime: Duration(seconds: 15),
          text: 'Drop!',
          hasRealWordTimings: true,
          songPart: 'Chorus',
          words: [
            LyricWord(
              text: 'Drop!',
              startTime: Duration(seconds: 12),
              endTime: Duration(seconds: 15),
            ),
          ],
        ),
      ];

      final timeline = buildLyricsTimeline(lines);
      // Intro interlude -> Verse line -> Interlude -> Chorus line
      expect(timeline, hasLength(4));
      expect(timeline[0].isInterlude, isTrue);
      expect(timeline[0].nextSongPart, 'Verse');
      expect(timeline[1].showSectionHeader, isTrue);
      expect(timeline[2].isInterlude, isTrue);
      expect(timeline[2].nextSongPart, 'Chorus');
      expect(timeline[3].showSectionHeader, isTrue);

      final pause = detectMidLinePause(
        lines[0],
        const Duration(milliseconds: 5700),
      );
      expect(pause, isNotNull);
      expect(pause!.afterWordIndex, 0);
      expect(pause.progress, closeTo(0.5, 0.01));

      expect(
        detectMidLinePause(lines[0], const Duration(milliseconds: 4500)),
        isNull,
      );
    },
  );

  testWidgets(
    'KaraokeLyricsView renders section headers, writers, and one-tap line sync action',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService()
        .._player.currentPosition = const Duration(seconds: 5);
      const track = MediaTrack(
        id: 't1',
        title: 'Test Track',
        artist: 'Test Artist',
        duration: Duration(minutes: 3),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const lyrics = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        songWriters: ['Abel Tesfaye'],
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 14),
            text: 'First sung line',
            hasRealWordTimings: true,
            songPart: 'Verse',
            words: [
              LyricWord(
                text: 'First ',
                startTime: Duration(seconds: 10),
                endTime: Duration(seconds: 11),
              ),
              LyricWord(
                text: 'sung ',
                startTime: Duration(milliseconds: 12000),
                endTime: Duration(seconds: 13),
              ),
              LyricWord(
                text: 'line',
                startTime: Duration(seconds: 13),
                endTime: Duration(seconds: 14),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(true),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => lyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('КУПЛЕТ'), findsOneWidget);
      expect(find.text('Авторы: Abel Tesfaye'), findsOneWidget);
      expect(find.textContaining('Apple Music'), findsOneWidget);

      await tester.longPress(find.text('First'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final strings = AppLocalizations.of(
        tester.element(find.byType(KaraokeLyricsView)),
      );
      expect(find.text(strings.lyricsSyncToHere), findsOneWidget);

      await tester.tap(find.text(strings.lyricsSyncToHere));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final key =
          '${track.source.name}:${track.id}:${track.duration.inMilliseconds}';
      expect(storage.getLyricsOffset(key), 5.0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'VocalLyricGroup freezes cleanly when paused and shows mid-line pause pulse',
    (tester) async {
      final clock = ValueNotifier(const Duration(milliseconds: 5700));
      addTearDown(clock.dispose);
      const line = LyricLine(
        startTime: Duration(seconds: 4),
        endTime: Duration(seconds: 8),
        text: 'I, I wait',
        hasRealWordTimings: true,
        words: [
          LyricWord(
            text: 'I, ',
            startTime: Duration(seconds: 4),
            endTime: Duration(seconds: 5),
          ),
          LyricWord(
            text: 'I ',
            startTime: Duration(milliseconds: 6400),
            endTime: Duration(seconds: 7),
          ),
          LyricWord(
            text: 'wait',
            startTime: Duration(seconds: 7),
            endTime: Duration(seconds: 8),
          ),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VocalLyricGroup(
              line: line,
              distance: 0,
              clock: clock,
              colors: HookTheme.fromJson({}).colors,
              reduceMotion: false,
              isPlaying: false,
              onSeek: (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('I,'), findsOneWidget);
      expect(find.text('wait'), findsOneWidget);
      // Two pause pulse dots + active word layout with zero exceptions.
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'LrcParser.estimateWords inserts natural breath pauses on punctuation',
    () {
      final words = LrcParser.estimateWords(
        'Wait... hold, go!',
        Duration.zero,
        const Duration(seconds: 6),
      );
      expect(words, hasLength(3));
      final firstGap = words[1].startTime - words[0].endTime;
      final secondGap = words[2].startTime - words[1].endTime;
      expect(firstGap.inMilliseconds, greaterThanOrEqualTo(200));
      expect(secondGap.inMilliseconds, greaterThanOrEqualTo(120));
      expect(words.last.endTime, lessThan(const Duration(seconds: 6)));
    },
  );

  test('LyricsClient.parseCustomLyrics handles TTML and LRC files', () {
    final fromTtml = LyricsClient.parseCustomLyrics(_sampleTtml);
    expect(fromTtml, isNotNull);
    expect(fromTtml!.sourceName, 'Local TTML');
    expect(fromTtml.hasWordSync, isTrue);

    final fromLrc = LyricsClient.parseCustomLyrics(
      '[00:01.00]First line\n[00:04.00]Second line',
    );
    expect(fromLrc, isNotNull);
    expect(fromLrc!.sourceName, 'Local LRC');
    expect(fromLrc.isRealSync, isTrue);
  });

  testWidgets(
    'Section jump pills seek directly and Quote Card sheet expands lines cleanly',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService()
        .._player.currentPosition = const Duration(seconds: 2);
      const track = MediaTrack(
        id: 't2',
        title: 'Dual Stage Song',
        artist: 'Artist',
        duration: Duration(minutes: 3),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const lyrics = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 1),
            endTime: Duration(seconds: 4),
            text: 'Verse line',
            hasRealWordTimings: true,
            songPart: 'Verse',
            words: [
              LyricWord(
                text: 'Verse ',
                startTime: Duration(seconds: 1),
                endTime: Duration(seconds: 2),
              ),
              LyricWord(
                text: 'line',
                startTime: Duration(seconds: 2),
                endTime: Duration(seconds: 4),
              ),
            ],
          ),
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 14),
            text: 'Chorus line',
            hasRealWordTimings: true,
            songPart: 'Chorus',
            words: [
              LyricWord(
                text: 'Chorus ',
                startTime: Duration(seconds: 10),
                endTime: Duration(seconds: 12),
              ),
              LyricWord(
                text: 'line',
                startTime: Duration(seconds: 12),
                endTime: Duration(seconds: 14),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => lyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Section pill bar appears and seeks to Chorus on tap.
      expect(find.widgetWithText(ActionChip, 'Куплет'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'Припев'));
      await tester.pump();
      expect(fakeService.lastSeek, const Duration(seconds: 10));

      // Long press opens line actions including Quote Card creator.
      await tester.longPress(find.text('Verse'));
      await tester.pumpAndSettle();
      final strings = AppLocalizations.of(
        tester.element(find.byType(KaraokeLyricsView)),
      );
      await tester.tap(find.text(strings.lyricsShareCard));
      await tester.pumpAndSettle();

      expect(find.text('Verse line'), findsOneWidget);
      await tester.tap(find.text(strings.lyricsIncludeMoreLines));
      await tester.pumpAndSettle();
      expect(find.text('Chorus line'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'Wide desktop player shows artwork and live KaraokeLyricsView side by side',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService();
      const track = MediaTrack(
        id: 'wide-1',
        title: 'Desktop Anthem',
        artist: 'Hook Band',
        duration: Duration(minutes: 3),
        artworkUrl: '',
        source: TrackSource.soundcloud,
      );
      const lyrics = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration.zero,
            endTime: Duration(seconds: 5),
            text: 'Side by side lyrics',
          ),
        ],
      );

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            playbackSourceProvider.overrideWithValue(TrackSource.soundcloud),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            waveActiveProvider.overrideWithValue(false),
            positionStreamProvider.overrideWith(
              (ref) => Stream.value(Duration.zero),
            ),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => lyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: HookTheme.fromJson({}).toThemeData(),
            home: FullscreenPlayer(theme: HookTheme.fromJson({})),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(KaraokeLyricsView), findsOneWidget);
      expect(find.text('Desktop Anthem'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'SingerAttribution aligns plain/OVH performer markers and TTML duet agents',
    () async {
      const ovhStylePlain = '''
(The Kid LAROI)
I do the same thing I told you that I never would

(Justin Bieber)
When I'm away from you, I miss your touch
''';

      const base = LyricsResult(
        plainLyrics: ovhStylePlain,
        isRealSync: true,
        hasWordSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 5),
            endTime: Duration(seconds: 9),
            text: 'I do the same thing I told you that I never would',
            singer: 'v1',
            placement: LyricPlacement.left,
            songPart: 'Chorus',
          ),
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 14),
            text: 'Need you to stay',
            singer: 'v1',
            placement: LyricPlacement.left,
            songPart: 'Chorus',
          ),
          LyricLine(
            startTime: Duration(seconds: 15),
            endTime: Duration(seconds: 20),
            text: "When I'm away from you, I miss your touch",
            singer: 'v2',
            placement: LyricPlacement.right,
            songPart: 'Verse',
          ),
        ],
      );

      final enriched = await SingerAttribution.enrich(
        result: base,
        title: 'STAY (with Justin Bieber)',
        artistName: 'The Kid LAROI',
      );
      expect(enriched.lines[0].performer, 'The Kid LAROI');
      // Propagated across matching `v1` TTML agent id even without direct text match.
      expect(enriched.lines[1].performer, 'The Kid LAROI');
      expect(enriched.lines[2].performer, 'Justin Bieber');

      final timeline = buildLyricsTimeline(enriched.lines);
      // timeline[0] is the 5 s intro interlude; line 2 ('Justin Bieber') is [3].
      expect(timeline[1].showPerformerHeader, isTrue);
      expect(timeline[2].showPerformerHeader, isFalse);
      expect(timeline[3].showPerformerHeader, isTrue);

      // Solo track with single `v1` singer stays clean without performer clutter.
      const solo = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 1),
            endTime: Duration(seconds: 4),
            text: 'Solo line',
            singer: 'v1',
          ),
        ],
      );
      final enrichedSolo = await SingerAttribution.enrich(
        result: solo,
        title: 'Solo Song',
        artistName: 'Solo Artist',
      );
      expect(enrichedSolo.lines.single.performer, isNull);
    },
  );

  test(
    'LyricsResult.autoIntroOffsetSeconds ignores small outro diffs (<10s) and keeps real MV intros',
    () {
      expect(
        LyricsResult.autoIntroOffsetSeconds(
          isRealSync: true,
          sourceDurationMs: 140000,
          playingDuration: const Duration(milliseconds: 144500),
        ),
        isNull,
      );
      expect(
        LyricsResult.autoIntroOffsetSeconds(
          isRealSync: true,
          sourceDurationMs: 140000,
          playingDuration: const Duration(milliseconds: 155000),
        ),
        -15.0,
      );
    },
  );

  test(
    'LyricsClient prefers verified LyricsPlus over unverified BetterLyrics on syllable tie',
    () async {
      const plusResult = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        sourceDurationMs: 142000,
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 5),
            text: 'Verified line',
            hasRealWordTimings: true,
          ),
        ],
      );
      const betterResult = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        sourceDurationMs: 148000,
        songWriters: ['Writer'],
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 5),
            text: 'Unverified line',
            hasRealWordTimings: true,
          ),
        ],
      );

      final client = LyricsClient(
        lyricsPlus: _StubLyricsPlus(plusResult),
        betterLyrics: _StubBetterLyrics(betterResult),
        netease: _StubNetease(null),
        lrclib: _StubLrclib(null),
      );
      addTearDown(client.close);

      final resolved = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(milliseconds: 142000),
      );
      expect(resolved!.lines.single.text, 'Verified line');
    },
  );

  testWidgets(
    'Solo v1 lines use full width without narrow wrapping and duet renders performer badge',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService()
        .._player.currentPosition = const Duration(seconds: 12);
      const track = MediaTrack(
        id: 'duet-1',
        title: 'STAY',
        artist: 'The Kid LAROI, Justin Bieber',
        duration: Duration(minutes: 2, seconds: 22),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );

      const soloLyrics = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 15),
            text: 'Длинная сольная строка текста песни целиком',
            singer: 'v1',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => soloLyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final soloBox = tester.widget<FractionallySizedBox>(
        find.byType(FractionallySizedBox).first,
      );
      expect(soloBox.widthFactor, 1.0);

      const duetLyrics = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 6),
            text: 'First voice line',
            singer: 'v1',
            placement: LyricPlacement.left,
            songPart: 'Verse',
            performer: 'The Kid LAROI',
          ),
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 15),
            text: 'Second voice line',
            singer: 'v2',
            placement: LyricPlacement.right,
            songPart: 'Chorus',
            performer: 'Justin Bieber',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => duetLyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('КУПЛЕТ'), findsOneWidget);
      expect(find.text('The Kid LAROI'), findsOneWidget);
      expect(find.text('ПРИПЕВ'), findsOneWidget);
      expect(find.text('Justin Bieber'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'effectiveLyricsDuration & lyricsOffsetKeyOf use resolved duration and fall back to catalog offsets',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      const track = MediaTrack(
        id: 'yt-res-1',
        title: 'Intro Track',
        artist: 'Artist',
        duration: Duration(minutes: 3, seconds: 30),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const realDuration = Duration(minutes: 4, seconds: 5);

      expect(effectiveLyricsDuration(track, null), track.duration);
      expect(
        effectiveLyricsDuration(track, const Duration(seconds: 211)),
        track.duration,
      );
      expect(effectiveLyricsDuration(track, realDuration), realDuration);

      final legacyKey = lyricsOffsetKeyOf(track)!;
      final resolvedKey = lyricsOffsetKeyOf(
        track,
        resolvedDuration: realDuration,
      )!;
      expect(resolvedKey, isNot(legacyKey));

      final notifier = LyricsOffsetsNotifier(storage);
      await notifier.saveOffset(legacyKey, -2.5);
      expect(notifier.offsetFor(resolvedKey, fallbackKey: legacyKey), -2.5);
      expect(
        notifier.hasManualOverride(resolvedKey, fallbackKey: legacyKey),
        isTrue,
      );
    },
  );

  test(
    'autoIntroOffsetSeconds allows 40-90s intros when firstLineStart fits within 60%',
    () {
      const canonical = 180000;
      expect(
        LyricsResult.autoIntroOffsetSeconds(
          isRealSync: true,
          sourceDurationMs: canonical,
          playingDuration: const Duration(milliseconds: canonical + 60000),
          firstLineStart: const Duration(seconds: 15),
        ),
        -60.0,
      );
      // First line begins past 60% of the extra intro -> treat as alternate version.
      expect(
        LyricsResult.autoIntroOffsetSeconds(
          isRealSync: true,
          sourceDurationMs: canonical,
          playingDuration: const Duration(milliseconds: canonical + 60000),
          firstLineStart: const Duration(seconds: 45),
        ),
        isNull,
      );
    },
  );

  test(
    'LyricsClient rejects >12s mismatched syllable remix in favor of matching original',
    () async {
      const remixSyllable = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        sourceDurationMs: 245000,
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 6),
            text: 'Remix line',
            hasRealWordTimings: true,
          ),
        ],
      );

      final client = LyricsClient(
        lyricsPlus: _StubLyricsPlus(remixSyllable),
        betterLyrics: _StubBetterLyrics(null),
        netease: _StubNetease(null),
        lrclib: _StubLrclib(
          const LrclibLyrics(
            synced: '[00:05.00]Original synced line',
            plain: 'Original synced line',
            durationMs: 210000,
          ),
        ),
      );
      addTearDown(client.close);

      final resolved = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(milliseconds: 210000),
      );
      expect(resolved!.sourceName, 'LRCLIB');
      expect(resolved.lines.single.text, 'Original synced line');
    },
  );

  testWidgets(
    'Overlapping duet lines select max start<=pos lead line and pause snaps clock to raw position',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService()
        .._player.currentPosition = const Duration(seconds: 12);
      const track = MediaTrack(
        id: 'overlap-1',
        title: 'Overlap Duet',
        artist: 'One, Two',
        duration: Duration(minutes: 3),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const lyrics = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 8),
            endTime: Duration(seconds: 16),
            text: 'Earlier ongoing lead',
            singer: 'v1',
          ),
          LyricLine(
            startTime: Duration(seconds: 11),
            endTime: Duration(seconds: 15),
            text: 'Later overlapping lead',
            singer: 'v2',
            placement: LyricPlacement.right,
          ),
        ],
      );

      final playing = StateProvider<bool>((ref) => true);
      final loading = StateProvider<bool>((ref) => false);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWith((ref) => ref.watch(playing)),
            isTrackLoadingProvider.overrideWith((ref) => ref.watch(loading)),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => lyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // At 12s both lines are active; later overlapping line (11..15) is selected.
      final selectedLater = tester.widget<Semantics>(
        find.byKey(const ValueKey('vocal:11000000:Later overlapping lead')),
      );
      expect(selectedLater.properties.selected, isTrue);

      // Pause while moving player position behind -> clock snaps immediately.
      fakeService._player.currentPosition = const Duration(seconds: 9);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(KaraokeLyricsView)),
      );
      container.read(playing.notifier).state = false;
      await tester.pump();

      final snappedEarlier = tester.widget<Semantics>(
        find.byKey(const ValueKey('vocal:8000000:Earlier ongoing lead')),
      );
      expect(snappedEarlier.properties.selected, isTrue);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'SingerAttribution parses inline Artist: prefixes and dash section headers',
    () {
      const text = '''
[Chorus — The Kid LAROI]
I do the same thing

Justin Bieber: When I'm away from you
Still misses you
''';
      final lines = SingerAttribution.parseAnnotatedLines(
        text,
        knownArtists: const ['The Kid LAROI', 'Justin Bieber'],
      );
      expect(lines, hasLength(3));
      expect(lines[0].performer, 'The Kid LAROI');
      expect(lines[1].performer, 'Justin Bieber');
      expect(lines[1].text, "When I'm away from you");
      expect(lines[2].performer, 'Justin Bieber');
    },
  );

  testWidgets(
    'KaraokeLyricsView respects showPerformers and showSections settings switches',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'hook_lyrics_show_performers': false,
        'hook_lyrics_show_sections': false,
      });
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService();
      const track = MediaTrack(
        id: 'toggles-1',
        title: 'STAY',
        artist: 'The Kid LAROI, Justin Bieber',
        duration: Duration(minutes: 2, seconds: 22),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const duetLyrics = LyricsResult(
        isRealSync: true,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 6),
            text: 'Line one',
            singer: 'v1',
            songPart: 'Verse',
            performer: 'The Kid LAROI',
          ),
          LyricLine(
            startTime: Duration(seconds: 10),
            endTime: Duration(seconds: 15),
            text: 'Line two',
            singer: 'v2',
            songPart: 'Chorus',
            performer: 'Justin Bieber',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
            trackLyricsProvider.overrideWith((ref) async => duetLyrics),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Line one'), findsOneWidget);
      expect(find.text('КУПЛЕТ'), findsNothing);
      expect(find.text('ПРИПЕВ'), findsNothing);
      expect(find.text('The Kid LAROI'), findsNothing);
      expect(find.text('Justin Bieber'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'LyricsClient fetches specific source and keeps separate cache per source',
    () async {
      const appleResult = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        sourceDurationMs: 180000,
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 2),
            endTime: Duration(seconds: 5),
            text: 'From Apple',
            hasRealWordTimings: true,
          ),
        ],
      );
      final client = LyricsClient(
        lyricsPlus: _StubLyricsPlus(appleResult),
        betterLyrics: _StubBetterLyrics(null),
        netease: _StubNetease(
          const NeteaseLyrics(
            lrc: '[00:02.00]From NetEase\n[00:05.00]Second line',
            durationMs: 180000,
          ),
        ),
        lrclib: _StubLrclib(
          const LrclibLyrics(
            synced: '[00:02.00]From LRCLIB\n[00:05.00]Second line',
            plain: 'From LRCLIB\nSecond line',
            durationMs: 180000,
          ),
        ),
        diskCache: _MemoryDiskCache(),
      );
      addTearDown(client.close);

      final autoRes = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:source-test',
      );
      final lrclibRes = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:source-test',
        source: LyricsSourcePreference.lrclib,
      );
      final neteaseRes = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:source-test',
        source: LyricsSourcePreference.netease,
      );

      expect(autoRes!.sourceName, 'Apple Music');
      expect(autoRes.lines.first.text, 'From Apple');
      expect(lrclibRes!.sourceName, 'LRCLIB');
      expect(lrclibRes.lines.first.text, 'From LRCLIB');
      expect(neteaseRes!.sourceName, 'NetEase');
      expect(neteaseRes.lines.first.text, 'From NetEase');
    },
  );

  testWidgets(
    'KaraokeLyricsView lets listener switch lyrics service for current track',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final fakeService = _FakeAudioService();
      const track = MediaTrack(
        id: 'switch-source-1',
        title: 'Switch Song',
        artist: 'Artist',
        duration: Duration(minutes: 3),
        artworkUrl: '',
        source: TrackSource.youtubeMusic,
      );
      const appleResult = LyricsResult(
        isRealSync: true,
        hasWordSync: true,
        sourceName: 'Apple Music',
        sourceDurationMs: 180000,
        precision: LyricsSyncPrecision.syllable,
        lines: [
          LyricLine(
            startTime: Duration(seconds: 1),
            endTime: Duration(seconds: 4),
            text: 'Apple timed line',
            hasRealWordTimings: false,
          ),
          LyricLine(
            startTime: Duration(seconds: 5),
            endTime: Duration(seconds: 8),
            text: 'Apple second line',
            hasRealWordTimings: false,
          ),
        ],
      );
      final client = LyricsClient(
        lyricsPlus: _StubLyricsPlus(appleResult),
        betterLyrics: _StubBetterLyrics(null),
        netease: _StubNetease(null),
        lrclib: _StubLrclib(
          const LrclibLyrics(
            synced: '[00:01.00]LRCLIB timed line\n[00:05.00]LRCLIB second line',
            plain: 'LRCLIB timed line\nLRCLIB second line',
            durationMs: 180000,
          ),
        ),
        diskCache: _MemoryDiskCache(),
      );
      addTearDown(client.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(fakeService),
            lyricsClientProvider.overrideWithValue(client),
            currentTrackProvider.overrideWithValue(track),
            isPlayingProvider.overrideWithValue(false),
            isTrackLoadingProvider.overrideWithValue(false),
            durationStreamProvider.overrideWith(
              (ref) => Stream.value(track.duration),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: KaraokeLyricsView(theme: HookTheme.fromJson({})),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Apple timed line'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lyrics-source-selector')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      final lrclibOption = find.byKey(
        const ValueKey('lyrics-source-option-lrclib'),
      );
      expect(lrclibOption, findsOneWidget);
      await tester.ensureVisible(lrclibOption);
      await tester.pump();
      await tester.tap(lrclibOption);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.textContaining('LRCLIB', findRichText: true), findsWidgets);
      expect(
        storage.getLyricsTrackSources()['youtubeMusic:switch-source-1'],
        'lrclib',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
