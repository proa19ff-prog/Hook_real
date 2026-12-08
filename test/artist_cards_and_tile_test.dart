import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/audio_player/presentation/spotify_track_tile.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/search/presentation/artist_screen.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Audio extends Fake implements AudioPlayerService {
  @override
  List<MediaTrack> get trackQueue => const [];
  @override
  Stream<int> get queueChanges => const Stream.empty();
  @override
  void prefetch(Iterable<MediaTrack> tracks, {int deep = 1}) {}
}

class _Cache extends Fake implements AudioCacheManager {
  @override
  Future<List<CachedTrack>> getCachedTracks() async => const [];
}

class _Resolver extends Fake implements StreamResolver {
  _Resolver(this.tracks);
  final List<MediaTrack> tracks;

  @override
  Future<List<MediaTrack>> artistTracks(
    String artistName, {
    int limit = 50,
  }) async => tracks;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final theme = HookTheme.fromJson({});
  const track = MediaTrack(
    id: 't1',
    title: 'Never Gonna Give You Up',
    artist: 'Rick Astley',
    duration: Duration(minutes: 3, seconds: 33),
    artworkUrl: '',
    source: TrackSource.youtubeMusic,
  );

  late LocalStorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
  });

  Widget wrap(Widget child, {List<Override> overrides = const []}) =>
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(_Audio()),
          audioCacheManagerProvider.overrideWithValue(_Cache()),
          currentTrackProvider.overrideWithValue(null),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          home: Scaffold(body: child),
        ),
      );

  testWidgets('SpotifyTrackTile plays song when tapping artist label by default', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      wrap(
        SpotifyTrackTile(
          theme: theme,
          track: track,
          onTap: () => tapped++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rick Astley'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
    expect(find.byType(InteractiveArtistText), findsNothing);
  });

  testWidgets('HookArtistCard renders both regular and compact pill styles', (
    tester,
  ) async {
    var cardTaps = 0;
    var pillTaps = 0;
    await tester.pumpWidget(
      wrap(
        Column(
          children: [
            HookArtistCard(
              theme: theme,
              name: 'Rick Astley',
              onTap: () => cardTaps++,
            ),
            HookArtistCard(
              theme: theme,
              name: 'Daft Punk',
              compact: true,
              onTap: () => pillTaps++,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Rick Astley'));
    await tester.tap(find.text('Daft Punk'));
    expect(cardTaps, 1);
    expect(pillTaps, 1);
  });

  testWidgets('ArtistScreen renders minimalist header and tracks', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        ArtistScreen(theme: theme, artistName: 'Rick Astley'),
        overrides: [
          streamResolverProvider.overrideWithValue(_Resolver(const [track])),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rick Astley'), findsAtLeastNWidgets(1));
    expect(find.text('Never Gonna Give You Up'), findsOneWidget);
    expect(find.text('Волна от артиста'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
