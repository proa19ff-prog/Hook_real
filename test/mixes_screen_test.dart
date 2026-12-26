import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/app.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/recommendations/presentation/mixes_screen.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mixTrack = MediaTrack(
  id: 'mix-track-1',
  title: 'Mix Track',
  artist: 'Artist A',
  duration: Duration(minutes: 3),
  artworkUrl: '',
  source: TrackSource.soundcloud,
);

const _secondMixTrack = MediaTrack(
  id: 'mix-track-2',
  title: 'Second Track',
  artist: 'Artist B',
  duration: Duration(minutes: 4, seconds: 5),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

class _FakeAudio extends Fake implements AudioPlayerService {
  List<MediaTrack> started = const [];
  String? lastContext;
  int? lastStartIndex;
  int? playedAtIndex;
  int toggleCount = 0;

  @override
  Future<void> startMix(
    List<MediaTrack> tracks, {
    required String contextLabel,
    int startIndex = 0,
  }) async {
    started = tracks;
    lastContext = contextLabel;
    lastStartIndex = startIndex;
  }

  @override
  Future<void> playAt(int index) async {
    playedAtIndex = index;
  }

  @override
  Future<void> togglePlayPause() async {
    toggleCount++;
  }

  @override
  String? get playbackContext => null;
  @override
  bool get waveActive => false;
  @override
  List<MediaTrack> get trackQueue => const [];
  @override
  Stream<int> get queueChanges => const Stream.empty();
  @override
  void prefetch(Iterable<MediaTrack> tracks, {int deep = 1}) {}

  @override
  MediaTrack? get currentTrack => null;
  @override
  Stream<MediaTrack?> get currentTrackStream => const Stream.empty();
  @override
  Stream<PlayerState> get playerStateStream => const Stream.empty();
  @override
  Stream<AudioPlaybackError?> get errorStream => const Stream.empty();
  @override
  Stream<TrackSource?> get playbackSourceStream => const Stream.empty();
  @override
  TrackSource? get playbackSource => null;
  @override
  Stream<Duration> get positionStream => const Stream.empty();
  @override
  Stream<Duration?> get durationStream => const Stream.empty();
  @override
  Stream<Duration> get bufferedPositionStream => const Stream.empty();
  @override
  Stream<Duration?> get resolvedDurationStream => const Stream.empty();
  @override
  Duration? get resolvedDuration => null;
}

class _EmptyCache extends Fake implements AudioCacheManager {
  @override
  Future<List<CachedTrack>> getCachedTracks() async => const [];
}

class _FakeRecommendation extends Fake implements RecommendationService {
  _FakeRecommendation(this.onCall);
  final void Function()? onCall;

  @override
  Future<List<MediaTrack>> getPersonalizedRecommendations({
    int limit = 25,
    DateTime? currentTime,
  }) async {
    onCall?.call();
    return const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final theme = HookTheme.fromJson({});

  Future<Widget> harness({
    required HomeMixTracksLoader loader,
    required _FakeAudio audio,
    void Function()? onRecommendation,
    LocalStorageService? storage,
    double textScale = 1,
  }) async {
    return ProviderScope(
      overrides: [
        if (storage != null)
          localStorageServiceProvider.overrideWithValue(storage),
        audioPlayerServiceProvider.overrideWithValue(audio),
        recommendationServiceProvider.overrideWithValue(
          _FakeRecommendation(onRecommendation),
        ),
        homeMixTracksLoaderProvider.overrideWithValue(loader),
        playbackContextProvider.overrideWithValue(null),
        isPlayingProvider.overrideWithValue(false),
      ],
      child: MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme.toThemeData(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(body: MixesScreen(theme: theme)),
      ),
    );
  }

  testWidgets('mixes tab renders cards without fetching anything', (
    tester,
  ) async {
    final audio = _FakeAudio();
    final requested = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) async {
          requested.add(mix.id);
          return const [_mixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(requested, isEmpty);
    expect(audio.started, isEmpty);
    expect(find.text('Миксы'), findsOneWidget);
    expect(find.text('Супермикс'), findsOneWidget);
    expect(find.text('Ваш вкус в одном потоке'), findsOneWidget);
    expect(find.text('Микс недели'), findsOneWidget);
    expect(find.text('Слушать'), findsOneWidget);
    expect(find.byKey(const ValueKey('mixes-refresh-button')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview and save are distinct actions on a narrow phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    final audio = _FakeAudio();
    final requests = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        storage: storage,
        loader: (mix) async {
          requests.add(mix.id);
          return const [_mixTrack, _secondMixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('mix-preview-weekly'));
    final more = find.byKey(const ValueKey('mix-more-weekly'));
    expect(
      find.descendant(of: preview, matching: find.text('Треки')),
      findsOneWidget,
    );
    expect(find.text('Треки микса'), findsOneWidget);
    expect(find.byKey(const ValueKey('mix-save-weekly')), findsNothing);
    expect(tester.getRect(preview).overlaps(tester.getRect(more)), isFalse);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(find.text('Mix Track'), findsOneWidget);
    expect(storage.getPlaylists(), isEmpty);
    expect(audio.started, isEmpty);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: preview, matching: find.text('2 трека')),
      findsOneWidget,
    );

    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('Скачать микс'), findsOneWidget);
    expect(find.text('Пересобрать микс'), findsOneWidget);
    await tester.tap(find.text('Сохранить в плейлисты'));
    await tester.pumpAndSettle();
    expect(storage.getPlaylists()['Микс недели']?.map((t) => t.id), [
      'mix-track-1',
      'mix-track-2',
    ]);
    expect(requests, ['weekly']);
    expect(audio.started, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text keeps preview and actions reachable', (tester) async {
    tester.view.physicalSize = const Size(320, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final audio = _FakeAudio();
    final requests = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        textScale: 1.6,
        loader: (mix) async {
          requests.add(mix.id);
          return const [_mixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('mix-preview-weekly'));
    await tester.ensureVisible(preview);
    await tester.pumpAndSettle();
    expect(preview.hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mix-more-weekly')));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await tester.tap(find.byKey(const ValueKey('mix-rebuild-weekly')));
    await tester.pumpAndSettle();
    expect(requests, ['weekly']);
    expect(audio.started, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a mix loads it on demand and starts playback', (
    tester,
  ) async {
    final audio = _FakeAudio();
    final completer = Completer<List<MediaTrack>>();
    final requested = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) {
          requested.add(mix.id);
          return completer.future;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mix-card-supermix')));
    await tester.pump();
    expect(requested, ['supermix']);
    expect(find.text('Подбираем треки…'), findsOneWidget);
    expect(audio.started, isEmpty);

    completer.complete(const [_mixTrack]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(audio.started.map((t) => t.id), ['mix-track-1']);
    expect(audio.lastContext, 'Супермикс');
    expect(find.text('Слушать'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty mix result shows a failure notice and plays nothing', (
    tester,
  ) async {
    final audio = _FakeAudio();
    await tester.pumpWidget(
      await harness(audio: audio, loader: (mix) async => const []),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mix-card-weekly')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(audio.started, isEmpty);
    expect(
      find.text('Не удалось собрать микс. Попробуйте ещё раз.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('themed mix uses its localized title as the playback context', (
    tester,
  ) async {
    final audio = _FakeAudio();
    final requested = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) async {
          requested.add(mix.id);
          return const [_mixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();

    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('mix-card-night')),
      220,
      scrollable: scrollable,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('mix-card-night')));
    await tester.pumpAndSettle();
    expect(find.text('Ночной драйв'), findsOneWidget);
    expect(find.text('Фонк и ночные трассы'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mix-card-night')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(requested, ['night']);
    expect(audio.lastContext, 'Ночной драйв');
    expect(audio.started.map((t) => t.id), ['mix-track-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('refresh drops cached mixes and rebuilds on the next tap', (
    tester,
  ) async {
    final audio = _FakeAudio();
    final requested = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) async {
          requested.add(mix.id);
          return const [_mixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mix-card-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(requested, ['supermix']);

    // Session cache: replaying the same mix does not refetch.
    await tester.tap(find.byKey(const ValueKey('mix-card-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(requested, ['supermix']);

    await tester.tap(find.byKey(const ValueKey('mixes-refresh-button')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('mix-card-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(requested, ['supermix', 'supermix']);
    expect(audio.started.map((t) => t.id), ['mix-track-1']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mix preview lists the mix tracks on demand without playing', (
    tester,
  ) async {
    final audio = _FakeAudio();
    final completer = Completer<List<MediaTrack>>();
    final requested = <String>[];
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) {
          requested.add(mix.id);
          return completer.future;
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mix-preview-supermix')), findsOneWidget);
    expect(find.byKey(const ValueKey('mix-preview-weekly')), findsOneWidget);
    expect(requested, isEmpty);

    await tester.tap(find.byKey(const ValueKey('mix-preview-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(requested, ['supermix']);
    expect(find.byKey(const ValueKey('mix-tracks-sheet')), findsOneWidget);
    expect(find.text('Подбираем треки…'), findsOneWidget);
    expect(audio.started, isEmpty);

    completer.complete(const [_mixTrack, _secondMixTrack]);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Mix Track'), findsOneWidget);
    expect(find.text('Artist A'), findsOneWidget);
    expect(find.text('3:00'), findsOneWidget);
    expect(find.text('Second Track'), findsOneWidget);
    expect(find.text('Artist B'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('mix-tracks-sheet')),
        matching: find.text('2 трека · 7 мин'),
      ),
      findsOneWidget,
    );
    expect(audio.started, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a preview row starts the mix from that track', (
    tester,
  ) async {
    final audio = _FakeAudio();
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) async => const [_mixTrack, _secondMixTrack],
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mix-preview-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 50));

    await tester.tap(find.byKey(const ValueKey('mix-track-1')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(audio.started.map((t) => t.id), ['mix-track-1', 'mix-track-2']);
    expect(audio.lastStartIndex, 1);
    expect(audio.lastContext, 'Супермикс');
    expect(tester.takeException(), isNull);
  });

  testWidgets('mix preview offers a retry when the mix comes back empty', (
    tester,
  ) async {
    final audio = _FakeAudio();
    var calls = 0;
    await tester.pumpWidget(
      await harness(
        audio: audio,
        loader: (mix) async {
          calls++;
          return calls == 1 ? const [] : const [_mixTrack];
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mix-preview-supermix')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 50));

    expect(
      find.text('Не удалось собрать микс. Попробуйте ещё раз.'),
      findsOneWidget,
    );
    expect(audio.started, isEmpty);

    await tester.tap(find.byKey(const ValueKey('mix-tracks-retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Mix Track'), findsOneWidget);
    expect(audio.started, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'main shell does no mix or recommendation work until the mixes tab is used',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'hook_onboarding_done': true,
        'hook_locale_code': 'ru',
      });
      final storage = LocalStorageService(
        await SharedPreferences.getInstance(),
      );
      final requested = <String>[];
      var recommendationCalls = 0;
      final audio = _FakeAudio();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            localStorageServiceProvider.overrideWithValue(storage),
            audioPlayerServiceProvider.overrideWithValue(audio),
            audioCacheManagerProvider.overrideWithValue(_EmptyCache()),
            youtubeAvailabilityProvider.overrideWith((ref) async => true),
            recommendationServiceProvider.overrideWithValue(
              _FakeRecommendation(() => recommendationCalls++),
            ),
            homeMixTracksLoaderProvider.overrideWithValue((mix) async {
              requested.add(mix.id);
              return const [_mixTrack];
            }),
          ],
          child: const HookApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Home tab at startup: no mix fetches, no recommendation passes.
      expect(requested, isEmpty);
      expect(recommendationCalls, 0);
      expect(find.text('Миксы'), findsOneWidget);
      expect(find.text('Супермикс'), findsNothing);

      // Mixes tab: the cards are painted, still nothing fetched.
      await tester.tap(find.text('Миксы'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Супермикс'), findsOneWidget);
      expect(requested, isEmpty);
      expect(recommendationCalls, 0);

      // Only a tap on a card starts the fetch.
      await tester.tap(find.byKey(const ValueKey('mix-card-supermix')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(requested, ['supermix']);
      expect(audio.started.map((t) => t.id), ['mix-track-1']);
      expect(audio.lastContext, 'Супермикс');
      expect(tester.takeException(), isNull);
    },
  );
}
