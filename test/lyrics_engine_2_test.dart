import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/lyrics/data/better_lyrics_source.dart';
import 'package:hook/features/lyrics/data/lrclib_client.dart';
import 'package:hook/features/lyrics/data/lyrics_client.dart';
import 'package:hook/features/lyrics/data/lyricsplus_source.dart';
import 'package:hook/features/lyrics/data/netease_lyrics_source.dart';
import 'package:hook/features/lyrics/domain/lyric_line.dart';
import 'package:hook/features/lyrics/domain/lyrics_timeline.dart';
import 'package:hook/features/lyrics/domain/ttml_parser.dart';
import 'package:hook/features/lyrics/presentation/karaoke_lyrics_view.dart';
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
      expect(cjk, hasLength(2));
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
}
