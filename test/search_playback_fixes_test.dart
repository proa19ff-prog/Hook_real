import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/models/resolved_stream.dart';
import 'package:hook/features/extractor/soundcloud/soundcloud_extractor.dart';
import 'package:hook/features/extractor/sources/remote_resolver_source.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';
import 'package:hook/features/extractor/stream_resolver.dart';

import 'support/fake_music_sources.dart';

Map<String, dynamic> _searchJson(List<Map<String, dynamic>> items) => {
  'contents': {
    'twoColumnSearchResultsRenderer': {
      'primaryContents': {
        'sectionListRenderer': {
          'contents': [
            {
              'itemSectionRenderer': {'contents': items},
            },
          ],
        },
      },
    },
  },
};

Map<String, dynamic> _ytmItem({
  required String videoId,
  required String title,
  required String subtitle,
  String? playsColumn,
}) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': videoId},
    'flexColumns': [
      {
        'musicResponsiveListItemFlexColumnRenderer': {
          'text': {
            'runs': [
              {'text': title},
            ],
          },
        },
      },
      {
        'musicResponsiveListItemFlexColumnRenderer': {
          'text': {
            'runs': [
              {'text': subtitle},
            ],
          },
        },
      },
      if (playsColumn != null) ...[
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {'text': playsColumn},
              ],
            },
          },
        },
        {
          'musicResponsiveListItemFlexColumnRenderer': {
            'text': {
              'runs': [
                {'text': 'Красивое Зло'},
              ],
            },
          },
        },
      ],
    ],
  },
};

const _scTrack = MediaTrack(
  id: 'sc-1',
  title: 'Sunflower',
  artist: 'Post Malone & Swae Lee',
  duration: Duration(seconds: 158),
  artworkUrl: '',
  source: TrackSource.soundcloud,
  streamUrl: 'https://soundcloud.com/artist/sunflower',
);

const _ytTrack = MediaTrack(
  id: 'yt-1',
  title: 'Sunflower',
  artist: 'Post Malone & Swae Lee',
  duration: Duration(seconds: 158),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
);

class _NoRefreshSoundCloud extends FakeSoundCloud {
  _NoRefreshSoundCloud({super.onResolve});

  @override
  Future<String?> refreshClientId() async => null;
}

