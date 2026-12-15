import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/spotify/spotify_catalog_service.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.routes);
  final Map<RegExp, String> routes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    for (final entry in routes.entries) {
      if (entry.key.hasMatch(options.uri.toString())) {
        return ResponseBody.fromString(
          entry.value,
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      }
    }
    return ResponseBody.fromString('', 404);
  }

  @override
  void close({bool force = false}) {}
}

String _json(Object body) => jsonEncode(body);

Map<String, Object> _song(
  int id,
  String name, {
  int durationMs = 150000,
  String artistName = 'Ravyn Lenae',
  int? artistId,
}) => {
  'wrapperType': 'track',
  'kind': 'song',
  'trackId': id,
  'trackName': name,
  'artistName': artistName,
  if (artistId != null) 'artistId': artistId,
  'collectionName': 'Album $id',
  'trackTimeMillis': durationMs,
  'artworkUrl100': 'https://example.com/100x100bb.jpg',
};

void main() {
  test('artist lookup resolves the id and returns the discography', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter({
        RegExp(r'/search'): _json({
          'results': [
            {'artistId': 77, 'artistName': 'Someone Else'},
            {'artistId': 42, 'artistName': 'Ravyn Lenae'},
          ],
        }),
        RegExp(r'/lookup'): _json({
          'results': [
            {'wrapperType': 'artist', 'artistId': 42, 'artistName': 'Ravyn Lenae'},
            _song(1, 'Love Me Not'),
            // Same song on a compilation: must collapse into one entry.
            _song(2, 'Love Me Not'),
            _song(3, 'Genius'),
          ],
        }),
      });
    final service = SpotifyCatalogService(dio: dio);
    addTearDown(service.close);

    final tracks = await service.artistTopSongs('Ravyn Lenae');
    expect(tracks.map((track) => track.title), ['Love Me Not', 'Genius']);
    expect(tracks.first.artworkUrl, contains('600x600bb'));
    expect(tracks.first.source.name, 'spotify');
  });

  test('unknown artist yields an empty list without throwing', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter({
        RegExp(r'/search'): _json({'results': []}),
      });
    final service = SpotifyCatalogService(dio: dio);
    addTearDown(service.close);

    expect(await service.artistTopSongs('Nobody Known'), isEmpty);
  });

  test('lookalike names are ignored and featured-only rows are dropped', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter({
        RegExp(r'/search'): _json({
          'results': [
            {'artistId': 99, 'artistName': 'Villian\$'},
            {'artistId': 98, 'artistName': 'Villain'},
            {'artistId': 42, 'artistName': 'VILLIAN'},
          ],
        }),
        RegExp(r'/lookup'): _json({
          'results': [
            {'wrapperType': 'artist', 'artistId': 42, 'artistName': 'VILLIAN'},
            _song(1, 'ДИНАСТИЯ', artistName: 'VILLIAN', artistId: 42),
            // Co-primary collab on another act's album still credits VILLIAN.
            _song(2, '8 миля', artistName: 'madk1d & VILLIAN', artistId: 555),
            // Guest spot on a stranger's record: not VILLIAN's song.
            _song(
              3,
              'Feature Junk',
              artistName: 'Sick Individuals (feat. VILLIAN)',
              artistId: 555,
            ),
            // Same-named homonym without the canonical artist id.
            _song(4, 'Homonym Song', artistName: 'Villian', artistId: 555),
          ],
        }),
      });
    final service = SpotifyCatalogService(dio: dio);
    addTearDown(service.close);

    final catalog = await service.artistCatalog('VILLIAN');
    expect(catalog.artistId, '42');
    expect(catalog.tracks.map((t) => t.title), ['ДИНАСТИЯ', '8 миля']);
  });

  test('ambiguous exact-name candidates stay unresolved without known titles', () async {
    final dio = Dio()
      ..httpClientAdapter = _FakeAdapter({
        RegExp(r'/search'): _json({
          'results': [
            {'artistId': 100, 'artistName': 'Villian'},
            {'artistId': 101, 'artistName': 'Villian'},
          ],
        }),
        RegExp(r'/lookup\?id=100'): _json({
          'results': [
            _song(1, 'Song A', artistName: 'Villian', artistId: 100),
          ],
        }),
        RegExp(r'/lookup\?id=101'): _json({
          'results': [
            _song(2, 'Song B', artistName: 'Villian', artistId: 101),
          ],
        }),
      });
    final service = SpotifyCatalogService(dio: dio);
    addTearDown(service.close);

    final unresolved = await service.artistCatalog('Villian');
    expect(unresolved.artistId, isNull);
    expect(unresolved.tracks, isEmpty);

    // Titles from the opened artist profile disambiguate the homonyms.
    final resolved = await service.artistCatalog(
      'Villian',
      knownTitles: const {'Song B'},
    );
    expect(resolved.artistId, '101');
    expect(resolved.tracks.map((t) => t.title), ['Song B']);
  });
}
