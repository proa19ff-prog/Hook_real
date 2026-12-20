import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:hook/features/recommendations/track_wave_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaTrack _track(
  String id, {
  required String artist,
  String title = 'Song',
  TrackSource source = TrackSource.soundcloud,
  String? artistId,
}) =>
    MediaTrack(
      id: id,
      title: title,
      artist: artist,
      duration: const Duration(minutes: 3),
      artworkUrl: '',
      source: source,
      artistId: artistId,
      officialVia: switch (source) {
        TrackSource.spotify => 'catalog',
        TrackSource.youtubeMusic => 'ytm',
        TrackSource.soundcloud => 'soundcloud',
        _ => null,
      },
    );

/// Offline resolver stub: everything the recommendation and artist paths
/// touch is overridden, so no test ever reaches the network.
class _StubResolver extends StreamResolver {
  final List<MediaTrack> related;
  final Map<String, List<MediaTrack>> searches;
  final InnertubeArtistProfile? profile;
  final ({String? artistId, List<MediaTrack> tracks})? catalog;

  _StubResolver({
    this.related = const [],
    required this.searches,
    this.profile,
    this.catalog,
  });

  @override
  Future<List<MediaTrack>> relatedTracks(
    MediaTrack seed, {
    int limit = 20,
  }) async =>
      related;

  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async =>
      searches[query] ?? const [];

  @override
  Future<InnertubeArtistProfile?> loadArtistProfile(
    String artistName, {
    String? browseId,
  }) async =>
      profile;

  @override
  Future<({String? artistId, List<MediaTrack> tracks})> loadArtistCatalog(
    String artistName, {
    int limit = 50,
    Set<String> knownTitles = const {},
  }) async =>
      catalog ?? (artistId: null, tracks: const <MediaTrack>[]);
}

