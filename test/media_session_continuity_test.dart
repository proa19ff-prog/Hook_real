import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' as audio_service;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/models/resolved_stream.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaTrack _track(String id) => MediaTrack(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  duration: const Duration(seconds: 158),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

/// Models the state transitions just_audio emits on a real device: `stop()`
/// drops to idle, and `play()` flips the playing flag afterwards.
class _FakePlayer extends AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  final events = StreamController<PlaybackEvent>.broadcast();
  final loaded = <Uri>[];
  Duration testPosition = Duration.zero;
  @override
  Duration get position => testPosition;
  bool _playing = false;
  ProcessingState _processing = ProcessingState.idle;

  @override
  bool get playing => _playing;

  @override
  ProcessingState get processingState => _processing;

  @override
  Stream<PlayerState> get playerStateStream => states.stream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => events.stream;

  void _emit() => states.add(PlayerState(_playing, _processing));

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    loaded.add((source as UriAudioSource).uri);
    // just_audio replaces the playback event with a fresh idle one before
    // it starts loading the new source.
    _processing = ProcessingState.idle;
    _emit();
    _processing = ProcessingState.loading;
    _emit();
    await Future<void>.delayed(Duration.zero);
    _processing = ProcessingState.ready;
    _emit();
    return const Duration(seconds: 158);
  }

  @override
  Future<void> play() async {
    if (_playing) return;
    // Like just_audio, flipping the playing flag does not touch the
    // processing state: play() on an idle player emits (playing, idle).
    _playing = true;
    _emit();
  }

  @override
  Future<void> pause() async {
    if (!_playing) return;
    _playing = false;
    _emit();
  }

  @override
  Future<void> stop() async {
    _playing = false;
    _processing = ProcessingState.idle;
    _emit();
  }

  void complete() {
    _processing = ProcessingState.completed;
    _emit();
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<void> dispose() async {
    await states.close();
    await events.close();
    await super.dispose();
  }
}

class _StubResolver extends StreamResolver {
  _StubResolver({this.gate, this.gateTrackId}) : super(additionalSources: []);

  final Future<void>? gate;
  final String? gateTrackId;

  @override
  Future<ResolvedStream?> resolveStream(MediaTrack track) async {
    if (gate != null && (gateTrackId == null || track.id == gateTrackId)) {
      await gate;
    }
    if (track.id.startsWith('bad')) {
      throw StateError('source unavailable');
    }
    return ResolvedStream(
      'https://audio.example/${track.id}',
      source: track.source,
    );
  }

  @override
  Future<ResolvedStream?> resolveDownloadStream(MediaTrack track) async =>
      null;

  @override
  Future<List<MediaTrack>> relatedTracks(
    MediaTrack seed, {
    int limit = 20,
  }) async => const [];

  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async => const [];
}

class _NoCache extends AudioCacheManager {
  @override
  Future<String?> getLocalCachedUrl(String cacheKey) async => null;

  @override
  Future<File?> downloadTrack(
    MediaTrack track,
    String streamUrl, {
    String? cacheKey,
    Map<String, String>? headers,
    String? fileExtension,
    CancelToken? cancelToken,
    void Function(double progress)? onProgress,
  }) async => null;
}

