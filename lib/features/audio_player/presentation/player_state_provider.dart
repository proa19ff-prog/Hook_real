import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

import '../../extractor/models/media_track.dart';
import '../../extractor/stream_resolver.dart';
import '../../library/presentation/library_provider.dart';
import '../../lyrics/data/lyrics_client.dart';
import '../../lyrics/presentation/lyrics_preferences_provider.dart';
import '../../recommendations/home_mixes_service.dart';
import '../../recommendations/recommendation_service.dart';
import '../../theme_engine/data/theme_manager.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/audio_player_service.dart';

// Core Service Singletons
final streamResolverProvider = Provider<StreamResolver>((ref) {
  final resolver = StreamResolver(
    storage: ref.watch(localStorageServiceProvider),
  );
  ref.onDispose(() => resolver.dispose());
  return resolver;
});

final youtubeAvailabilityProvider = FutureProvider<bool>((ref) async {
  final resolver = ref.watch(streamResolverProvider);
  // The probe resolves a real YouTube track and can take seconds; keep the
  // first frame and local library reads ahead of it.
  await Future<void>.delayed(const Duration(milliseconds: 2500));
  return resolver.checkYouTubeAvailability();
});

final audioPlayerServiceProvider = Provider<AudioPlayerService>((ref) {
  final resolver = ref.watch(streamResolverProvider);
  final storageService = ref.watch(localStorageServiceProvider);
  final cacheManager = ref.watch(audioCacheManagerProvider);
  final service = AudioPlayerService(
    resolver: resolver,
    storageService: storageService,
    cacheManager: cacheManager,
  );
  service.initialize();
  ref.onDispose(() => service.dispose());
  return service;
});

final lyricsClientProvider = Provider<LyricsClient>((ref) {
  final client = LyricsClient();
  ref.onDispose(client.close);
  return client;
});

final hiddenSongsProvider = Provider<Set<String>>(
  (ref) => ref.watch(localStorageServiceProvider).getHiddenSongs(),
);

final recommendationServiceProvider = Provider<RecommendationService>((ref) {
  final storage = ref.watch(localStorageServiceProvider);
  final resolver = ref.watch(streamResolverProvider);
  return RecommendationService(storage: storage, resolver: resolver);
});

final homeMixesServiceProvider = Provider<HomeMixesService>((ref) {
  return HomeMixesService(ref.watch(recommendationServiceProvider));
});

/// Seam for tests: the mixes tab resolves cards through this function so a
/// widget test can stub it without a network stack.
typedef HomeMixTracksLoader = Future<List<MediaTrack>> Function(HomeMix mix);

final homeMixTracksLoaderProvider = Provider<HomeMixTracksLoader>((ref) {
  final service = ref.watch(homeMixesServiceProvider);
  return (mix) => service
      .mixTracks(mix)
      .timeout(const Duration(seconds: 25), onTimeout: () => const []);
});

/// Tracks for one mix card, fetched on demand when the card is tapped. Cached
/// for the session so replaying a mix never refetches, and keyed by mix id so
/// the weekly rotation is stable within the session.
final homeMixTracksProvider =
    FutureProvider.family<List<MediaTrack>, HomeMix>((ref, mix) {
  return ref.watch(homeMixTracksLoaderProvider)(mix);
});

// Theme Management Provider with Persistence
class ThemeNotifier extends StateNotifier<HookTheme> {
  final ThemeManager _manager;
  final Ref _ref;

  ThemeNotifier(this._manager, this._ref) : super(_manager.currentTheme);

  Future<void> init() async {
    try {
      final storage = _ref.read(localStorageServiceProvider);
      var savedThemeId = storage.getSavedThemeId();
      final savedCustomJson = storage.getSavedCustomThemeJson();
      await _manager.initialize(
        savedThemeId: savedThemeId,
        savedCustomJson: savedCustomJson,
      );
      // One-time move to OLED Monolith as the default. Later choices persist.
      if (!storage.oledDefaultApplied) {
        savedThemeId = ThemeManager.defaultThemeId;
        _manager.setActiveTheme(savedThemeId);
        await storage.saveThemeId(savedThemeId);
        await storage.markOledDefaultApplied();
      }
      state = _manager.currentTheme;
    } catch (_) {
      await _manager.initialize();
      state = _manager.currentTheme;
    }
  }

