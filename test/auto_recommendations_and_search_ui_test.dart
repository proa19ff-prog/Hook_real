import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/core/ui/hook_icons.dart';
import 'package:hook/core/ui/hook_tokens.dart';
import 'package:hook/features/artwork/artwork_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/home/presentation/home_screen.dart';
import 'package:hook/features/home/presentation/wave_card.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:hook/features/search/presentation/artist_portrait.dart';
import 'package:hook/features/search/presentation/search_screen.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaTrack _track(
  String id, {
  String artist = 'Artist A',
  String title = 'Song',
}) => MediaTrack(
  id: id,
  title: '$title $id',
  artist: artist,
  duration: const Duration(minutes: 3),
  artworkUrl: '',
  source: TrackSource.spotify,
);

class _TestAudioPlayerService extends AudioPlayerService {
  MediaTrack? lastWaveSeed;
  bool waveStarted = false;

  _TestAudioPlayerService({
    required super.resolver,
    required super.storageService,
    required super.cacheManager,
  });

  @override
  Future<void> startWave(MediaTrack seed) async {
    lastWaveSeed = seed;
    waveStarted = true;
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

class _IdleAudioService extends Fake implements AudioPlayerService {
  MediaTrack? startedWave;
  int toggles = 0;

  @override
  Future<void> startWave(MediaTrack seed) async => startedWave = seed;

  @override
  Future<void> togglePlayPause() async => toggles++;

  @override
  bool get waveActive => false;

  @override
  String? get playbackContext => null;

  @override
  List<MediaTrack> get trackQueue => const [];

  @override
  Stream<int> get queueChanges => const Stream.empty();

  @override
  void prefetch(Iterable<MediaTrack> tracks, {int deep = 1}) {}
}

class _EmptyCache extends Fake implements AudioCacheManager {
  @override
  Future<List<CachedTrack>> getCachedTracks() async => const [];
}

class _SearchResolver extends Fake implements StreamResolver {
  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async => const [];
}

class _MockRecommendationService extends Fake implements RecommendationService {
  @override
  Future<List<MediaTrack>> getPersonalizedRecommendations({
    int limit = 25,
    DateTime? currentTime,
  }) async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late LocalStorageService storage;
  late HookTheme theme;
  late _SearchResolver resolver;
  late _MockRecommendationService recommendationService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    theme = HookTheme.fromJson({});
    resolver = _SearchResolver();
    recommendationService = _MockRecommendationService();
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    AudioPlayerService? service,
    List<Override> overrides = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(service ?? _IdleAudioService()),
          audioCacheManagerProvider.overrideWithValue(_EmptyCache()),
          currentTrackProvider.overrideWithValue(null),
          streamResolverProvider.overrideWithValue(resolver),
          recommendationServiceProvider.overrideWithValue(
            recommendationService,
          ),
          homeMixTracksLoaderProvider.overrideWithValue((mix) async => const []),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          home: screen,
        ),
      ),
    );
    await tester.pump();
  }

  group('Auto-recommendation & QueueNotifier', () {
    test('QueueNotifier.playRandom picks from favorites or history and starts wave', () async {
      final track1 = _track('1', title: 'Favorite');
      await storage.toggleFavorite(track1);

      final cache = AudioCacheManager();
      final service = _TestAudioPlayerService(
        resolver: resolver,
        storageService: storage,
        cacheManager: cache,
      );

      final container = ProviderContainer(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(queueProvider.notifier);
      await notifier.playRandom();

      expect(service.waveStarted, isTrue);
      expect(service.lastWaveSeed?.id, '1');
    });
  });

  group('SearchScreen UI', () {
    testWidgets(
      'search field has rounded outline border matching design tokens',
      (tester) async {
        await pumpScreen(tester, SearchScreen(theme: theme, focusRequestId: 0));

        final textField = tester.widget<TextField>(
          find.byKey(const ValueKey('music-search-field')),
        );
        final decoration = textField.decoration!;
        expect(decoration.filled, isTrue);
        expect(decoration.border, isA<OutlineInputBorder>());
        final border = decoration.border! as OutlineInputBorder;
        expect(border.borderRadius, HookRadius.lgAll);
      },
    );

    testWidgets('search screen renders mode buttons in segmented container', (
      tester,
    ) async {
      await pumpScreen(tester, SearchScreen(theme: theme, focusRequestId: 0));

      expect(find.text('Музыка'), findsOneWidget);
      expect(find.text('По тексту'), findsOneWidget);
    });
  });

  group('HomeScreen Random Button UI', () {
    setUp(() => ArtworkService.instance = _NoCoverLookup());
    tearDown(ArtworkService.resetInstance);

    testWidgets('the record starts the seed and an active wave toggles in place', (tester) async {
      final service = _IdleAudioService();
      final seed = _track('wave', artist: 'VILLIAN');
      final active = StateProvider<bool>((_) => false);
      final loading = StateProvider<bool>((_) => false);
      final card = WaveCard(theme: theme, seed: seed, onOpenSearch: () {});
      await pumpScreen(tester, Scaffold(body: card), service: service, overrides: [
        waveActiveProvider.overrideWith((ref) => ref.watch(active)),
        isPlayingProvider.overrideWith((ref) => ref.watch(active)),
        isTrackLoadingProvider.overrideWith((ref) => ref.watch(loading)),
      ]);
      final scope = ProviderScope.containerOf(tester.element(find.byType(WaveCard)));
      final button = find.byKey(const ValueKey('home-wave-button'));
      expect(find.text('В стиле VILLIAN'), findsOneWidget);
      await tester.tapAt(tester.getTopRight(button) + const Offset(-60, 60));
      await tester.pump();
      expect(service.startedWave, seed);
      scope.read(active.notifier).state = true;
      scope.read(loading.notifier).state = true;
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(button);
      expect(service.toggles, 0);
      scope.read(loading.notifier).state = false;
      await tester.pump();
      expect(find.byIcon(HookIcons.pause), findsOneWidget);
      // Playback must not keep scheduling frames when the card is stationary.
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.tap(button);
      expect(service.toggles, 1);
    });

    testWidgets('wave fits small phones, long artists and large text', (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final scale in [1.0, 2.0]) {
        await pumpScreen(tester, MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale), disableAnimations: true),
          child: Scaffold(body: WaveCard(
            theme: theme,
            seed: _track('1', artist: 'Длинное имя исполнителя ' * 6),
            onOpenSearch: () {},
          )),
        ));
        expect(find.text('Ваша волна'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('wave keeps white copy readable with a pale theme accent', (
      tester,
    ) async {
      final paleAccentTheme = theme.copyWith(
        colors: theme.colors.copyWith(accent: const Color(0xFFFFF1A8)),
      );
      await pumpScreen(
        tester,
        Scaffold(
          body: WaveCard(
            theme: paleAccentTheme,
            seed: _track('contrast'),
            onOpenSearch: () {},
          ),
        ),
      );

      final decoration = tester
          .widget<DecoratedBox>(
            find.byKey(const ValueKey('wave-card-background')),
          )
          .decoration as BoxDecoration;
      final gradient = decoration.gradient! as LinearGradient;
      double contrast(Color foreground, Color background) {
        final foregroundLuminance = foreground.computeLuminance();
        final backgroundLuminance = background.computeLuminance();
        final lighter = foregroundLuminance > backgroundLuminance
            ? foregroundLuminance
            : backgroundLuminance;
        final darker = foregroundLuminance < backgroundLuminance
            ? foregroundLuminance
            : backgroundLuminance;
        return (lighter + 0.05) / (darker + 0.05);
      }

      expect(
        gradient.colors.map((color) => contrast(Colors.white, color)),
        everyElement(greaterThanOrEqualTo(4.5)),
      );
    });

    testWidgets('home screen displays shuffle random button next to search', (
      tester,
    ) async {
      await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));

      // Verify the random shuffle icon exists in the search row
      expect(find.byIcon(HookIcons.shuffle), findsAtLeastNWidgets(1));
    });

    testWidgets(
      'home screen wave card offers random recommendation button when no seed exists',
      (tester) async {
        await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));

        expect(find.text('Не знаете, что послушать?'), findsOneWidget);
        expect(find.byKey(const ValueKey('home-wave-button')), findsOneWidget);
      },
    );
  });

  group('HomeScreen personal sections', () {
    Future<void> settleHome(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
    }

    testWidgets('newcomer sees getting-started actions on an empty library', (
      tester,
    ) async {
      await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));
      await settleHome(tester);

      expect(find.byKey(const ValueKey('home-getting-started')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-start-search')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-start-import')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-start-random')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-artists-strip')), findsNothing);
      expect(find.byKey(const ValueKey('home-playlists-strip')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('playlists strip replaces getting started once a playlist exists', (
      tester,
    ) async {
      await storage.savePlaylist('Мой микс', [_track('p1')]);
      await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));
      await settleHome(tester);

      expect(find.byKey(const ValueKey('home-getting-started')), findsNothing);
      expect(find.byKey(const ValueKey('home-playlists-strip')), findsOneWidget);
      expect(find.text('Мой микс'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('artists strip derives entries from favorites and history', (
      tester,
    ) async {
      // Tall viewport so every home section is laid out without scrolling.
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final requested = <String>{};
      YouTubeInnertube.avatarFetcherOverride = (name) async {
        requested.add(name);
        return null;
      };
      addTearDown(() => YouTubeInnertube.avatarFetcherOverride = null);
      await storage.toggleFavorite(
        _track('a1', artist: 'тёмный принц & Villian', title: 'танцуй')
            .copyWith(artworkUrl: 'https://example.test/shared.jpg'),
      );
      await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));
      await settleHome(tester);

      expect(find.byKey(const ValueKey('home-artists-strip')), findsOneWidget);
      expect(find.text('Ваши артисты'), findsOneWidget);
      expect(find.text('Villian'), findsAtLeastNWidgets(1));
      expect(requested, containsAll(['тёмный принц', 'Villian']));
      final portraits = tester.widgetList<ArtistPortrait>(
        find.descendant(
          of: find.byKey(const ValueKey('home-artists-strip')),
          matching: find.byType(ArtistPortrait),
        ),
      );
      expect(
        portraits.map((p) => p.name),
        containsAll(['тёмный принц', 'Villian']),
      );
      expect(portraits.map((p) => p.url), everyElement(isNull));
      expect(tester.takeException(), isNull);
    });

    testWidgets('continue card appears from a fresh local resume snapshot', (
      tester,
    ) async {
      final track = _track('c1', title: 'Continue');
      await storage.saveResumeState({
        'track': track.toJson(),
        'positionMs': 45000,
        'device': Platform.localHostname,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
      await pumpScreen(tester, HomeScreen(theme: theme, onOpenSearch: () {}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const ValueKey('home-continue-card')), findsOneWidget);
      expect(find.text('Продолжить слушать'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