class _FailingAdapter implements HttpClientAdapter {
  _FailingAdapter(this.onRequest);
  final void Function(RequestOptions request) onRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    onRequest(options);
    throw DioException(
      requestOptions: options,
      type: DioExceptionType.connectionError,
      message: 'connection reset',
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('YouTube Music play counts', () {
    test('parseMusicSearch reads the popularity counter column', () {
      final tracks = YouTubeInnertube.parseMusicSearch(
        _searchJson([
          _ytmItem(
            videoId: 'p-LBiCtzXu0',
            title: 'ДИНАСТИЯ',
            subtitle: 'VILLIAN и madk1d • Красивое Зло • 2:31',
            playsColumn: '30 млн прослушиваний',
          ),
          _ytmItem(
            videoId: 'aaaaaaaaaaa',
            title: 'A',
            subtitle: 'Artist • Album • 3:00',
            playsColumn: '1,2 тыс. прослушиваний',
          ),
          _ytmItem(
            videoId: 'bbbbbbbbbbb',
            title: 'B',
            subtitle: 'Artist • Album • 3:00',
            playsColumn: '988 прослушиваний',
          ),
          _ytmItem(
            videoId: 'ccccccccccc',
            title: 'C',
            subtitle: 'Artist • Album • 3:00',
            playsColumn: '2.3M plays',
          ),
          _ytmItem(
            videoId: 'ddddddddddd',
            title: 'D',
            subtitle: 'Artist • Album • 3:00',
          ),
        ]),
      );

      expect(tracks.map((track) => track.playbackCount).toList(), [
        30000000,
        1200,
        988,
        2300000,
        0,
      ]);
      expect(tracks.first.artist, 'VILLIAN и madk1d');
      expect(tracks.first.album, 'Красивое Зло');
      expect(
        tracks.first.duration,
        const Duration(minutes: 2, seconds: 31),
      );
    });

    test('popular upload outranks catalog noise once plays are known',
        () async {
      const noise = MediaTrack(
        id: 'sp_1',
        title: 'Династия',
        artist: 'Владимир Трошин',
        duration: Duration(seconds: 180),
        artworkUrl: '',
        source: TrackSource.spotify,
      );
      final wanted = _ytmItemTrack(playbackCount: 30000000);
      final unknown = _ytmItemTrack(playbackCount: 0);

      Future<List<MediaTrack>> run(MediaTrack yt) {
        final youtube = FakeMusicSource(
          TrackSource.youtubeMusic,
          onSearch: (_) => [yt],
        );
        final resolver = StreamResolver(
          scExtractor: FakeSoundCloud(),
          spotifyCatalog: FakeCatalog(onSearch: (_) => [noise]),
          additionalSources: [youtube],
        );
        addTearDown(resolver.dispose);
        return resolver.search(query: 'Династия');
      }

      final withoutPlays = await run(unknown);
      expect(
        withoutPlays.indexOf(noise),
        lessThan(withoutPlays.indexOf(unknown)),
      );

      final withPlays = await run(wanted);
      expect(
        withPlays.indexOf(wanted),
        lessThan(withPlays.indexOf(noise)),
      );
    });
  });

  group('RemoteResolverSource cooling', () {
    setUp(() {
      RemoteResolverSource.endpoint = null;
      RemoteResolverSource.fetchOverride = null;
      RemoteResolverSource.resetRotation();
    });
    tearDown(() {
      RemoteResolverSource.endpoint = null;
      RemoteResolverSource.fetchOverride = null;
      RemoteResolverSource.resetRotation();
    });

    test('a dead pool is not retried on every request', () async {
      var calls = 0;
      RemoteResolverSource.fetchOverride = (uri) async {
        calls++;
        throw const SocketException('unreachable');
      };
      final source = RemoteResolverSource();
      expect(await source.searchTracks('first'), isEmpty);
      expect(calls, RemoteResolverSource.defaultEndpoints.length);

      calls = 0;
      final watch = Stopwatch()..start();
      expect(await source.searchTracks('second'), isEmpty);
      expect(calls, 0);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });
  });

  group('SoundCloudExtractor circuit breaker', () {
    test('network failure cools the API down instead of timing out again',
        () async {
      var requests = 0;
      final dio = Dio()
        ..httpClientAdapter = _FailingAdapter((_) => requests++);
      final extractor = SoundCloudExtractor(dio: dio);
      addTearDown(extractor.close);

      expect(await extractor.searchTracks('first'), isEmpty);
      expect(requests, 1);
      expect(extractor.isTemporarilyUnavailable, isTrue);

      expect(await extractor.searchTracks('second'), isEmpty);
      expect(requests, 1);
    });
  });

  group('SoundCloud playback fallback', () {
    test('falls back to the identical YouTube Music recording', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [_ytTrack],
        onResolve: (_) => const ResolvedStream(
          'https://yt.example/audio',
          source: TrackSource.youtubeMusic,
        ),
      );
      final resolver = StreamResolver(
        scExtractor: FakeSoundCloud(onResolve: (_) => null),
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveStream(_scTrack);
      expect(stream?.url, 'https://yt.example/audio');
      expect(stream?.source, TrackSource.youtubeMusic);
    });

    test('a throwing SoundCloud resolve still reaches the fallback', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [_ytTrack],
        onResolve: (_) => const ResolvedStream(
          'https://yt.example/audio',
          source: TrackSource.youtubeMusic,
        ),
      );
      final resolver = StreamResolver(
        scExtractor: FakeSoundCloud(
          onResolve: (_) => throw StateError('tls reset'),
        ),
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveStream(_scTrack);
      expect(stream?.url, 'https://yt.example/audio');
    });

    test('never substitutes a different recording', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [
          _ytTrack.copyWith(artist: 'Acoustic Collective'),
        ],
        onResolve: (_) => const ResolvedStream(
          'https://yt.example/audio',
          source: TrackSource.youtubeMusic,
        ),
      );
      final resolver = StreamResolver(
        scExtractor: FakeSoundCloud(onResolve: (_) => null),
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      expect(await resolver.resolveStream(_scTrack), isNull);
      expect(youtube.resolved, isEmpty);
    });