  void setTheme(String themeId) {
    _manager.setActiveTheme(themeId);
    state = _manager.currentTheme;
    try {
      final storage = _ref.read(localStorageServiceProvider);
      storage.saveThemeId(themeId);
    } catch (_) {}
  }

  void importJson(String jsonString) {
    final imported = _manager.importThemeFromJson(jsonString);
    if (imported != null) {
      state = imported;
      try {
        final storage = _ref.read(localStorageServiceProvider);
        storage.saveThemeId(imported.id);
        storage.saveCustomThemeJson(jsonString);
      } catch (_) {}
    }
  }

  List<HookTheme> get availableThemes => _manager.availableThemes;
}

final themeProvider = StateNotifierProvider<ThemeNotifier, HookTheme>((ref) {
  final manager = ThemeManager();
  final notifier = ThemeNotifier(manager, ref);
  notifier.init();
  return notifier;
});

// Playback Streams
final playerStateStreamProvider = StreamProvider<PlayerState>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.playerStateStream;
});

final positionStreamProvider = StreamProvider<Duration>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.positionStream;
});

final durationStreamProvider = StreamProvider<Duration?>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.durationStream;
});

/// How far the buffer has filled. Drawn as a separate faint layer behind the
/// played part so seeking shows what is already downloaded.
final bufferedPositionStreamProvider = StreamProvider<Duration>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.bufferedPositionStream;
});

final playbackErrorProvider = StreamProvider<AudioPlaybackError?>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.errorStream;
});

final _resolvedDurationStreamProvider = StreamProvider<Duration?>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  try {
    return service.resolvedDurationStream;
  } on UnimplementedError {
    return const Stream<Duration?>.empty();
  }
});

/// Actual recording duration resolved by the player when available, falling
/// back to the catalog track duration until playback loads.
final resolvedTrackDurationProvider = Provider<Duration?>((ref) {
  final streamed = ref.watch(_resolvedDurationStreamProvider).valueOrNull;
  if (streamed != null && streamed > Duration.zero) return streamed;
  final service = ref.watch(audioPlayerServiceProvider);
  try {
    final cached = service.resolvedDuration;
    if (cached != null && cached > Duration.zero) return cached;
  } on UnimplementedError {
    // Test fakes only stub members exercised by each test.
  }
  return ref.watch(currentTrackProvider)?.duration;
});

/// Picks the recording duration used to match and cache lyrics: avoids a
/// redundant re-query when catalog and stream durations match within 1 s.
Duration effectiveLyricsDuration(MediaTrack track, Duration? resolved) {
  if (resolved == null || resolved <= Duration.zero) return track.duration;
  if ((resolved.inSeconds - track.duration.inSeconds).abs() <= 1) {
    return track.duration;
  }
  return resolved;
}

final _playbackSourceStreamProvider = StreamProvider<TrackSource?>((ref) {
  return ref.watch(audioPlayerServiceProvider).playbackSourceStream;
});

/// The provider actually serving audio, which may differ from the catalog.
final playbackSourceProvider = Provider<TrackSource?>((ref) {
  ref.watch(_playbackSourceStreamProvider);
  return ref.watch(audioPlayerServiceProvider).playbackSource;
});

// State Notifier for Current Track & Queue
class QueueNotifier extends StateNotifier<List<MediaTrack>> {
  final AudioPlayerService _service;
  final Ref? _ref;
  late final StreamSubscription<int> _queueSubscription;

  QueueNotifier(this._service, [this._ref]) : super(_service.trackQueue) {
    // Radio may extend the queue asynchronously after the user presses play.
    // Mirror every service mutation so queue sheets and shared track rows stay
    // in sync instead of showing the initial one-track seed forever.
    _queueSubscription = _service.queueChanges.listen((_) {
      if (mounted) state = _service.trackQueue;
    });
  }