Future<void> _settleUntil(bool Function() done) async {
  for (var i = 0; i < 400 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  expect(done(), isTrue);
}

bool _sessionStayedAlive(List<audio_service.PlaybackState> states) => states
    .every((state) => state.playing)
    && states.every(
      (state) =>
          state.processingState != audio_service.AudioProcessingState.idle,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final shuffle in [false, true]) {
    test('${shuffle ? 'shuffle' : 'repeat all'} stays in the queue at its end', () async {
      final player = _FakePlayer();
      final service = AudioPlayerService(
        player: player, resolver: _StubResolver(), cacheManager: _NoCache(),
      );
      addTearDown(service.dispose);
      await service.setQueue([_track('first'), _track('last')], startIndex: 1);
      // A short queue is already warming up an automatic radio continuation.
      expect(service.waveActive, isTrue);
      if (shuffle) {
        service.toggleShuffle();
      } else {
        service.toggleLoopMode();
      }
      await service.next(auto: true);
      expect(service.currentTrack?.id, 'first');
      expect(service.waveActive, isFalse);
      expect(service.trackQueue.map((track) => track.id), ['first', 'last']);
    });
  }

  test('resume checkpoints continue after a pause outlasts their timer', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = await LocalStorageService.create();
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player, resolver: _StubResolver(), cacheManager: _NoCache(),
      storageService: storage,
    );
    addTearDown(service.dispose);
    late void Function() tick;
    await runZoned(() async {
      await service.setQueue([_track('first'), _track('second')]);
      player.testPosition = const Duration(seconds: 21);
      tick();
      expect(storage.getResumeState()?['positionMs'], 21000);
      await service.pause();
      tick();
      await service.play();
      player.testPosition = const Duration(seconds: 61);
      tick();
      expect(storage.getResumeState()?['positionMs'], 61000);
    }, zoneSpecification: ZoneSpecification(
      createPeriodicTimer: (self, parent, zone, period, callback) {
        final timer = parent.createPeriodicTimer(zone, period, callback);
        if (period == const Duration(seconds: 15)) {
          tick = () { if (timer.isActive) callback(timer); };
        }
        return timer;
      },
    ));
  });

  test('switching tracks never ends the media session in between', () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final history = <audio_service.PlaybackState>[];
    final subscription = service.playbackState.listen(history.add);
    addTearDown(subscription.cancel);

    await service.setQueue([_track('first'), _track('second')]);
    await _settleUntil(
      () => player.playing && service.playbackState.valueOrNull?.playing == true,
    );
    final mark = history.length;

    await service.next();
    await _settleUntil(
      () =>
          player.playing &&
          player.loaded.isNotEmpty &&
          player.loaded.last.path == '/second',
    );

    final during = history.sublist(mark);
    expect(during, isNotEmpty);
    expect(
      _sessionStayedAlive(during),
      isTrue,
      reason:
          'a paused or idle state lets Android drop the foreground service: '
          '${during.map((s) => '${s.playing}/${s.processingState}').toList()}',
    );
    expect(
      service.playbackState.value.processingState,
      audio_service.AudioProcessingState.ready,
    );
  });

  test('auto-skip after a failed track keeps the media session alive',
      () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final history = <audio_service.PlaybackState>[];
    final subscription = service.playbackState.listen(history.add);
    addTearDown(subscription.cancel);

    await service.setQueue([
      _track('good0'),
      _track('bad1'),
      _track('good2'),
    ]);
    await _settleUntil(() => player.playing);
    final mark = history.length;

    player.complete();
    await _settleUntil(
      () =>
          service.currentTrack?.id == 'good2' &&
          player.playing &&
          player.loaded.isNotEmpty &&
          player.loaded.last.path == '/good2',
    );

    final during = history.sublist(mark);
    expect(during, isNotEmpty);
    expect(
      _sessionStayedAlive(during),
      isTrue,
      reason:
          'an auto-skip runs in the background and must not restart the FGS: '
          '${during.map((s) => '${s.playing}/${s.processingState}').toList()}',
    );
  });

  test('a final playback failure ends the media session honestly', () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final history = <audio_service.PlaybackState>[];
    final subscription = service.playbackState.listen(history.add);
    addTearDown(subscription.cancel);

    await service.setQueue([
      _track('good0'),
      _track('bad1'),
      _track('bad2'),
      _track('bad3'),
      _track('bad4'),
      _track('good5'),
    ]);
    await _settleUntil(() => player.playing);

    player.complete();
    await _settleUntil(() => service.currentTrack == null);
    await _settleUntil(
      () =>
          service.playbackState.value.playing == false &&
          service.playbackState.value.processingState ==
              audio_service.AudioProcessingState.idle,
    );

    expect(player.playing, isFalse);
    expect(player.loaded.where((uri) => uri.path == '/good5'), isEmpty);
  });

  test(
      'play pressed from the system while the next track resolves keeps the session alive',
      () async {
    final gate = Completer<void>();
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(gate: gate.future, gateTrackId: 'second'),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final history = <audio_service.PlaybackState>[];
    final subscription = service.playbackState.listen(history.add);
    addTearDown(subscription.cancel);

    await service.setQueue([_track('first'), _track('second')]);
    await _settleUntil(() => player.playing && player.loaded.isNotEmpty);
    final mark = history.length;

    final switching = service.next();
    await _settleUntil(() => player.processingState == ProcessingState.idle);
    // The notification still shows a pause control during the switch, so the
    // system can send play while the next stream is being resolved.
    await service.play();
    gate.complete();
    await switching;
    await _settleUntil(
      () =>
          player.playing &&
          player.loaded.isNotEmpty &&
          player.loaded.last.path == '/second',
    );

    final during = history.sublist(mark);
    expect(during, isNotEmpty);
    expect(
      _sessionStayedAlive(during),
      isTrue,
      reason:
          'play during the resolve gap must not publish idle: '
          '${during.map((s) => '${s.playing}/${s.processingState}').toList()}',
    );
    expect(service.currentTrack?.id, 'second');
  });

  test('pausing while a track is still loading pauses the media session',
      () async {
    final gate = Completer<void>();
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(gate: gate.future),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final history = <audio_service.PlaybackState>[];
    final subscription = service.playbackState.listen(history.add);
    addTearDown(subscription.cancel);

    final playing = service.playTrack(_track('first'));
    await _settleUntil(
      () => service.playbackState.valueOrNull?.playing == true,
    );

    await service.pause();
    expect(service.playbackState.value.playing, isFalse);

    gate.complete();
    await playing;
    expect(player.playing, isFalse);
    expect(service.playbackState.value.playing, isFalse);
  });
}
