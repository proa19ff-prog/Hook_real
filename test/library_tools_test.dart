import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/core/ui/hook_tokens.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/spotify/spotify_catalog_service.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/library/presentation/library_screen.dart';
import 'package:hook/features/settings/presentation/settings_provider.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _IdleAudioService extends Fake implements AudioPlayerService {
  @override
  List<MediaTrack> get trackQueue => const [];

  @override
  Stream<int> get queueChanges => const Stream.empty();

  @override
  void prefetch(Iterable<MediaTrack> tracks, {int deep = 1}) {}
}

class _EmptyResolver extends Fake implements StreamResolver {
  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async => const [];
}

class _SilentCatalog extends Fake implements SpotifyCatalogService {
  @override
  Future<List<MediaTrack>> searchTracks(
    String query, {
    int limit = 25,
    String? country,
  }) async => const [];
}

class _EmptyCache extends Fake implements AudioCacheManager {
  @override
  Future<List<CachedTrack>> getCachedTracks() async => const [];
}

MediaTrack _track(
  String id, {
  required String title,
  String artist = 'Artist',
  Duration duration = const Duration(minutes: 3),
}) => MediaTrack(
  id: id,
  title: title,
  artist: artist,
  duration: duration,
  artworkUrl: '',
  source: TrackSource.spotify,
);

void main() {
  late LocalStorageService storage;
  late HookTheme theme;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    theme = HookTheme.fromJson({});
  });

  tearDown(() {
    HookDensity.compactListenable.value = false;
  });

  Future<void> pumpLibrary(WidgetTester tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(_IdleAudioService()),
          audioCacheManagerProvider.overrideWithValue(_EmptyCache()),
          currentTrackProvider.overrideWithValue(null),
          streamResolverProvider.overrideWithValue(_EmptyResolver()),
          playlistArtworkCatalogProvider.overrideWith((ref) => _SilentCatalog()),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: LibraryScreen(theme: theme),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('search filters favorites and reports empty matches', (
    tester,
  ) async {
    await storage.toggleFavorite(_track('1', title: 'Sunrise', artist: 'Morning'));
    await storage.toggleFavorite(_track('2', title: 'Moonlight', artist: 'Night'));
    await pumpLibrary(tester);

    expect(find.text('Sunrise'), findsOneWidget);
    expect(find.text('Moonlight'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('library-search-field')),
      'sun',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sunrise'), findsOneWidget);
    expect(find.text('Moonlight'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('library-search-field')),
      'qqq',
    );
    await tester.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('library-search-field')),
      '',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sunrise'), findsOneWidget);
    expect(find.text('Moonlight'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sort menu reorders favorites by title and duration', (
    tester,
  ) async {
    await storage.toggleFavorite(
      _track('z', title: 'Zeta', duration: const Duration(minutes: 3)),
    );
    await storage.toggleFavorite(
      _track('a', title: 'Alpha', duration: const Duration(minutes: 5)),
    );
    await storage.toggleFavorite(
      _track('m', title: 'Mid', duration: const Duration(minutes: 1)),
    );
    await pumpLibrary(tester);

    double y(String text) => tester.getTopLeft(find.text(text)).dy;
    // Recent order: newest favorite first.
    expect(y('Mid'), lessThan(y('Alpha')));
    expect(y('Alpha'), lessThan(y('Zeta')));

    await tester.tap(find.byKey(const ValueKey('library-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По названию'));
    await tester.pumpAndSettle();
    expect(y('Alpha'), lessThan(y('Mid')));
    expect(y('Mid'), lessThan(y('Zeta')));

    await tester.tap(find.byKey(const ValueKey('library-sort-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По длительности'));
    await tester.pumpAndSettle();
    expect(y('Mid'), lessThan(y('Zeta')));
    expect(y('Zeta'), lessThan(y('Alpha')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('long press selects tracks and bulk remove clears favorites', (
    tester,
  ) async {
    await storage.toggleFavorite(_track('1', title: 'Alpha'));
    await storage.toggleFavorite(_track('2', title: 'Beta'));
    await pumpLibrary(tester);

    expect(find.byKey(const ValueKey('library-import')), findsOneWidget);
    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();

    expect(find.text('Выбрано: 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('library-selection-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('library-import')), findsNothing);

    await tester.tap(find.text('Beta'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-bulk-remove')));
    await tester.pumpAndSettle();
    expect(storage.getFavorites(), isEmpty);
    expect(find.byKey(const ValueKey('library-selection-bar')), findsNothing);
    expect(find.textContaining('Выбрано'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected tracks are saved into a new playlist', (
    tester,
  ) async {
    await storage.toggleFavorite(_track('1', title: 'Alpha'));
    await pumpLibrary(tester);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-bulk-playlist')));
    await tester.pumpAndSettle();

    final dialogField = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    expect(dialogField, findsOneWidget);
    await tester.enterText(dialogField, 'Мой список');
    await tester.tap(find.text('Создать'));
    await tester.pumpAndSettle();

    final playlists = storage.getPlaylists();
    expect(playlists['Мой список']?.map((t) => t.id).toList(), ['1']);
    expect(find.byKey(const ValueKey('library-selection-bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('select all picks every visible track and clears again', (
    tester,
  ) async {
    await storage.toggleFavorite(_track('1', title: 'Alpha'));
    await storage.toggleFavorite(_track('2', title: 'Beta'));
    await pumpLibrary(tester);

    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('library-select-all')));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('library-select-all')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Выбрано'), findsNothing);
    expect(find.byKey(const ValueKey('library-selection-bar')), findsNothing);

    // Enter selection again and close it without touching the library.
    await tester.longPress(find.text('Alpha'));
    await tester.pumpAndSettle();
    expect(find.text('Выбрано: 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('library-selection-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('library-selection-bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact mode shrinks track rows and toggles back', (
    tester,
  ) async {
    await storage.toggleFavorite(_track('1', title: 'Alpha'));
    await pumpLibrary(tester);

    final tileFinder = find.ancestor(
      of: find.text('Alpha'),
      matching: find.byType(InkWell),
    );
    final normalHeight = tester.getSize(tileFinder.first).height;
    HookDensity.compactListenable.value = true;
    await tester.pumpAndSettle();
    final compactHeight = tester.getSize(tileFinder.first).height;
    expect(compactHeight, lessThan(normalHeight));

    HookDensity.compactListenable.value = false;
    await tester.pumpAndSettle();
    expect(tester.getSize(tileFinder.first).height, normalHeight);
  });

  test('compact lists preference persists and drives HookDensity', () async {
    final container = ProviderContainer(
      overrides: [localStorageServiceProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);

    expect(HookDensity.compactListenable.value, isFalse);
    await container.read(compactListsProvider.notifier).setEnabled(true);
    expect(storage.getCompactLists(), isTrue);
    expect(HookDensity.compactListenable.value, isTrue);
    await container.read(compactListsProvider.notifier).setEnabled(false);
    expect(storage.getCompactLists(), isFalse);
    expect(HookDensity.compactListenable.value, isFalse);
  });
}