  @override
  void dispose() {
    _queueSubscription.cancel();
    super.dispose();
  }

  Future<void> playTrack(MediaTrack track) async {
    await _service.setQueue([track]);
    if (mounted) state = _service.trackQueue;
  }

  Future<void> playQueue(List<MediaTrack> tracks, {int startIndex = 0}) async {
    await _service.setQueue(tracks, startIndex: startIndex);
    if (mounted) state = _service.trackQueue;
  }

  Future<void> startWave(MediaTrack track) async {
    await _service.startWave(track);
    if (mounted) state = _service.trackQueue;
  }

  Future<void> playRandom() async {
    final ref = _ref;
    final pool = <MediaTrack>[];
    if (ref != null) {
      final favorites = ref.read(favoritesProvider);
      final history = ref.read(historyProvider);
      pool.addAll(favorites);
      pool.addAll(history);

      final remote = ref.read(streamResolverProvider).remoteSource;
      if (pool.isEmpty && remote != null) {
        try {
          final popular = await remote
              .popular(limit: 25)
              .timeout(const Duration(seconds: 8));
          pool.addAll(popular);
        } catch (_) {}
      }

      if (pool.isEmpty) {
        try {
          final recs = await ref
              .read(recommendationServiceProvider)
              .getPersonalizedRecommendations(limit: 30)
              .timeout(const Duration(seconds: 10));
          pool.addAll(recs);
        } catch (_) {}
      }
    }

    final current = _service.currentTrack;
    final hidden = ref?.read(localStorageServiceProvider).getHiddenSongs();
    if (hidden != null && hidden.isNotEmpty) {
      pool.removeWhere((track) => hidden.contains(RecommendationService.songKey(track)));
    }
    final chosen = pickRandomTrack(pool, current: current);
    if (chosen != null) {
      await startWave(chosen);
    }
  }

  Future<void> playAt(int index) async {
    await _service.playAt(index);
    if (mounted) state = _service.trackQueue;
  }

  void addToQueue(MediaTrack track) {
    _service.addToQueue(track);
    state = _service.trackQueue;
  }

  void playNext(MediaTrack track) {
    _service.playNext(track);
    state = _service.trackQueue;
  }

  /// Stops playback and clears the queue/track so the dock disappears.
  Future<void> dismiss() async {
    await _service.dismissPlayback();
    if (mounted) state = _service.trackQueue;
  }

  MediaTrack? get currentTrack => _service.currentTrack;
}

final queueProvider = StateNotifierProvider<QueueNotifier, List<MediaTrack>>((
  ref,
) {
  final service = ref.watch(audioPlayerServiceProvider);
  return QueueNotifier(service, ref);
});

final queueChangesProvider = StreamProvider<int>((ref) {
  return ref.watch(audioPlayerServiceProvider).queueChanges;
});

final waveActiveProvider = Provider<bool>((ref) {
  ref.watch(queueChangesProvider);
  return ref.watch(audioPlayerServiceProvider).waveActive;
});

final playbackContextProvider = Provider<String?>((ref) {
  ref.watch(queueChangesProvider);
  return ref.watch(audioPlayerServiceProvider).playbackContext;
});

final _currentTrackStreamProvider = StreamProvider<MediaTrack?>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return service.currentTrackStream;
});

/// The cross-device "continue listening" snapshot. Re-reads when the local
/// player changes track (a local start supersedes the hint) and after syncs
/// invalidate it.
final resumeStateProvider = FutureProvider<Map<String, dynamic>?>((ref) async {
  ref.watch(currentTrackProvider);
  return ref.watch(localStorageServiceProvider).getResumeState();
});

// Current Playing Track Provider. Only rebuilds dependants when the track
// itself changes, not on every buffering/playing state event.
final currentTrackProvider = Provider<MediaTrack?>((ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  return ref.watch(_currentTrackStreamProvider).valueOrNull ??
      service.currentTrack;
});