void main() {
  late LocalStorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
  });

  RecommendationService makeService(
    _StubResolver resolver,
  ) =>
      RecommendationService(storage: storage, resolver: resolver);

  group('self-titled recommendations', () {
    test('excludes self-titled even with strong artist signals', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'Villian', title: 'Villian'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              _track('self', artist: 'Villian', title: 'Villian'),
              _track('other', artist: 'Villian', title: 'Real Track'),
              _track('noise', artist: 'Random', title: 'Noise'),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      expect(recs.map((t) => t.id), isNot(contains('self')));
      expect(recs.map((t) => t.id), contains('other'));
      // Tracks merely mentioning the name are not the seed artist's songs.
      expect(recs.map((t) => t.id), isNot(contains('noise')));
    });

    test('getRecommendationsForQueries excludes self-titled', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'Villian', title: 'Villian'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              _track('self', artist: 'Villian', title: 'Villian'),
              _track('other', artist: 'Villian', title: 'Real Track'),
            ],
          },
        ),
      );
      final recs = await service.getRecommendationsForQueries(
        const ['Villian'],
        limit: 10,
      );
      expect(recs.map((t) => t.id), isNot(contains('self')));
      expect(recs.map((t) => t.id), contains('other'));
    });

    test('multi-artist credit still catches self-title via primary artist', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'MadKid & VILLIAN', title: 'Some Song'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'MadKid': [
              _track('self', artist: 'MadKid & VILLIAN', title: 'VILLIAN'),
              _track('other', artist: 'MadKid & VILLIAN', title: 'Real Track'),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      expect(recs.map((t) => t.id), isNot(contains('self')));
      expect(recs.map((t) => t.id), contains('other'));
    });
  });

  group('recommendation identity and quality', () {
    test('seed artist slice keeps credited collabs, rejects name-only tracks', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'Villian', title: 'My Fav'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              _track('squat', artist: 'Other Uploader', title: 'Villian'),
              _track('lookalike', artist: 'Other Uploader', title: 'Villain'),
              _track('collab', artist: 'MadKid & Villian', title: 'Joint'),
              _track('real', artist: 'Villian', title: 'Another'),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      final ids = recs.map((t) => t.id).toList();
      expect(ids, containsAll(<String>['real', 'collab']));
      expect(ids, isNot(contains('squat')));
      expect(ids, isNot(contains('lookalike')));
    });

    test('platform artist id vetoes a same-named homonym', () async {
      await storage.toggleFavorite(
        _track(
          'fav',
          artist: 'Villian',
          title: 'My Fav',
          source: TrackSource.spotify,
          artistId: '111',
        ),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              _track(
                'homonym',
                artist: 'Villian',
                title: 'Stranger Song',
                source: TrackSource.spotify,
                artistId: '222',
              ),
              _track(
                'real',
                artist: 'Villian',
                title: 'Another Song',
                source: TrackSource.spotify,
                artistId: '111',
              ),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      final ids = recs.map((t) => t.id).toList();
      expect(ids, contains('real'));
      expect(ids, isNot(contains('homonym')));
    });

    test('history suppresses the same recording from another source', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'Villian', title: 'My Fav'),
      );
      await storage.addToHistory(
        _track('hist', artist: 'Villian', title: 'Heard Song'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              // Same recording as the history entry, different provider id.
              _track(
                'repost',
                artist: 'Villian',
                title: 'Heard Song',
                source: TrackSource.spotify,
              ),
              _track('fresh', artist: 'Villian', title: 'Fresh Song'),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      final ids = recs.map((t) => t.id).toList();
      expect(ids, contains('fresh'));
      expect(ids, isNot(contains('repost')));
    });

    test('filler versions never reach recommendations', () async {
      await storage.toggleFavorite(
        _track('fav', artist: 'Villian', title: 'My Fav'),
      );
      final service = makeService(
        _StubResolver(
          searches: {
            'Villian': [
              _track('cover', artist: 'Villian', title: 'Another (Cover)'),
              _track('slowed', artist: 'Villian', title: 'Another Slowed'),
              _track('minus', artist: 'Villian', title: 'Another (минус)'),
              _track('good', artist: 'Villian', title: 'Another'),
            ],
          },
        ),
      );
      final recs = await service.getPersonalizedRecommendations(limit: 10);
      expect(recs.map((t) => t.id).toList(), ['good']);
    });
  });

  group('artistTracks identity', () {
    test('rejects different-artist lookalike (substring match)', () async {
      final homonym = _SearchOnlyResolver(
        searched: [
          _track('homonym', artist: 'MADKID', title: 'Some Song'),
          _track('exact', artist: 'madk1d', title: 'My Track'),
        ],
      );
      final tracks = await homonym.artistTracks('madk1d');
      final ids = tracks.map((t) => t.id).toList();
      expect(ids, contains('exact'));
      expect(ids, isNot(contains('homonym')));
    });

    test('passes tracks whose artistId matches regardless of stylized name', () async {
      final stub = _SearchOnlyResolver(
        searched: [
          _track(
            'stylized',
            artist: 'MAD K1D',
            title: 'Track',
            source: TrackSource.youtubeMusic,
            artistId: 'UC_real',
          ),
          _track('other', artist: 'Mad Kid', title: 'Other Track'),
        ],
      );
      final tracks = await stub.artistTracks('Mad Kid', browseId: 'UC_real');
      final ids = tracks.map((t) => t.id).toList();
      expect(ids, contains('stylized'));
    });

    test('homonym YouTube channel is vetoed, canonical channel wins', () async {
      final stub = _StubResolver(
        profile: const InnertubeArtistProfile(
          name: 'VILLIAN',
          browseId: 'UC_real',
        ),
        searches: {
          'VILLIAN': [
            _track(
              'homonym',
              artist: 'VILLIAN',
              title: 'Other Channel Song',
              source: TrackSource.youtubeMusic,
              artistId: 'UC_other',
            ),
            _track(
              'real',
              artist: 'VILLIAN',
              title: 'Real Channel Song',
              source: TrackSource.youtubeMusic,
              artistId: 'UC_real',
            ),
            _track(
              'stylized',
              artist: 'VILLAIN',
              title: 'Stylized Song',
              source: TrackSource.youtubeMusic,
              artistId: 'UC_real',
            ),
          ],
        },
      );
      final tracks = await stub.artistTracks('VILLIAN');
      final ids = tracks.map((t) => t.id).toList();
      expect(ids, containsAll(<String>['real', 'stylized']));
      expect(ids, isNot(contains('homonym')));
    });

    test('catalog homonym rows are vetoed by iTunes artist id', () async {
      final stub = _StubResolver(
        searches: const {},
        catalog: (
          artistId: '42',
          tracks: [
            _track(
              'own',
              artist: 'Villian',
              title: 'Own Song',
              source: TrackSource.spotify,
              artistId: '42',
            ),
            _track(
              'homonym',
              artist: 'Villian',
              title: 'Stranger Song',
              source: TrackSource.spotify,
              artistId: '555',
            ),
            _track(
              'collab',
              artist: 'madk1d & Villian',
              title: 'Joint Song',
              source: TrackSource.spotify,
              artistId: '555',
            ),
          ],
        ),
      );
      final tracks = await stub.artistTracks('Villian');
      final ids = tracks.map((t) => t.id).toList();
      expect(ids, containsAll(<String>['own', 'collab']));
      expect(ids, isNot(contains('homonym')));
    });
  });

  group('wave eligibility quality', () {
    test('self-titled track is excluded from wave output', () async {
      // Self-titled songs (e.g. "Villian" by Villian) offer no discovery value.
      // The track "Song" by Villian differs from "Villian" so it's valid;
      // but "Villian" by Villian must be filtered even inside the wave path.
      final resolver = _StubResolver(
        related: [
          _track('self', artist: 'Villian', title: 'Villian'),
          _track('other', artist: 'Other Artist', title: 'Real Song'),
        ],
        searches: {
          'Villian': [_track('cat', artist: 'Villian', title: 'Villian')],
        },
      );
      final wave = TrackWaveService(resolver);
      final batch = await wave.nextBatch(
        _track('seed', artist: 'Villian', title: 'Some Song'),
      );
      expect(
        batch.where(
          (t) =>
              t.title.toLowerCase().trim() == 'villian' &&
              t.artist.toLowerCase().trim().contains('villian'),
        ),
        isEmpty,
      );
      expect(batch.map((t) => t.id), ['other']);
    });

    test('wave excludes seeds already seen by trackKey', () async {
      final excludedKey = TrackWaveService.trackKey(
        _track('dup', artist: 'Artist X'),
      );
      final resolver = _StubResolver(
        related: [
          _track('dup', artist: 'Artist X'),
          _track('new', artist: 'Artist Y'),
        ],
        searches: const {},
      );
      final wave = TrackWaveService(resolver);
      final batch = await wave.nextBatch(
        _track('seed', artist: 'Artist A'),
        excluded: {excludedKey},
      );
      expect(batch.map((t) => t.id), isNot(contains('dup')));
      expect(batch.map((t) => t.id), contains('new'));
    });

    test('wave drops name-squatting uploads and homonym catalog rows', () async {
      final resolver = _StubResolver(
        related: [
          _track('rel-squat', artist: 'Random Uploader', title: 'Villian'),
          _track('rel-lookalike', artist: 'Random Uploader', title: 'Villain'),
          _track('rel-ok', artist: 'Other Artist', title: 'Good Song'),
        ],
        searches: {
          'Villian': [
            _track(
              'stranger',
              artist: 'Villian',
              title: 'Stranger Song',
              source: TrackSource.spotify,
              artistId: '222',
            ),
            _track(
              'right',
              artist: 'Villian',
              title: 'Right Song',
              source: TrackSource.spotify,
              artistId: '111',
            ),
            _track(
              'squat',
              artist: 'Random Uploader',
              title: 'Villain Song',
              source: TrackSource.spotify,
            ),
          ],
        },
      );
      final wave = TrackWaveService(resolver);
      final batch = await wave.nextBatch(
        _track(
          'seed',
          artist: 'Villian',
          title: 'Some Song',
          source: TrackSource.spotify,
          artistId: '111',
        ),
      );
      final ids = batch.map((t) => t.id).toList();
      expect(ids, containsAll(<String>['rel-ok', 'right']));
      for (final bad in ['rel-squat', 'rel-lookalike', 'stranger', 'squat']) {
        expect(ids, isNot(contains(bad)));
      }
    });

    test('wave keeps only filler-free tracks and by-artist personal picks', () async {
      final resolver = _StubResolver(
        related: [
          _track('cover', artist: 'Other', title: 'Good Song (Cover)'),
          _track('slowed', artist: 'Other', title: 'Good Song Slowed'),
          _track('karaoke', artist: 'Other', title: 'Good Song Karaoke'),
          _track('beat', artist: 'Producer', title: 'Good Song type beat'),
          _track('good', artist: 'Other', title: 'Another Good Song'),
        ],
        searches: {
          'Personal Artist': [
            _track(
              'p-ok',
              artist: 'Personal Artist',
              title: 'Real Cut',
              source: TrackSource.spotify,
            ),
            _track(
              'p-squat',
              artist: 'Soundalike',
              title: 'Personal Artist Song',
              source: TrackSource.spotify,
            ),
          ],
        },
      );
      final wave = TrackWaveService(resolver);
      final batch = await wave.nextBatch(
        _track('seed', artist: 'Seed Artist', title: 'Some Song'),
        personalArtists: const ['Personal Artist'],
      );
      final ids = batch.map((t) => t.id).toList();
      expect(ids, containsAll(<String>['good', 'p-ok']));
      for (final bad in ['cover', 'slowed', 'karaoke', 'beat', 'p-squat']) {
        expect(ids, isNot(contains(bad)));
      }
    });
  });
}

/// Resolver stub that returns [searched] for all search calls, offline
/// profile/catalog defaults.
class _SearchOnlyResolver extends StreamResolver {
  final List<MediaTrack> searched;
  _SearchOnlyResolver({required this.searched});

  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async =>
      searched;

  @override
  Future<InnertubeArtistProfile?> loadArtistProfile(
    String artistName, {
    String? browseId,
  }) async =>
      null;

  @override
  Future<({String? artistId, List<MediaTrack> tracks})> loadArtistCatalog(
    String artistName, {
    int limit = 50,
    Set<String> knownTitles = const {},
  }) async =>
      (artistId: null, tracks: const <MediaTrack>[]);
}
