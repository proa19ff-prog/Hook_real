import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/models/resolved_stream.dart';
import 'package:hook/features/extractor/recording_authenticity.dart';
import 'package:hook/features/extractor/sources/music_source.dart';
import 'package:hook/features/extractor/sources/youtube_music_source.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:hook/features/recommendations/track_wave_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_music_sources.dart';

MediaTrack _track(
  String id, {
  required String title,
  required String artist,
  TrackSource source = TrackSource.soundcloud,
  String? officialVia,
  Duration duration = const Duration(seconds: 212),
  int plays = 0,
  String? album,
  String? artistId,
  String? isrc,
}) => MediaTrack(
  id: id,
  title: title,
  artist: artist,
  album: album,
  artworkUrl: '',
  duration: duration,
  source: source,
  officialVia: officialVia,
  playbackCount: plays,
  artistId: artistId,
  isrc: isrc,
);

const _sunflowerTarget = MediaTrack(
  id: 'target',
  title: 'Sunflower',
  artist: 'Post Malone',
  artworkUrl: '',
  duration: Duration(seconds: 158),
  source: TrackSource.spotify,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LocalStorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    RecommendationQuality.current = RecommendationQuality.preferOriginals;
  });

  tearDown(() {
    RecommendationQuality.current = RecommendationQuality.preferOriginals;
  });

  StreamResolver resolverWith({
    FakeCatalog? catalog,
    FakeSoundCloud? soundcloud,
    List<MusicSource> sources = const [],
    Duration? officialGrace,
    bool useStorage = false,
  }) => StreamResolver(
    scExtractor: soundcloud ?? FakeSoundCloud(),
    spotifyCatalog: catalog ?? FakeCatalog(),
    additionalSources: sources,
    storage: useStorage ? storage : null,
    officialGrace: officialGrace,
  );

  group('search quality', () {
    test('official release outranks a popular reupload of the same song', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'cat-faded',
            title: 'Faded',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            album: 'Different World',
          ),
        ],
      );
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-reupload',
            title: 'Faded',
            artist: 'Alan Walker',
            plays: 90000000,
          ),
        ],
      );
      final resolver = resolverWith(
        catalog: catalog,
        soundcloud: soundcloud,
      );
      addTearDown(resolver.dispose);

      final results = await resolver.search(query: 'Faded Alan Walker');
      expect(results, isNotEmpty);
      expect(results.first.id, 'cat-faded');
      expect(results.first.source, TrackSource.spotify);
      expect(results.first.album, 'Different World');
      // Same composition merges into one card instead of showing the repost.
      expect(results.where((t) => t.title == 'Faded'), hasLength(1));
    });

    test('search respects originals-only, prefer-originals and all-versions', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'orig',
            title: 'Faded',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            officialVia: 'catalog',
          ),
          _track(
            'remix',
            title: 'Faded (Remix)',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            officialVia: 'catalog',
          ),
          _track(
            'slowed',
            title: 'Faded (Slowed + Reverb)',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            officialVia: 'ytm',
          ),
          _track(
            'spam',
            title: 'Faded скачать бесплатно',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            officialVia: 'catalog',
          ),
        ],
      );

      Future<List<String>> idsFor(
        RecommendationQuality quality, {
        String query = 'Faded',
      }) async {
        RecommendationQuality.current = quality;
        final resolver = resolverWith(catalog: catalog);
        addTearDown(resolver.dispose);
        final results = await resolver.search(query: query);
        return results.map((t) => t.id).toList();
      }

      final prefer = await idsFor(RecommendationQuality.preferOriginals);
      expect(prefer.first, 'orig');
      expect(prefer, containsAll(<String>['orig', 'remix', 'slowed']));
      expect(prefer, isNot(contains('spam')));

      final originals = await idsFor(RecommendationQuality.originalsOnly);
      expect(originals, ['orig']);

      final explicitVariant = await idsFor(
        RecommendationQuality.originalsOnly,
        query: 'Faded slowed',
      );
      expect(explicitVariant, contains('slowed'));

      final explicitRemix = await idsFor(
        RecommendationQuality.originalsOnly,
        query: 'Faded remix',
      );
      expect(explicitRemix, contains('remix'));

      final all = await idsFor(RecommendationQuality.allVersions);
      expect(all, containsAll(<String>['orig', 'remix', 'slowed']));
      expect(all, isNot(contains('spam')));
    });

    test('originals-only returns nothing when only unverified uploads exist', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'upload',
            title: 'Faded',
            artist: 'Alan Walker',
            source: TrackSource.spotify,
            plays: 20000000,
          ),
        ],
      );
      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      final resolver = resolverWith(catalog: catalog);
      addTearDown(resolver.dispose);
      expect(await resolver.search(query: 'Faded'), isEmpty);
    });

    test('search merges duplicates across platforms but keeps distinct artists', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'cat-sunflower',
            title: 'Sunflower',
            artist: 'Post Malone',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 158),
            album: 'Spider-Man',
          ),
          _track(
            'cat-other-artist',
            title: 'Sunflower',
            artist: 'Acoustic Heartstrings',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 158),
          ),
        ],
      );
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-sunflower',
            title: 'Sunflower',
            artist: 'Post Malone',
            plays: 40000000,
            duration: const Duration(seconds: 158),
          ),
        ],
      );
      final resolver = resolverWith(catalog: catalog, soundcloud: soundcloud);
      addTearDown(resolver.dispose);

      final results = await resolver.search(query: 'Sunflower');
      final sunflower = results.where((t) => t.title == 'Sunflower').toList();
      // Same song by the same artist merges into the official catalog card.
      final postMalone = sunflower.where((t) => t.artist == 'Post Malone');
      expect(postMalone, hasLength(1));
      expect(postMalone.single.id, 'cat-sunflower');
      expect(postMalone.single.source, TrackSource.spotify);
      expect(postMalone.single.album, 'Spider-Man');
      // A different artist with the same song title stays a separate card.
      expect(
        sunflower.map((t) => t.id),
        contains('cat-other-artist'),
      );
    });

    test('same title with a materially different duration is not merged', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'short',
            title: 'Song',
            artist: 'Artist',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 180),
          ),
          _track(
            'long',
            title: 'Song',
            artist: 'Artist',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 300),
          ),
        ],
      );
      final resolver = resolverWith(catalog: catalog);
      addTearDown(resolver.dispose);
      final results = await resolver.search(query: 'Song Artist');
      final songs = results.where((t) => t.title == 'Song');
      expect(songs.map((t) => t.id), containsAll(<String>['short', 'long']));
    });

    test('Russian catalogue examples: originals survive, slowed, covers and spam do not', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          _track(
            'vk-orig',
            title: 'вклубе',
            artist: 'тёмный принц',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 99),
            album: 'мрачные треды',
          ),
          _track(
            'vk-slowed',
            title: 'вклубе (Slowed + Reverb)',
            artist: 'тёмный принц',
            plays: 700000,
            duration: const Duration(seconds: 130),
          ),
          _track(
            'vk-cover',
            title: 'вклубе (кавер)',
            artist: 'кавер-группа',
            duration: const Duration(seconds: 99),
          ),
          _track(
            'vk-remix-official',
            title: 'вклубе (Remix)',
            artist: 'тёмный принц',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 110),
          ),
          _track(
            'vk-spam',
            title: 'вклубе скачать бесплатно',
            artist: 'тёмный принц',
            source: TrackSource.spotify,
            officialVia: 'catalog',
            duration: const Duration(seconds: 99),
          ),
        ],
      );

      Future<List<String>> idsFor(
        RecommendationQuality quality, {
        String query = 'тёмный принц вклубе',
      }) async {
        RecommendationQuality.current = quality;
        final resolver = resolverWith(catalog: catalog);
        addTearDown(resolver.dispose);
        return (await resolver.search(query: query)).map((t) => t.id).toList();
      }

      final originalsOnly = await idsFor(RecommendationQuality.originalsOnly);
      expect(originalsOnly, ['vk-orig']);

      final remixQuery = await idsFor(
        RecommendationQuality.originalsOnly,
        query: 'тёмный принц вклубе ремикс',
      );
      expect(remixQuery, contains('vk-remix-official'));
      expect(remixQuery, isNot(contains('vk-spam')));

      final prefer = await idsFor(RecommendationQuality.preferOriginals);
      expect(prefer.first, 'vk-orig');
      expect(prefer, isNot(contains('vk-spam')));

      final all = await idsFor(RecommendationQuality.allVersions);
      expect(all, containsAll(<String>['vk-orig', 'vk-slowed', 'vk-cover']));
      expect(all, isNot(contains('vk-spam')));
    });
  });

  group('catalogue playback source priority', () {
    test('a slower official release beats a faster unverified upload', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [
          _track(
            'yt-official',
            title: 'Sunflower',
            artist: 'Post Malone',
            source: TrackSource.youtubeMusic,
            officialVia: 'ytm',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 1100));
          return const ResolvedStream(
            'https://audio.example/yt-official',
            source: TrackSource.youtubeMusic,
          );
        },
      );
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-reupload',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
            plays: 50000000,
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-reupload',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
        officialGrace: const Duration(milliseconds: 600),
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream, isNotNull);
      expect(stream!.url, 'https://audio.example/yt-official');
      expect(stream.source, TrackSource.youtubeMusic);
      // The fast upload was considered but lost to the official release.
      expect(soundcloud.resolved, contains('sc-reupload'));
      expect(resolver.matchedRecording(_sunflowerTarget)!.id, 'yt-official');
    });

    test('unverified upload waits for the grace period, then wins if no official arrives', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [
          _track(
            'yt-official',
            title: 'Sunflower',
            artist: 'Post Malone',
            source: TrackSource.youtubeMusic,
            officialVia: 'ytm',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 1600));
          return const ResolvedStream(
            'https://audio.example/yt-official',
            source: TrackSource.youtubeMusic,
          );
        },
      );
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-copy',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-copy',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
        officialGrace: const Duration(milliseconds: 120),
      );
      addTearDown(resolver.dispose);

      final watch = Stopwatch()..start();
      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      watch.stop();
      expect(stream?.url, 'https://audio.example/sc-copy');
      // It did not take the upload instantly: the official answer got a grace
      // window of at least the head start plus the configured grace.
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(1000));
      expect(resolver.matchedRecording(_sunflowerTarget)!.id, 'sc-copy');
    });

    test('originals-only refuses to play an unverified upload', () async {
      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      final youtube = FakeMusicSource(TrackSource.youtubeMusic);
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-upload',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-upload',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
      );
      addTearDown(resolver.dispose);

      expect(await resolver.resolveSpotifyTrack(_sunflowerTarget), isNull);
      expect(soundcloud.resolved, isEmpty);
      expect(resolver.matchedRecording(_sunflowerTarget), isNull);
    });

    test('originals-only still plays an official release', () async {
      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [
          _track(
            'yt-official',
            title: 'Sunflower',
            artist: 'Post Malone',
            source: TrackSource.youtubeMusic,
            officialVia: 'ytm',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => const ResolvedStream(
          'https://audio.example/yt-official',
          source: TrackSource.youtubeMusic,
        ),
      );
      final resolver = resolverWith(sources: [youtube]);
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream?.url, 'https://audio.example/yt-official');
    });

    test('prefer-originals falls back to a strict copy when no official exists', () async {
      final youtube = FakeMusicSource(TrackSource.youtubeMusic);
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-copy',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-copy',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream?.url, 'https://audio.example/sc-copy');
      expect(stream?.source, TrackSource.soundcloud);
      expect(resolver.matchedRecording(_sunflowerTarget)!.id, 'sc-copy');
    });

    test('all-versions mode also accepts an unverified upload', () async {
      RecommendationQuality.current = RecommendationQuality.allVersions;
      final youtube = FakeMusicSource(TrackSource.youtubeMusic);
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-copy',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-copy',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
      );
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream?.url, 'https://audio.example/sc-copy');
    });

    test('a wrong-duration upload is never chosen for a known release', () async {
      final youtube = FakeMusicSource(TrackSource.youtubeMusic);
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-wrong-duration',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 220),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-wrong',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
      );
      addTearDown(resolver.dispose);

      expect(await resolver.resolveSpotifyTrack(_sunflowerTarget), isNull);
      expect(soundcloud.resolved, isEmpty);
    });

    test('confirmed recording matches survive a restart without signed URLs', () async {
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-copy',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/fresh-signed-url',
      );
      final first = resolverWith(
        soundcloud: soundcloud,
        sources: [FakeMusicSource(TrackSource.youtubeMusic)],
        useStorage: true,
      );
      final stream = await first.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream?.url, 'https://audio.example/fresh-signed-url');
      first.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      final persisted = storage.getRecordingMatches();
      expect(persisted.keys, contains('spotify:target'));
      expect(persisted.toString(), isNot(contains('fresh-signed-url')));

      // Second launch: metadata cache gives the match back without searching.
      final soundcloud2 = FakeSoundCloud(
        onSearch: (_) => throw StateError('search must not run for cached match'),
        onResolve: (_) => 'https://audio.example/new-signed-url',
      );
      final second = resolverWith(
        soundcloud: soundcloud2,
        sources: [FakeMusicSource(TrackSource.youtubeMusic)],
        useStorage: true,
      );
      addTearDown(second.dispose);
      expect(second.matchedRecording(_sunflowerTarget)!.id, 'sc-copy');
      final fresh = await second.resolveSpotifyTrack(_sunflowerTarget);
      expect(fresh?.url, 'https://audio.example/new-signed-url');
      expect(soundcloud2.queries, isEmpty);
      expect(soundcloud2.resolved, ['sc-copy']);
    });

    test('concurrent taps share one in-flight recording resolution', () async {
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [
          _track(
            'yt-official',
            title: 'Sunflower',
            artist: 'Post Malone',
            source: TrackSource.youtubeMusic,
            officialVia: 'ytm',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 120));
          return const ResolvedStream(
            'https://audio.example/yt-official',
            source: TrackSource.youtubeMusic,
          );
        },
      );
      final resolver = resolverWith(sources: [youtube]);
      addTearDown(resolver.dispose);

      final both = await Future.wait([
        resolver.resolveSpotifyTrack(_sunflowerTarget),
        resolver.resolveSpotifyTrack(_sunflowerTarget),
      ]);
      expect(both[0]?.url, 'https://audio.example/yt-official');
      expect(both[1]?.url, 'https://audio.example/yt-official');
      expect(youtube.resolved, hasLength(1));
    });

    test('reported re-upload is skipped while the original composition stays usable', () async {
      const songKey = 'post malone|sunflower';
      await storage.markReupload('soundcloud:sc-bad', songKey);
      final youtube = FakeMusicSource(TrackSource.youtubeMusic);
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-bad',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
          _track(
            'sc-good',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (id) => 'https://audio.example/$id',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [youtube],
        useStorage: true,
      );
      addTearDown(resolver.dispose);

      final bad = _track(
        'sc-bad',
        title: 'Sunflower',
        artist: 'Post Malone',
        duration: const Duration(seconds: 158),
      );
      final good = bad.copyWith(id: 'sc-good');
      final official = _track(
        'yt-official',
        title: 'Sunflower',
        artist: 'Post Malone',
        source: TrackSource.youtubeMusic,
        officialVia: 'ytm',
        duration: const Duration(seconds: 158),
      );
      expect(resolver.isReportedReupload(bad), isTrue);
      expect(resolver.isReportedReupload(good), isFalse);
      expect(resolver.isReportedReupload(official), isFalse);

      final stream = await resolver.resolveSpotifyTrack(_sunflowerTarget);
      expect(stream?.url, 'https://audio.example/sc-good');
      expect(soundcloud.resolved, isNot(contains('sc-bad')));

      // Undo makes the recording eligible again, and nothing about the
      // composition or the artist was blocked by the report.
      await storage.undoReupload('soundcloud:sc-bad');
      expect(resolver.isReportedReupload(bad), isFalse);
      expect(storage.getDislikedArtists(), isEmpty);
      expect(storage.getHiddenSongs(), isEmpty);
    });

    test('a reported upload is refused when it is the only match', () async {
      await storage.markReupload('soundcloud:sc-only', 'post malone|sunflower');
      final soundcloud = FakeSoundCloud(
        onSearch: (_) => [
          _track(
            'sc-only',
            title: 'Sunflower',
            artist: 'Post Malone',
            duration: const Duration(seconds: 158),
          ),
        ],
        onResolve: (_) => 'https://audio.example/sc-only',
      );
      final resolver = resolverWith(
        soundcloud: soundcloud,
        sources: [FakeMusicSource(TrackSource.youtubeMusic)],
        useStorage: true,
      );
      addTearDown(resolver.dispose);

      expect(await resolver.resolveSpotifyTrack(_sunflowerTarget), isNull);
      expect(soundcloud.resolved, isEmpty);
    });
  });

  group('canonical cards', () {
    MediaTrack upload() => _track(
      'sc-upload',
      title: 'вклубе',
      artist: 'тёмный принц',
      duration: const Duration(seconds: 99),
      plays: 500000,
    );

    MediaTrack catalogCard(String id, {String title = 'вклубе'}) => _track(
      id,
      title: title,
      artist: 'тёмный принц',
      source: TrackSource.spotify,
      officialVia: 'catalog',
      duration: const Duration(seconds: 99),
      album: 'мрачные треды',
    );

    MediaTrack youtubeCard(String id, {String title = 'вклубе'}) => _track(
      id,
      title: title,
      artist: 'тёмный принц',
      source: TrackSource.youtubeMusic,
      officialVia: 'ytm',
      duration: const Duration(seconds: 99),
    );

    test('unverified upload resolves to official cards of the same recording', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [catalogCard('cat-vk')],
      );
      final youtube = FakeMusicSource(
        TrackSource.youtubeMusic,
        onSearch: (_) => [youtubeCard('yt-vk')],
      );
      final resolver = resolverWith(catalog: catalog, sources: [youtube]);
      addTearDown(resolver.dispose);

      // The same composition on two platforms collapses into one card;
      // the more reliable catalogue release wins over the YT Music card.
      final cards = await resolver.officialCardsFor(upload());
      expect(cards.map((c) => c.id).toList(), ['cat-vk']);
      expect(cards.first.source, TrackSource.spotify);
      expect(cards.first.album, 'мрачные треды');
      expect(
        cards.every(
          (c) => RecordingAuthenticity.assess(c).isOfficial,
        ),
        isTrue,
      );

      // Second lookup is served from the canonical cache.
      final queriesBefore = catalog.queries.length;
      final again = await resolver.officialCardsFor(upload());
      expect(again.map((c) => c.id).toList(), ['cat-vk']);
      expect(catalog.queries.length, queriesBefore);

      // Without a catalogue release the YouTube Music card is the original.
      final ytOnly = resolverWith(
        catalog: FakeCatalog(onSearch: (_) => const []),
        sources: [
          FakeMusicSource(
            TrackSource.youtubeMusic,
            onSearch: (_) => [youtubeCard('yt-vk')],
          ),
        ],
      );
      addTearDown(ytOnly.dispose);
      final ytCards = await ytOnly.officialCardsFor(upload());
      expect(ytCards.map((c) => c.id).toList(), ['yt-vk']);
      expect(
        RecordingAuthenticity.assess(ytCards.single).tier,
        OriginalityTier.ytMusicAudio,
      );
    });

    test('all-versions keeps the card as is; forceSearch still finds originals', () async {
      RecommendationQuality.current = RecommendationQuality.allVersions;
      final catalog = FakeCatalog(onSearch: (_) => [catalogCard('cat-vk')]);
      final resolver = resolverWith(catalog: catalog);
      addTearDown(resolver.dispose);

      final kept = await resolver.officialCardsFor(upload());
      expect(kept.map((c) => c.id).toList(), ['sc-upload']);
      expect(catalog.queries, isEmpty);

      final found = await resolver.officialCardsFor(upload(), forceSearch: true);
      expect(found.map((c) => c.id).toList(), ['cat-vk']);
    });

    test('no official release: dropped in originals-only, kept as last resort otherwise', () async {
      final catalog = FakeCatalog(onSearch: (_) => const []);
      final resolver = resolverWith(catalog: catalog);
      addTearDown(resolver.dispose);

      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      final fallback = await resolver.officialCardsFor(upload());
      expect(fallback.map((c) => c.id).toList(), ['sc-upload']);

      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      expect(await resolver.officialCardsFor(upload()), isEmpty);
    });

    test('duration mismatch is not replaced by an unrelated official card', () async {
      final catalog = FakeCatalog(
        onSearch: (_) => [
          catalogCard('cat-long').copyWith(duration: const Duration(seconds: 240)),
        ],
      );
      final resolver = resolverWith(catalog: catalog);
      addTearDown(resolver.dispose);

      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      expect(await resolver.officialCardsFor(upload()), isEmpty);

      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      final cards = await resolver.officialCardsFor(upload());
      expect(cards.map((c) => c.id).toList(), ['sc-upload']);
    });

    test('reported uploads and spam are dropped unless forced', () async {
      await storage.markReupload('soundcloud:sc-upload', 'тёмный принц|вклубе');
      final catalog = FakeCatalog(onSearch: (_) => [catalogCard('cat-vk')]);
      final resolver = resolverWith(catalog: catalog, useStorage: true);
      addTearDown(resolver.dispose);

      expect(await resolver.officialCardsFor(upload()), isEmpty);
      // forceSearch is the explicit "find the original" action in the menu.
      final forced = await resolver.officialCardsFor(upload(), forceSearch: true);
      expect(forced.map((c) => c.id).toList(), ['cat-vk']);

      final spam = _track(
        'sc-spam',
        title: 'вклубе скачать бесплатно',
        artist: 'тёмный принц',
        duration: const Duration(seconds: 99),
      );
      expect(await resolver.officialCardsFor(spam), isEmpty);
    });

    test('batch canonicalisation honours every quality mode', () async {
      await storage.markReupload('soundcloud:sc-reported', 'никто|репост');
      final official = _track(
        'yt-official',
        title: 'Official Song',
        artist: 'Artist A',
        source: TrackSource.youtubeMusic,
        officialVia: 'ytm',
        duration: const Duration(seconds: 120),
      );
      final uploadWithOriginal = _track(
        'sc-upload',
        title: 'вклубе',
        artist: 'тёмный принц',
        duration: const Duration(seconds: 99),
      );
      final orphan = _track(
        'sc-orphan',
        title: 'редкий трек',
        artist: 'никто',
        duration: const Duration(seconds: 120),
      );
      final spam = _track(
        'sc-spam',
        title: 'скидка скачать бесплатно',
        artist: 'тёмный принц',
        duration: const Duration(seconds: 99),
      );
      final reported = _track(
        'sc-reported',
        title: 'репост',
        artist: 'никто',
        duration: const Duration(seconds: 120),
      );
      final catalog = FakeCatalog(
        onSearch: (q) => q.toLowerCase().contains('вклубе')
            ? [catalogCard('cat-vk')]
            : const [],
      );
      final resolver = resolverWith(catalog: catalog, useStorage: true);
      addTearDown(resolver.dispose);

      final input = [
        official,
        uploadWithOriginal,
        orphan,
        spam,
        reported,
      ];

      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      expect(
        (await resolver.officialCardsForBatch(input)).map((t) => t.id),
        ['yt-official', 'cat-vk'],
      );

      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      expect(
        (await resolver.officialCardsForBatch(input)).map((t) => t.id),
        ['yt-official', 'cat-vk', 'sc-orphan'],
      );

      RecommendationQuality.current = RecommendationQuality.allVersions;
      expect(
        (await resolver.officialCardsForBatch(input)).map((t) => t.id),
        ['yt-official', 'sc-upload', 'sc-orphan'],
      );
    });
  });

  group('wave and personal recommendations', () {
    final seed = _track(
      'seed',
      title: 'главный трек',
      artist: 'тёмный принц',
      source: TrackSource.spotify,
      officialVia: 'catalog',
      duration: const Duration(seconds: 99),
    );
    final officialVk = _track(
      'cat-vk',
      title: 'вклубе',
      artist: 'тёмный принц',
      source: TrackSource.spotify,
      officialVia: 'catalog',
      duration: const Duration(seconds: 99),
      album: 'мрачные треды',
    );
    final officialSkidka = _track(
      'cat-skidka',
      title: 'скидка',
      artist: 'тёмный принц',
      source: TrackSource.spotify,
      officialVia: 'catalog',
      duration: const Duration(seconds: 101),
      album: 'мрачные треды',
    );
    final related = <MediaTrack>[
      _track(
        'rel-upload',
        title: 'вклубе',
        artist: 'тёмный принц',
        duration: const Duration(seconds: 99),
        plays: 3000000,
      ),
      _track(
        'rel-orphan',
        title: 'редкий трек',
        artist: 'неизвестный',
        duration: const Duration(seconds: 120),
      ),
      _track(
        'rel-cover',
        title: 'вклубе (Cover)',
        artist: 'каверщик',
        duration: const Duration(seconds: 99),
      ),
      _track(
        'rel-official',
        title: 'официальный сингл',
        artist: 'другой артист',
        duration: const Duration(seconds: 120),
        officialVia: 'soundcloud',
      ),
    ];

    FakeCatalog catalogFor(List<MediaTrack> extra) => FakeCatalog(
      onSearch: (q) {
        final query = q.toLowerCase();
        if (query.contains('вклубе')) return [officialVk, ...extra];
        if (query.contains('тёмный принц')) return [officialVk, officialSkidka];
        return const [];
      },
    );

    StreamResolver waveResolver({
      List<MediaTrack>? feed,
      List<MediaTrack> extra = const [],
    }) => _WaveResolver(
      related: feed ?? related,
      catalog: catalogFor(extra),
      storage: storage,
    );

    test('wave anchors related uploads to official releases by quality mode', () async {
      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      final prefer = waveResolver();
      addTearDown(prefer.dispose);
      final preferBatch = await TrackWaveService(prefer).nextBatch(seed);
      final preferIds = preferBatch.map((t) => t.id).toList();
      expect(preferIds, containsAll(<String>['cat-vk', 'rel-official', 'rel-orphan']));
      expect(preferIds, isNot(contains('rel-upload')));
      expect(preferIds, isNot(contains('rel-cover')));
      // The official card carries album metadata, not the upload's sparse data.
      expect(
        preferBatch.firstWhere((t) => t.id == 'cat-vk').album,
        'мрачные треды',
      );

      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      final originals = waveResolver();
      addTearDown(originals.dispose);
      final originalsBatch = await TrackWaveService(originals).nextBatch(seed);
      final originalsIds = originalsBatch.map((t) => t.id).toList();
      expect(
        originalsIds,
        containsAll(<String>['cat-vk', 'rel-official', 'cat-skidka']),
      );
      for (final bad in ['rel-upload', 'rel-orphan', 'rel-cover']) {
        expect(originalsIds, isNot(contains(bad)));
      }

      RecommendationQuality.current = RecommendationQuality.allVersions;
      final all = waveResolver();
      addTearDown(all.dispose);
      final allBatch = await TrackWaveService(all).nextBatch(seed);
      final allIds = allBatch.map((t) => t.id).toList();
      expect(
        allIds,
        containsAll(<String>['rel-upload', 'rel-orphan', 'rel-cover', 'cat-skidka']),
      );
    });

    test('wave never re-adds a reported re-upload', () async {
      await storage.markReupload('soundcloud:rel-orphan', 'неизвестный|редкий трек');
      RecommendationQuality.current = RecommendationQuality.preferOriginals;
      final resolver = waveResolver();
      addTearDown(resolver.dispose);
      final batch = await TrackWaveService(resolver).nextBatch(seed);
      final ids = batch.map((t) => t.id).toList();
      expect(ids, isNot(contains('rel-orphan')));
      expect(ids, containsAll(<String>['cat-vk', 'rel-official']));
    });

    test('personalized recommendations canonicalise related picks by quality mode', () async {
      await storage.toggleFavorite(seed);

      Future<List<String>> idsFor(RecommendationQuality quality) async {
        RecommendationQuality.current = quality;
        final resolver = waveResolver();
        addTearDown(resolver.dispose);
        final service = RecommendationService(
          storage: storage,
          resolver: resolver,
        );
        final recs = await service.getPersonalizedRecommendations(limit: 10);
        return recs.map((t) => t.id).toList();
      }

      final prefer = await idsFor(RecommendationQuality.preferOriginals);
      expect(prefer, containsAll(<String>['cat-vk', 'rel-orphan', 'cat-skidka']));
      expect(prefer, isNot(contains('rel-upload')));
      expect(prefer, isNot(contains('rel-cover')));

      final originals = await idsFor(RecommendationQuality.originalsOnly);
      expect(originals, containsAll(<String>['cat-vk', 'cat-skidka']));
      for (final bad in ['rel-upload', 'rel-orphan', 'rel-cover']) {
        expect(originals, isNot(contains(bad)));
      }

      final all = await idsFor(RecommendationQuality.allVersions);
      // Related versions flow through; the duplicate upload is still folded
      // into the official card of the same composition.
      expect(
        all,
        containsAll(<String>['rel-orphan', 'rel-cover', 'cat-vk', 'rel-official']),
      );
      expect(all, isNot(contains('rel-upload')));
    });
  });

  group('plain YouTube video pass when the song index has no match', () {
    const honeyBunny = MediaTrack(
      id: 'sp_6815845944',
      title: 'Honey Bunny (Numb)',
      artist: '9mice',
      artworkUrl: '',
      duration: Duration(seconds: 158),
      source: TrackSource.spotify,
      officialVia: 'catalog',
    );

    MediaTrack yt(
      String id, {
      required String title,
      required String artist,
      String? officialVia,
      Duration duration = const Duration(seconds: 159),
    }) => _track(
      id,
      title: title,
      artist: artist,
      source: TrackSource.youtubeMusic,
      officialVia: officialVia,
      duration: duration,
    );

    test('a matching video plays when the song index returns other songs', () async {
      final youtube = _StubYouTubeMusic(
        songs: [
          // What the YouTube Music songs tab answers for a fresh single it
          // does not index: unrelated songs by the same artist.
          yt('yt-henny', title: 'Henny+', artist: '9mice', officialVia: 'ytm'),
        ],
        videos: [
          yt('yt-reupload', title: '9mice - Honey Bunny (Numb)', artist: 'SmokeSipper'),
        ],
      );
      final resolver = resolverWith(sources: [youtube]);
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(honeyBunny);

      expect(stream, isNotNull);
      expect(stream!.source, TrackSource.youtubeMusic);
      expect(resolver.matchedRecording(honeyBunny)!.id, 'yt-reupload');
      expect(youtube.videoQueries, isNotEmpty);
    });

    test('originals only rejects an unverified video but takes an official channel one', () async {
      RecommendationQuality.current = RecommendationQuality.originalsOnly;
      final uploadOnly = _StubYouTubeMusic(
        songs: [yt('yt-henny', title: 'Henny+', artist: '9mice', officialVia: 'ytm')],
        videos: [
          yt('yt-reupload', title: '9mice - Honey Bunny (Numb)', artist: 'SmokeSipper'),
        ],
      );
      final noOriginal = resolverWith(sources: [uploadOnly]);
      addTearDown(noOriginal.dispose);

      expect(await noOriginal.resolveSpotifyTrack(honeyBunny), isNull);
      expect(noOriginal.matchedRecording(honeyBunny), isNull);
      expect(uploadOnly.videoQueries, isNotEmpty);

      final withChannel = _StubYouTubeMusic(
        songs: [yt('yt-henny', title: 'Henny+', artist: '9mice', officialVia: 'ytm')],
        videos: [
          yt('yt-reupload', title: '9mice - Honey Bunny (Numb)', artist: 'SmokeSipper'),
          yt(
            'yt-channel',
            title: '9mice - Honey Bunny (Numb)',
            artist: '9mice',
            officialVia: 'channel',
          ),
        ],
      );
      final official = resolverWith(sources: [withChannel]);
      addTearDown(official.dispose);

      final stream = await official.resolveSpotifyTrack(honeyBunny);
      expect(stream, isNotNull);
      expect(official.matchedRecording(honeyBunny)!.id, 'yt-channel');
    });

    test('an official song-index hit is used without the video pass', () async {
      final youtube = _StubYouTubeMusic(
        songs: [
          yt(
            'yt-song',
            title: 'Honey Bunny (Numb)',
            artist: '9mice',
            officialVia: 'ytm',
            duration: const Duration(seconds: 158),
          ),
        ],
        videos: [
          yt('yt-reupload', title: '9mice - Honey Bunny (Numb)', artist: 'SmokeSipper'),
        ],
      );
      final resolver = resolverWith(sources: [youtube]);
      addTearDown(resolver.dispose);

      final stream = await resolver.resolveSpotifyTrack(honeyBunny);

      expect(stream, isNotNull);
      expect(resolver.matchedRecording(honeyBunny)!.id, 'yt-song');
      expect(youtube.videoQueries, isEmpty);
    });
  });
}

class _StubYouTubeMusic extends YouTubeMusicSource {
  _StubYouTubeMusic({this.songs = const [], this.videos = const []});

  final List<MediaTrack> songs;
  final List<MediaTrack> videos;
  final List<String> videoQueries = [];

  @override
  Future<List<MediaTrack>> searchTracks(String query, {int limit = 20}) async =>
      songs;

  @override
  Future<List<MediaTrack>> searchVideos(String query, {int limit = 20}) async {
    videoQueries.add(query);
    return videos;
  }

  @override
  Future<ResolvedStream?> resolveTrack(MediaTrack track) async => ResolvedStream(
    'https://audio.example/${track.id}',
    source: source,
  );
}

class _WaveResolver extends StreamResolver {
  final List<MediaTrack> related;
  _WaveResolver({
    required this.related,
    required FakeCatalog catalog,
    super.storage,
  }) : super(
         scExtractor: FakeSoundCloud(),
         spotifyCatalog: catalog,
         additionalSources: const [],
       );

  @override
  Future<List<MediaTrack>> relatedTracks(
    MediaTrack seed, {
    int limit = 20,
  }) async => related;
}
