import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/account/account_service.dart';
import 'package:hook/features/artwork/artwork_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/audio_player/presentation/track_actions_sheet.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/recording_authenticity.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/settings/presentation/settings_screen.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_music_sources.dart';

const _song = MediaTrack(
  id: 'publicSong1',
  title: 'вклубе',
  artist: 'тёмный принц',
  duration: Duration(seconds: 99),
  album: 'мрачные треды',
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

const _originalCard = MediaTrack(
  id: 'cat-vk',
  title: 'вклубе',
  artist: 'тёмный принц',
  duration: Duration(seconds: 99),
  album: 'мрачные треды',
  artworkUrl: '',
  source: TrackSource.spotify,
  officialVia: 'catalog',
);

class _StubResolver extends StreamResolver {
  _StubResolver({this.originals = const []})
    : super(
        scExtractor: FakeSoundCloud(),
        spotifyCatalog: FakeCatalog(),
        additionalSources: const [],
      );

  final List<MediaTrack> originals;
  int lookups = 0;
  final List<String> forgotten = [];

  @override
  Future<List<MediaTrack>> officialCardsFor(
    MediaTrack track, {
    bool forceSearch = false,
  }) async {
    lookups++;
    return originals;
  }

  @override
  void forgetMatch(MediaTrack track) {
    forgotten.add('${track.source.name}:${track.id}');
    super.forgetMatch(track);
  }
}

class _Audio extends Fake implements AudioPlayer {
  @override
  Duration get position => const Duration(seconds: 27);
  @override
  bool get playing => true;
}

class _ReuploadService extends Fake implements AudioPlayerService {
  _ReuploadService(this.song, {MediaTrack? recording})
    : recording = recording ?? song;

  final MediaTrack song;
  final MediaTrack recording;
  MediaTrack? played;
  Duration? playedAt;
  final List<TrackSource> switchedTo = [];

  @override
  final rawPlayer = _Audio();
  @override
  MediaTrack get publicRecording => recording;
  @override
  MediaTrack get currentTrack => song;
  @override
  TrackSource get playbackSource => TrackSource.youtubeMusic;
  @override
  int get playbackBitrate => 128;
  @override
  String get playbackFormat => 'M4A';

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> playIdentified(MediaTrack track, Duration position) async {
    played = track;
    playedAt = position;
  }

  @override
  Future<bool> changeSource(
    TrackSource source, {
    required bool Function() active,
  }) async {
    switchedTo.add(source);
    return true;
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
  late HookTheme theme;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    theme = HookTheme.fromJson({});
    RecommendationQuality.current = RecommendationQuality.preferOriginals;
    ArtworkService.instance = _NoCoverLookup();
  });

  tearDown(() {
    AccountService.configuredForTesting = true;
    ArtworkService.resetInstance();
    RecommendationQuality.current = RecommendationQuality.preferOriginals;
  });

  group('recommendation quality setting', () {
    Future<void> pumpSettings(
      WidgetTester tester, {
      required StreamResolver resolver,
    }) async {
      AccountService.configuredForTesting = false;
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            streamResolverProvider.overrideWithValue(resolver),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme.toThemeData(),
            home: const SettingsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<Finder> scrollToQualityTile(WidgetTester tester) async {
      final tile = find.byKey(const ValueKey('recommendation-quality-setting'));
      await tester.scrollUntilVisible(
        tile,
        280,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      return tile;
    }

    testWidgets('choosing a mode persists it and a fresh launch restores it', (
      tester,
    ) async {
      final resolver = _StubResolver();
      addTearDown(resolver.dispose);
      await pumpSettings(tester, resolver: resolver);

      final tile = await scrollToQualityTile(tester);
      expect(find.text('Качество рекомендаций'), findsOneWidget);
      expect(find.text('Предпочитать оригиналы'), findsOneWidget);
      expect(RecommendationQuality.current, RecommendationQuality.preferOriginals);

      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('recommendation-quality-originalsOnly')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('recommendation-quality-preferOriginals')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('recommendation-quality-allVersions')),
        findsOneWidget,
      );
      // Hint lines explain the trade-off of each option.
      expect(
        find.text(
          'Сначала официальные записи; сторонние копии — только если оригинала нет.',
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey('recommendation-quality-originalsOnly')),
      );
      await tester.pumpAndSettle();

      expect(storage.getRecommendationQuality(), 'originalsOnly');
      expect(RecommendationQuality.current, RecommendationQuality.originalsOnly);
      expect(find.text('Только оригиналы'), findsOneWidget);
      expect(find.text('Предпочитать оригиналы'), findsNothing);

      // Simulate a cold start: static state is reset, a new scope reads the
      // saved choice from storage.
      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      await pumpSettings(tester, resolver: resolver);
      await scrollToQualityTile(tester);
      expect(RecommendationQuality.current, RecommendationQuality.originalsOnly);
      expect(find.text('Только оригиналы'), findsOneWidget);
    });

    testWidgets('all versions can be selected and restored too', (tester) async {
      final resolver = _StubResolver();
      addTearDown(resolver.dispose);
      await pumpSettings(tester, resolver: resolver);
      final tile = await scrollToQualityTile(tester);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('recommendation-quality-allVersions')),
      );
      await tester.pumpAndSettle();

      expect(storage.getRecommendationQuality(), 'allVersions');
      expect(RecommendationQuality.current, RecommendationQuality.allVersions);
      expect(find.text('Все версии'), findsOneWidget);
    });
  });

  group('reupload feedback in the track menu', () {
    Future<void> mountSheet(
      WidgetTester tester, {
      required MediaTrack song,
      required _ReuploadService service,
      required _StubResolver resolver,
      bool openSources = false,
    }) async {
      tester.view.physicalSize = const Size(432, 963);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(service),
            streamResolverProvider.overrideWithValue(resolver),
            currentTrackProvider.overrideWithValue(song),
            playbackSourceProvider.overrideWithValue(TrackSource.youtubeMusic),
            resolvedTrackDurationProvider.overrideWithValue(song.duration),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: theme.toThemeData(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showTrackActionsSheet(
                    context,
                    ref,
                    theme,
                    song,
                    openSources: openSources,
                  ),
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
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets('reporting a reupload remembers it, offers the original and can be undone', (
      tester,
    ) async {
      final service = _ReuploadService(_song);
      final resolver = _StubResolver(originals: [_originalCard]);
      addTearDown(resolver.dispose);
      await mountSheet(
        tester,
        song: _song,
        service: service,
        resolver: resolver,
      );

      await tap(tester, 'Сообщить о проблеме');
      await tap(tester, 'Это перезалив');
      await tester.pumpAndSettle();

      expect(storage.isReuploadReported('youtubeMusic:publicSong1'), isTrue);
      expect(resolver.forgotten, contains('youtubeMusic:publicSong1'));
      expect(resolver.lookups, 1);
      expect(
        find.text(
          'Отмечено как перезалив. Эта запись больше не выбирается автоматически.',
        ),
        findsOneWidget,
      );
      expect(find.text('Перейти к оригиналу'), findsOneWidget);
      expect(find.text('Каталог'), findsOneWidget);
      // The composition and the artist stay untouched.
      expect(storage.getHiddenSongs(), isEmpty);
      expect(storage.getDislikedArtists(), isEmpty);

      await tap(tester, 'Перейти к оригиналу');
      expect(service.played?.id, 'cat-vk');
      expect(service.played?.source, TrackSource.spotify);
      expect(service.played?.album, 'мрачные треды');
      expect(service.playedAt, const Duration(seconds: 27));

      await tap(tester, 'Отменить отметку');
      expect(storage.isReuploadReported('youtubeMusic:publicSong1'), isFalse);
      expect(storage.getReuploadReports(), isEmpty);
      expect(find.text('Это перезалив'), findsOneWidget);
      expect(find.text('Перейти к оригиналу'), findsNothing);
    });

    testWidgets('the report targets the recording that is actually playing', (
      tester,
    ) async {
      const copy = MediaTrack(
        id: 'sc-reupload',
        title: 'вклубе',
        artist: 'тёмный принц',
        duration: Duration(seconds: 99),
        artworkUrl: '',
        source: TrackSource.soundcloud,
      );
      final service = _ReuploadService(_song, recording: copy);
      // The only official card is the composition card itself, which is not
      // an alternative recording of the reported copy.
      final resolver = _StubResolver(originals: const [_song]);
      addTearDown(resolver.dispose);
      await mountSheet(
        tester,
        song: _song,
        service: service,
        resolver: resolver,
      );

      await tap(tester, 'Сообщить о проблеме');
      await tap(tester, 'Это перезалив');
      await tester.pumpAndSettle();

      expect(storage.isReuploadReported('soundcloud:sc-reupload'), isTrue);
      expect(storage.isReuploadReported('youtubeMusic:publicSong1'), isFalse);
      expect(
        resolver.forgotten,
        containsAll(<String>['soundcloud:sc-reupload', 'youtubeMusic:publicSong1']),
      );
      expect(
        find.text('Подтверждённый оригинал не найден. Запись просто будет исключена.'),
        findsOneWidget,
      );
      expect(find.text('Перейти к оригиналу'), findsNothing);

      await tap(tester, 'Отменить отметку');
      expect(storage.getReuploadReports(), isEmpty);
      expect(find.text('Это перезалив'), findsOneWidget);
    });

    testWidgets('a failed manual start opens the sheet straight on source alternatives', (
      tester,
    ) async {
      final service = _ReuploadService(_song);
      final resolver = _StubResolver();
      addTearDown(resolver.dispose);
      await mountSheet(
        tester,
        song: _song,
        service: service,
        resolver: resolver,
        openSources: true,
      );

      // Menu rows are not shown; the source alternatives are one tap away.
      expect(find.text('Момент'), findsNothing);
      expect(find.text('Сменить источник'), findsOneWidget);
      await tap(tester, 'SoundCloud');
      expect(service.switchedTo, [TrackSource.soundcloud]);
      // After a successful switch the sheet returns to the track menu.
      expect(find.text('Момент'), findsOneWidget);
    });
  });
}
