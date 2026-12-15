import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/models/resolved_stream.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:just_audio/just_audio.dart';

MediaTrack _track(String id) => MediaTrack(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  duration: const Duration(seconds: 158),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

class _FakePlayer extends AudioPlayer {
  final states = StreamController<PlayerState>.broadcast();
  final events = StreamController<PlaybackEvent>.broadcast();
  final loaded = <Uri>[];
  bool active = false;

  @override
  bool get playing => active;

  @override
  ProcessingState get processingState => ProcessingState.ready;

  @override
  Stream<PlayerState> get playerStateStream => states.stream;

  @override
  Stream<PlaybackEvent> get playbackEventStream => events.stream;

  @override
  Future<Duration?> setAudioSource(
    AudioSource source, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    final uri = (source as UriAudioSource).uri;
    loaded.add(uri);
    if (uri.path.contains('/bad')) {
      throw const HttpException('blocked source');
    }
    return const Duration(seconds: 158);
  }

  @override
  Future<void> play() async {
    active = true;
  }

  @override
  Future<void> pause() async {
    active = false;
  }

  @override
  Future<void> stop() async {
    active = false;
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
  _StubResolver() : super(additionalSources: []);

  @override
  Future<ResolvedStream?> resolveStream(MediaTrack track) async {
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('auto-advance skips tracks that cannot be played', () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final errors = <AudioPlaybackError?>[];
    final subscription = service.errorStream.listen(errors.add);
    addTearDown(subscription.cancel);

    await service.setQueue([
      _track('good0'),
      _track('bad1'),
      _track('bad2'),
      _track('good3'),
    ]);
    expect(service.currentTrack?.id, 'good0');

    player.states.add(PlayerState(false, ProcessingState.completed));
    await _settleUntil(
      () => service.currentTrack?.id == 'good3' && player.playing,
    );

    expect(service.currentIndex, 3);
    expect(player.loaded.last.path, '/good3');
    expect(errors.whereType<AudioPlaybackError>(), isEmpty);
  });

  test('auto-advance reports an error after three failed skips in a row',
      () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final errors = <AudioPlaybackError?>[];
    final subscription = service.errorStream.listen(errors.add);
    addTearDown(subscription.cancel);

    await service.setQueue([
      _track('good0'),
      _track('bad1'),
      _track('bad2'),
      _track('bad3'),
      _track('bad4'),
      _track('good5'),
    ]);
    player.states.add(PlayerState(false, ProcessingState.completed));
    await _settleUntil(
      () => errors.whereType<AudioPlaybackError>().isNotEmpty,
    );

    expect(errors.whereType<AudioPlaybackError>().single.track.id, 'bad4');
    expect(service.currentTrack, isNull);
    expect(player.loaded.where((uri) => uri.path == '/good5'), isEmpty);
  });

  test('a manual tap on an unplayable track still reports its error',
      () async {
    final player = _FakePlayer();
    final service = AudioPlayerService(
      player: player,
      resolver: _StubResolver(),
      cacheManager: _NoCache(),
    );
    addTearDown(service.dispose);
    final errors = <AudioPlaybackError?>[];
    final subscription = service.errorStream.listen(errors.add);
    addTearDown(subscription.cancel);

    await service.setQueue([
      _track('good0'),
      _track('bad1'),
      _track('good2'),
    ]);
    await service.playTrack(_track('bad1'));
    await _settleUntil(
      () => errors.whereType<AudioPlaybackError>().isNotEmpty,
    );

    expect(errors.whereType<AudioPlaybackError>().single.track.id, 'bad1');
    expect(service.currentTrack, isNull);
    expect(player.loaded.where((uri) => uri.path == '/good2'), isEmpty);
  });
}
