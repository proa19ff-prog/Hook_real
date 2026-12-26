import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/recommendations/home_mixes_service.dart';
import 'package:hook/features/recommendations/recommendation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MediaTrack track(
  String id,
  String artist,
  String title, {
  TrackSource source = TrackSource.spotify,
}) => MediaTrack(
  id: id,
  artist: artist,
  title: title,
  duration: const Duration(minutes: 3),
  artworkUrl: '',
  source: source,
  officialVia: 'catalog',
);

class FakeResolver extends StreamResolver {
  FakeResolver({this.searches = const {}, this.related = const {}});
  final Map<String, List<MediaTrack>> searches;
  final Map<String, List<MediaTrack>> related;
  final queries = <String>[];
  final anchors = <String>[];

  @override
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async {
    queries.add(query);
    return searches[query] ?? const [];
  }

  @override
  Future<List<MediaTrack>> relatedTracks(
    MediaTrack seed, {
    int limit = 20,
  }) async {
    anchors.add(seed.id);
    return related[seed.id] ?? const [];
  }

  @override
  Future<List<MediaTrack>> officialCardsForBatch(
    Iterable<MediaTrack> tracks, {
    int maxChecks = 12,
    int concurrency = 4,
  }) async => tracks.toList();
}

void main() {
  late LocalStorageService storage;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
  });

  RecommendationService make(FakeResolver resolver) {
    addTearDown(resolver.dispose);
    return RecommendationService(storage: storage, resolver: resolver);
  }

  test('a thin but known taste never gets padded with random genres', () async {
    await storage.toggleFavorite(track('fav', 'Metal Artist', 'Favorite'));
    final resolver = FakeResolver(
      searches: {
        'Metal Artist': [track('new', 'Metal Artist', 'Fresh')],
        'phonk mix': [track('noise', 'Random', 'Random beat')],
      },
    );
    final result = await make(resolver).getPersonalizedRecommendations();
    expect(resolver.queries, ['Metal Artist']);
    expect(result.map((t) => t.id), ['new']);
  });

  test(
    'same favorite from a different provider and duplicate cards are excluded',
    () async {
      await storage.toggleFavorite(track('fav', 'Artist', 'Favorite'));
      final resolver = FakeResolver(
        searches: {
          'Artist': [
            track(
              'favorite-copy',
              'Artist',
              'Favorite',
              source: TrackSource.youtubeMusic,
            ),
            track('new', 'Artist', 'Fresh'),
            track(
              'new-copy',
              'Artist',
              'Fresh',
              source: TrackSource.youtubeMusic,
            ),
          ],
        },
      );
      final result = await make(resolver).getPersonalizedRecommendations();
      expect(result.map((t) => t.id), ['new']);
    },
  );

  test(
    'discoveries draw on distinct liked artists and retain source rank',
    () async {
      await storage.toggleFavorite(track('a', 'Artist A', 'Loved A'));
      await storage.toggleFavorite(track('b', 'Artist B', 'Loved B'));
      final resolver = FakeResolver(
        related: {
          'a': [
            track('a-first', 'New A', 'Track A'),
            track('a-tail', 'Tail', 'Night chill'),
          ],
          'b': [track('b-first', 'New B', 'Track B')],
        },
      );
      final result = await make(resolver).getPersonalizedRecommendations(
        limit: 3,
        currentTime: DateTime(2026, 12, 22, 23),
      );
      expect(resolver.anchors, containsAll(['a', 'b']));
      expect(
        result.take(2).map((t) => t.id),
        unorderedEquals(['a-first', 'b-first']),
      );
      expect(result.last.id, 'a-tail');
    },
  );

  test('negative feedback is honored even without recent history', () async {
    await storage.toggleFavorite(track('fav', 'Artist', 'Loved'));
    await storage.recordListen('artist|skipped', finished: false);
    await storage.recordListen('bad artist|one', finished: false);
    await storage.recordListen('bad artist|two', finished: false);
    final resolver = FakeResolver(
      related: {
        'fav': [
          track('bad-artist', 'Bad Artist', 'Unheard'),
          track('bad-song', 'Artist', 'Skipped'),
          track('good', 'New Artist', 'Good'),
        ],
      },
    );
    final service = make(resolver);
    final result = await service.getPersonalizedRecommendations();
    expect(result.map((t) => t.id), ['good']);
    final wave = service.curateWave(resolver.related['fav']!, queue: []);
    expect(wave.map((t) => t.id), ['good']);
  });

  test('supermix does not shuffle away relevance and artist spacing', () async {
    await storage.toggleFavorite(track('fav', 'Artist', 'Loved'));
    final resolver = FakeResolver(
      related: {
        'fav': [
          track('a', 'New A', 'First'),
          track('b', 'New B', 'Second'),
          track('c', 'New C', 'Third'),
          track('d', 'New D', 'Fourth'),
        ],
      },
    );
    final service = make(resolver);
    final expected = await service.getPersonalizedRecommendations(limit: 4);
    final result = await HomeMixesService(service)
        .mixTracks(const HomeMix(id: 'supermix', seedQuery: ''), limit: 4);
    expect(result.map((t) => t.id), expected.map((t) => t.id));
  });
}