/// True while the selected track is being resolved or buffered.
final isTrackLoadingProvider = Provider<bool>((ref) {
  final state = ref.watch(playerStateStreamProvider).valueOrNull;
  final track = ref.watch(currentTrackProvider);
  if (track == null) return false;
  final error = ref.watch(playbackErrorProvider).valueOrNull;
  if (error != null && error.track == track) return false;
  final processing = state?.processingState;
  return processing == null ||
      processing == ProcessingState.idle ||
      processing == ProcessingState.loading ||
      processing == ProcessingState.buffering;
});

final isPlayingProvider = Provider<bool>((ref) {
  return ref.watch(playerStateStreamProvider).valueOrNull?.playing ?? false;
});

// Synchronized Lyrics Provider (reactively fetches when current track,
// resolved recording duration, or preferred lyrics source changes)
final trackLyricsProvider = FutureProvider<LyricsResult?>((ref) async {
  final track = ref.watch(currentTrackProvider);
  if (track == null) return null;

  final trackId = lyricsTrackIdOf(track);
  final defaultSource = ref.watch(lyricsDefaultSourceProvider);
  final trackOverride = ref.watch(
    trackLyricsSourcesProvider.select((map) => map[trackId]),
  );
  final preferredSource = trackOverride ?? defaultSource;

  final resolvedDuration = ref.watch(resolvedTrackDurationProvider);
  final queryDuration = effectiveLyricsDuration(track, resolvedDuration);
  final lyrics = ref.watch(lyricsClientProvider);
  return await lyrics.fetchLyrics(
    trackName: track.title,
    artistName: track.artist,
    duration: queryDuration,
    trackKey: trackId,
    source: preferredSource,
  );
});

/// Warms the lyrics cache in the background when the playing track (or its
/// resolved recording duration) changes, so opening the fullscreen player or
/// the lyrics view shows the text immediately instead of starting a fetch.
///
/// Driven by `ref.watch` rather than a `ref.listen` callback: listener
/// callbacks run synchronously inside the dependency's notification, and
/// reading providers from there can re-enter a flush that is still iterating
/// its dependencies (Riverpod 2.6 throws a ConcurrentModificationError).
final lyricsPrefetchProvider = Provider<void>((ref) {
  final track = ref.watch(currentTrackProvider);
  if (track == null) return;
  final resolved = ref.watch(resolvedTrackDurationProvider);
  final trackId = lyricsTrackIdOf(track);
  final trackOverride = ref.read(trackLyricsSourcesProvider)[trackId];
  final LyricsSourcePreference preferredSource =
      trackOverride ?? ref.read(lyricsDefaultSourceProvider);
  final queryDuration = effectiveLyricsDuration(track, resolved);
  unawaited(
    ref
        .read(lyricsClientProvider)
        .fetchLyrics(
          trackName: track.title,
          artistName: track.artist,
          duration: queryDuration,
          trackKey: trackId,
          source: preferredSource,
        )
        .then<void>((_) {}, onError: (Object _) {}),
  );
});

/// Picks one random track from a personalized pool, skipping the track that
/// is playing right now and the ones the die rolled lately. When everything
/// is excluded the plain pool is used, so the button never dead-ends; null
/// means the pool itself was empty.
MediaTrack? pickRandomTrack(
  List<MediaTrack> pool, {
  MediaTrack? current,
  Set<String> avoidKeys = const {},
  Random? random,
}) {
  if (pool.isEmpty) return null;
  String keyOf(MediaTrack track) => '${track.source.name}:${track.id}';
  final currentKey = current == null ? null : keyOf(current);
  final candidates = [
    for (final track in pool)
      if (keyOf(track) != currentKey && !avoidKeys.contains(keyOf(track)))
        track,
  ];
  final options = candidates.isNotEmpty ? candidates : pool;
  final dice = random ?? Random();
  return options[dice.nextInt(options.length)];
}
