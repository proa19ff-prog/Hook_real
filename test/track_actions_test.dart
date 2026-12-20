import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/artwork/artwork_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/audio_player/presentation/track_action_data.dart';
import 'package:hook/features/audio_player/presentation/track_actions_sheet.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const song = MediaTrack(
  id: 'publicSong1',
  title: 'вклубе',
  artist: 'тёмный принц',
  duration: Duration(seconds: 99),
  album: 'мрачные треды',
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

class _Audio extends Fake implements AudioPlayer {
  @override
  Duration get position => const Duration(seconds: 27);
  @override
  bool get playing => true;
}

class _Service extends Fake implements AudioPlayerService {
  @override
  final rawPlayer = _Audio();
  @override
  MediaTrack get publicRecording => song;
  @override
  MediaTrack get currentTrack => song;
  @override
  TrackSource get playbackSource => TrackSource.youtubeMusic;
  @override
  int get playbackBitrate => 128;
  @override
  String get playbackFormat => 'M4A';
  Duration? sought;
  @override
  Future<void> seek(Duration position) async {
    sought = position;
  }
}

class _NoCoverLookup extends ArtworkService {
  @override
  Future<String?> resolve({
    required String artist,
    required String title,
    Duration? duration,
  }) async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalStorageService storage;
  late _Service service;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    service = _Service();
    ArtworkService.instance = _NoCoverLookup();
  });
  tearDown(ArtworkService.resetInstance);

  test(
    'only public links are shared and timed links keep the right position',
    () {
      expect(
        publicSongLink(song, seconds: 27).toString(),
        'https://www.youtube.com/watch?v=publicSong1&t=27s',
      );
      final sc = song.copyWith(
        source: TrackSource.soundcloud,
        streamUrl: 'https://soundcloud.com/artist/song?token=hidden',
      );
      expect(
        publicSongLink(sc, seconds: 90).toString(),
        'https://soundcloud.com/artist/song#t=1:30',
      );
      for (final url in [
        'file:///private',
        'https://cdn.example/stream?key=secret',
        'https://soundcloud.com/a/b/private',
        'https://soundcloud.com.evil.test/a/b',
      ]) {
        expect(publicSongLink(sc.copyWith(streamUrl: url)), isNull);
      }
      expect(publicSongLink(song.copyWith(source: TrackSource.local)), isNull);
    },
  );

  Future<void> mount(
    WidgetTester tester, {
    double width = 432,
    double height = 963,
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final theme = HookTheme.fromJson({});
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(service),
          currentTrackProvider.overrideWithValue(song),
          playbackSourceProvider.overrideWithValue(TrackSource.youtubeMusic),
          resolvedTrackDurationProvider.overrideWithValue(song.duration),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () =>
                    showTrackActionsSheet(context, ref, theme, song),
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('menu actions save, restore and seek to a moment', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('Случайная рекомендация'), findsNothing);
    expect(find.text('Очередь'), findsNothing);
    await tap(tester, 'Момент');
    await tap(tester, 'Момент · 0:27');
    expect(storage.songMoments('youtubeMusic:publicSong1'), [27]);
    await tap(tester, '0:27');
    expect(service.sought, const Duration(seconds: 27));
    expect(find.byType(TrackActionsSheet), findsNothing);
  });
  testWidgets('hiding a song is reversible and does not hide the artist', (
    tester,
  ) async {
    await mount(tester);
    await tap(tester, 'Не рекомендовать трек');
    expect(
      storage.getHiddenSongs(),
      contains(RecommendationService.songKey(song)),
    );
    expect(storage.getDislikedArtists(), isEmpty);
    await tap(tester, 'Вернуть в рекомендации');
    expect(storage.getHiddenSongs(), isEmpty);
  });

  testWidgets(
    'share previews the timed link and a report needs a separate send action',
    (tester) async {
      await mount(tester);
      await tap(tester, 'Поделиться');
      await tap(tester, 'С момента 0:27');
      expect(
        find.textContaining('publicSong1&t=27s', findRichText: true),
        findsWidgets,
      );
      await tester.tap(find.byIcon(Icons.arrow_back_rounded));
      await tester.pumpAndSettle();
      await tap(tester, 'Сообщить о проблеме');
      await tap(tester, 'Плохое качество звука');
      expect(
        find.textContaining('Hook · Плохое качество звука', findRichText: true),
        findsWidgets,
      );
      expect(find.text('Поделиться'), findsOneWidget);
    },
  );

  testWidgets('source picker shows current and alternative providers', (
    tester,
  ) async {
    await mount(tester);
    await tap(tester, 'Сменить источник');
    expect(find.text('YouTube'), findsOneWidget);
    expect(find.text('SoundCloud'), findsOneWidget);
  });
  testWidgets(
    'sheet is scrollable on narrow phones and shows actual audio details',
    (tester) async {
      await mount(tester, width: 320, height: 568, scale: 1.5);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('О треке'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tap(tester, 'О треке');
      expect(find.text('M4A'), findsOneWidget);
      expect(find.text('128 kbps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
