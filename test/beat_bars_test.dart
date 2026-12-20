import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/core/ui/hook_icons.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/beat_bars.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/audio_player/presentation/spotify_track_tile.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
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

const _track = MediaTrack(
  id: 'dynasty',
  title: 'ДИНАСТИЯ',
  artist: 'VILLIAN и madk1d',
  duration: Duration(minutes: 2, seconds: 58),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

List<double> _values(BeatBarsSimulation sim) => [
  for (final bar in sim.bars) bar.value,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BeatBarsSimulation', () {
    test('opens on the kick pattern', () {
      final sim = BeatBarsSimulation();
      sim.step(0.01);
      expect(sim.bars[0].target, inInclusiveRange(0.78, 0.98));
      expect(sim.bars[1].target, greaterThanOrEqualTo(0.58));
      expect(sim.bars[2].target, closeTo(0.62 * 0.74, 1e-9));
    });

    test('snare lands on the fourth 16th step and a hat follows', () {
      final sim = BeatBarsSimulation();
      final subStep = 60 / (BeatBarsSimulation.bpm * 4);
      var t = 0.0;
      while (t < subStep * 4 + 1e-9) {
        sim.step(0.0026);
        t += 0.0026;
      }
      expect(sim.bars[1].target, inInclusiveRange(0.88, 1.0));
      expect(sim.bars[2].target, inInclusiveRange(0.68, 0.94));
      expect(sim.bars[0].target, inInclusiveRange(0.45, 0.63));

      while (t < subStep * 5 + 1e-9) {
        sim.step(0.0026);
        t += 0.0026;
      }
      expect(sim.bars[2].target, inInclusiveRange(0.48, 0.9));
    });

    test('same seed gives identical motion', () {
      final a = BeatBarsSimulation(seed: 7);
      final b = BeatBarsSimulation(seed: 7);
      for (var i = 0; i < 120; i++) {
        a.step(0.016);
        b.step(0.016);
      }
      expect(_values(a), _values(b));
    });

    test('values stay finite and clamped across a long run', () {
      final sim = BeatBarsSimulation();
      for (var i = 0; i < 600; i++) {
        sim.step(0.05);
        for (final bar in sim.bars) {
          expect(bar.value.isFinite, isTrue);
          expect(bar.value, inInclusiveRange(0.12, 1.0));
          expect(bar.velocity.isFinite, isTrue);
        }
      }
    });

    test('resetBeat restarts the pattern from the kick', () {
      final sim = BeatBarsSimulation();
      for (var i = 0; i < 40; i++) {
        sim.step(0.031);
      }
      expect(sim.bars[0].target, lessThan(0.78));
      sim.resetBeat();
      sim.step(0.01);
      expect(sim.bars[0].target, inInclusiveRange(0.78, 0.98));
    });

    test('settle springs the bars back to rest heights', () {
      final sim = BeatBarsSimulation();
      for (var i = 0; i < 10; i++) {
        sim.step(0.05);
      }
      var settled = false;
      for (var i = 0; i < 200 && !settled; i++) {
        settled = sim.settle(0.016);
      }
      expect(settled, isTrue);
      for (var i = 0; i < sim.bars.length; i++) {
        expect(
          sim.bars[i].value,
          closeTo(BeatBarsSimulation.restHeights[i], 0.01),
        );
      }
    });

    test('snapToRest zeroes velocity at the rest heights', () {
      final sim = BeatBarsSimulation();
      for (var i = 0; i < 20; i++) {
        sim.step(0.03);
      }
      sim.snapToRest();
      for (var i = 0; i < sim.bars.length; i++) {
        expect(sim.bars[i].value, BeatBarsSimulation.restHeights[i]);
        expect(sim.bars[i].velocity, 0);
      }
    });
  });

  group('BeatBars widget', () {
    BeatBarsPainter painterOf(WidgetTester tester) {
      final paint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(BeatBars),
          matching: find.byType(CustomPaint),
        ),
      );
      return paint.painter! as BeatBarsPainter;
    }

    Widget host(Widget child) =>
        MaterialApp(home: Scaffold(body: Center(child: child)));

    testWidgets('ticks only while playing and rests when paused', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const BeatBars(playing: true, color: Colors.white)),
      );
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final painter = painterOf(tester);
      final before = _values(painter.simulation);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(_values(painter.simulation), isNot(before));

      await tester.pumpWidget(
        host(const BeatBars(playing: false, color: Colors.white)),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.transientCallbackCount, 0);
      final rested = _values(painterOf(tester).simulation);
      expect(rested, BeatBarsSimulation.restHeights);
      final fade = tester.widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(BeatBars),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(fade.opacity, BeatBars.pausedOpacity);

      await tester.pumpWidget(
        host(const BeatBars(playing: true, color: Colors.white)),
      );
      await tester.pump();
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final fadeIn = tester.widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(BeatBars),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(fadeIn.opacity, 1.0);
    });

    testWidgets('reduced motion keeps the bars static', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: const Scaffold(
              body: Center(
                child: BeatBars(playing: true, color: Colors.white),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.binding.transientCallbackCount, 0);
      expect(
        _values(painterOf(tester).simulation),
        BeatBarsSimulation.restHeights,
      );
    });
  });

  group('track tile indicator', () {
    late LocalStorageService storage;
    final theme = HookTheme.fromJson({});

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = LocalStorageService(await SharedPreferences.getInstance());
    });

    Widget wrap({
      required bool playing,
      bool loading = false,
      bool disableAnimations = false,
    }) => ProviderScope(
      overrides: [
        localStorageServiceProvider.overrideWithValue(storage),
        audioPlayerServiceProvider.overrideWithValue(_Audio()),
        audioCacheManagerProvider.overrideWithValue(_Cache()),
        currentTrackProvider.overrideWithValue(_track),
        isPlayingProvider.overrideWithValue(playing),
        isTrackLoadingProvider.overrideWithValue(loading),
      ],
      child: MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme.toThemeData(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: SpotifyTrackTile(theme: theme, track: _track),
        ),
      ),
    );

    testWidgets('playing current track shows the animated bars over artwork', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(playing: true));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(BeatBars), findsOneWidget);
      expect(find.byIcon(HookIcons.waveform), findsNothing);
      expect(find.byIcon(HookIcons.pause), findsNothing);
      expect(tester.binding.transientCallbackCount, greaterThan(0));

      await tester.pumpWidget(wrap(playing: false));
      await tester.pumpAndSettle();
      expect(find.byType(BeatBars), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.byIcon(HookIcons.waveform), findsNothing);
      expect(find.byIcon(HookIcons.pause), findsNothing);
      final fade = tester.widget<AnimatedOpacity>(
        find.descendant(
          of: find.byType(BeatBars),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(fade.opacity, BeatBars.pausedOpacity);
      expect(tester.takeException(), isNull);
    });

    testWidgets('loading and reduced motion fall back to the static icons', (
      tester,
    ) async {
      await tester.pumpWidget(wrap(playing: true, loading: true));
      await tester.pump();
      expect(find.byType(BeatBars), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.pumpWidget(wrap(playing: true, disableAnimations: true));
      await tester.pump();
      expect(find.byType(BeatBars), findsNothing);
      expect(find.byIcon(HookIcons.waveform), findsOneWidget);

      await tester.pumpWidget(wrap(playing: false, disableAnimations: true));
      await tester.pump();
      expect(find.byType(BeatBars), findsNothing);
      final dimmed = tester.widget<Icon>(find.byIcon(HookIcons.waveform));
      expect(dimmed.color!.a, closeTo(BeatBars.pausedOpacity, 0.01));
      expect(find.byIcon(HookIcons.pause), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