    test('download fallback never hands over the HTML permalink page',
        () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [_ytTrack],
        onResolve: (_) => const ResolvedStream(
          'https://yt.example/audio.m4a',
          source: TrackSource.youtubeMusic,
        ),
      );
      final resolver = StreamResolver(
        scExtractor: _NoRefreshSoundCloud(onResolve: (_) => null),
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveDownloadStream(_scTrack);
      expect(stream?.url, 'https://yt.example/audio.m4a');
    });
  });

  test('artist shelf keeps the video and races only matching releases', () async {
    const song = MediaTrack(
      id: 'channel',
      title: 'вклубе',
      artist: 'тёмный принц',
      album: 'мрачные треды',
      duration: Duration.zero,
      artworkUrl: '',
      source: TrackSource.youtubeMusic,
    );
    final catalog = song.copyWith(
      id: 'release',
      duration: const Duration(milliseconds: 99682),
      source: TrackSource.spotify,
    );
    final copy = catalog.copyWith(id: 'original', source: TrackSource.soundcloud);
    final pending = Completer<ResolvedStream?>();
    final youtube = FakeMusicSource(
      TrackSource.youtubeMusic,
      onResolve: (_) => pending.future,
    );
    final sc = FakeSoundCloud(
      onSearch: (_) => [
        copy.copyWith(id: 'tour', duration: const Duration(seconds: 111)),
        copy.copyWith(id: 'edit', title: 'вклубе (slowed)'),
        copy,
      ],
      onResolve: (_) => 'https://sc.example/original',
    );
    final resolver = StreamResolver(
      scExtractor: sc,
      additionalSources: [youtube],
      catalogHeadStart: Duration.zero,
    );
    addTearDown(resolver.dispose);
    addTearDown(() => pending.complete(null));
    for (final other in [
      catalog.copyWith(artist: 'другой'),
      catalog.copyWith(album: 'другой'),
      catalog.copyWith(title: 'вклубе (Remix)'),
      catalog.copyWith(duration: Duration.zero),
    ]) {
      expect(resolver.artistSong(song, [other]), same(song));
    }
    final chosen = resolver.artistSong(song, [catalog]);
    expect(chosen, same(catalog));
    final result = await resolver.resolveStream(chosen).timeout(
      const Duration(seconds: 1),
    );
    expect(youtube.resolved.single.id, song.id);
    expect(sc.resolved, ['original']);
    expect(result?.source, TrackSource.soundcloud);
  });

  group('Age-restricted YouTube fallback', () {
    const ageTrack = MediaTrack(
      id: 'tRAmPLYjbGg',
      title: 'так похуй',
      artist: 'madk1d',
      duration: Duration(seconds: 108),
      artworkUrl: '',
      source: TrackSource.youtubeMusic,
    );
    const soundCloudCopy = MediaTrack(
      id: '2301921164',
      title: 'так похуй',
      artist: 'madk1d',
      duration: Duration(seconds: 108),
      artworkUrl: '',
      source: TrackSource.soundcloud,
      playbackCount: 5000,
    );

    setUp(() {
      RemoteResolverSource.endpoint = null;
      RemoteResolverSource.fetchOverride = null;
      RemoteResolverSource.resetRotation();
    });
    tearDown(() {
      RemoteResolverSource.endpoint = null;
      RemoteResolverSource.fetchOverride = null;
      RemoteResolverSource.resetRotation();
    });

    test('plays the matching SoundCloud upload without waiting for a server',
        () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onResolve: (_) => throw const AgeRestrictedStreamException(
          'age_restricted',
          detail: 'This video may be inappropriate for some users.',
        ),
      );
      final sc = FakeSoundCloud(
        onSearch: (_) => [
          // A slowed edit matches the title words but is a different recording.
          soundCloudCopy.copyWith(
            id: 'slowed',
            title: 'так похуй (slowed + reverb)',
            duration: const Duration(seconds: 135),
          ),
          // A fan re-upload with a different length is not the release either.
          soundCloudCopy.copyWith(
            id: 'fan',
            artist: 'fan upload',
            duration: const Duration(seconds: 117),
          ),
          soundCloudCopy,
        ],
        onResolve: (id) =>
            id == soundCloudCopy.id ? 'https://sc.example/audio.m3u8' : null,
      );
      final resolver = StreamResolver(
        scExtractor: sc,
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveStream(ageTrack);
      expect(stream?.url, 'https://sc.example/audio.m3u8');
      expect(stream?.source, TrackSource.soundcloud);
      expect(stream?.duration, const Duration(seconds: 108));
      expect(sc.resolved, [soundCloudCopy.id]);
      expect(youtube.resolved, hasLength(1));
    });

    test('keeps the honest age-gate error when SoundCloud has no match',
        () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onResolve: (_) => throw const AgeRestrictedStreamException(
          'age_restricted',
        ),
      );
      final sc = FakeSoundCloud(
        onSearch: (_) => [soundCloudCopy.copyWith(id: 'slowed', title: 'так похуй slowed')],
        onResolve: (_) => 'https://sc.example/wrong.m3u8',
      );
      final resolver = StreamResolver(
        scExtractor: sc,
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube],
      );
      addTearDown(resolver.dispose);

      await expectLater(
        resolver.resolveStream(ageTrack),
        throwsA(isA<AgeRestrictedStreamException>()),
      );
      expect(sc.resolved, isEmpty);
    });

    test('a server age refusal also falls back to the SoundCloud copy',
        () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onResolve: (_) => throw const SocketException('reset'),
      );
      RemoteResolverSource.fetchOverride = (uri) async => http.Response(
        '{"error":"age_restricted","detail":"cookies"}',
        403,
        headers: const {'content-type': 'application/json'},
      );
      final sc = FakeSoundCloud(
        onSearch: (_) => [soundCloudCopy],
        onResolve: (_) => 'https://sc.example/audio.m3u8',
      );
      final resolver = StreamResolver(
        scExtractor: sc,
        spotifyCatalog: FakeCatalog(),
        additionalSources: [youtube, RemoteResolverSource()],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveStream(ageTrack);
      expect(stream?.url, 'https://sc.example/audio.m3u8');
      expect(stream?.source, TrackSource.soundcloud);
    });
  });

  group('Artist profile and avatar requests', () {
    tearDown(() {
      YouTubeInnertube.profileFetcherOverride = null;
      YouTubeInnertube.avatarFetcherOverride = null;
    });

    test('a cold profile request completes and is shared between callers',
        () async {
      var calls = 0;
      YouTubeInnertube.profileFetcherOverride = (
        name, {
        browseId,
        hl = 'ru',
        gl = 'RU',
        timeout = const Duration(seconds: 8),
      }) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return InnertubeArtistProfile(name: name, browseId: 'UCtest');
      };

      final results = await Future.wait([
        YouTubeInnertube.fetchArtistProfile('Test Artist Alpha'),
        YouTubeInnertube.fetchArtistProfile('Test Artist Alpha'),
      ]).timeout(const Duration(seconds: 2));

      expect(results.map((profile) => profile?.name).toList(), [
        'Test Artist Alpha',
        'Test Artist Alpha',
      ]);
      expect(calls, 1);
    });

    test('a cold avatar lookup completes and is shared between callers',
        () async {
      var calls = 0;
      YouTubeInnertube.avatarFetcherOverride = (name) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return 'https://img.example/${name.replaceAll(' ', '_')}.jpg';
      };

      final results = await Future.wait([
        YouTubeInnertube.resolveArtistAvatar('Avatar Artist Beta'),
        YouTubeInnertube.resolveArtistAvatar('Avatar Artist Beta'),
      ]).timeout(const Duration(seconds: 2));

      expect(results, [
        'https://img.example/Avatar_Artist_Beta.jpg',
        'https://img.example/Avatar_Artist_Beta.jpg',
      ]);
      expect(calls, 1);
    });

    test('a stalled profile request resolves to null instead of hanging',
        () async {
      YouTubeInnertube.profileFetcherOverride = (
        name, {
        browseId,
        hl = 'ru',
        gl = 'RU',
        timeout = const Duration(seconds: 8),
      }) =>
          Completer<InnertubeArtistProfile?>().future;

      final watch = Stopwatch()..start();
      final profile = await YouTubeInnertube.fetchArtistProfile(
        'Stalled Artist Gamma',
        timeout: const Duration(milliseconds: 50),
      );

      expect(profile, isNull);
      expect(watch.elapsedMilliseconds, lessThan(3000));
    });
  });

  test('search caches results when supplementary sources are down', () async {
    const catalogTrack = MediaTrack(
      id: 'sp_2',
      title: 'Sunflower',
      artist: 'Post Malone & Swae Lee',
      duration: Duration(seconds: 158),
      artworkUrl: '',
      source: TrackSource.spotify,
    );
    final remote = FakeMusicSource(
      TrackSource.remote,
      onSearch: (_) => throw StateError('pool down'),
    );
    final youtube = FakeMusicSource(
      TrackSource.youtubeMusic,
      onSearch: (_) => [_ytTrack],
    );
    final resolver = StreamResolver(
      scExtractor: FakeSoundCloud(
        onSearch: (_) => throw StateError('soundcloud reset'),
      ),
      spotifyCatalog: FakeCatalog(onSearch: (_) => [catalogTrack]),
      additionalSources: [remote, youtube],
    );
    addTearDown(resolver.dispose);

    final first = await resolver.search(query: 'Sunflower');
    expect(first, isNotEmpty);

    final youtubeCalls = youtube.queries.length;
    final second = await resolver.search(query: 'Sunflower');
    expect(second, isNotEmpty);
    expect(youtube.queries.length, youtubeCalls);
  });
}

MediaTrack _ytmItemTrack({required int playbackCount}) => MediaTrack(
  id: 'p-LBiCtzXu0',
  title: 'ДИНАСТИЯ',
  artist: 'VILLIAN и madk1d',
  duration: const Duration(seconds: 151),
  artworkUrl: '',
  source: TrackSource.youtubeMusic,
  playbackCount: playbackCount,
);
