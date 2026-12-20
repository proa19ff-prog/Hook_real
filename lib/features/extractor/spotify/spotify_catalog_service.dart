import 'dart:convert';

import 'package:dio/dio.dart';

import '../../../core/diagnostics/playback_diagnostics.dart';
import '../artist_identity.dart';
import '../models/media_track.dart';

class SpotifyCatalogService {
  final Dio _dio;
  final Map<String, List<MediaTrack>> _cache = {};
  final Map<String, ({String? artistId, List<MediaTrack> tracks})>
      _artistCatalogCache = {};
  final Map<String, List<Map<String, dynamic>>> _lookupCache = {};

  SpotifyCatalogService({Dio? dio}) : _dio = dio ?? Dio();

  static final _cyrillic = RegExp(r'[а-яё]', caseSensitive: false);
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const _maxExactCandidates = 5;

  /// Searches tracks from the global streaming catalog (Spotify / Studio releases).
  /// Cyrillic queries go to the Russian storefront: the default US one is
  /// missing most Russian releases.
  Future<List<MediaTrack>> searchTracks(
    String query, {
    int limit = 25,
    String? country,
  }) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return const [];
    final storefront =
        country ?? (_cyrillic.hasMatch(cleanQuery) ? 'ru' : 'us');
    final cacheKey =
        '${storefront.toLowerCase()}|${cleanQuery.toLowerCase()}|$limit';
    final cached = _cache[cacheKey];
    if (cached != null) return List.unmodifiable(cached);

    try {
      final body = await _get('https://itunes.apple.com/search', {
        'term': cleanQuery,
        'entity': 'song',
        'limit': limit,
        'country': storefront,
      });

      if (body == null || body.isEmpty) return const [];

      final data = jsonDecode(body) as Map<String, dynamic>;
      final results = data['results'] as List?;
      if (results == null || results.isEmpty) return const [];

      final tracks = <MediaTrack>[];
      for (final item in results) {
        if (item is! Map<String, dynamic>) continue;
        final trackId = item['trackId']?.toString();
        final trackName = item['trackName'] as String?;
        final artistName = item['artistName'] as String?;
        final albumName = item['collectionName'] as String?;
        final durationMs = (item['trackTimeMillis'] as num?)?.toInt() ?? 0;
        final rawArt = item['artworkUrl100'] as String? ?? '';

        if (trackId == null || trackName == null || artistName == null) {
          continue;
        }

        // Upgrade 100x100 thumbnail to crystal clear 600x600 / 1000x1000 artwork
        final highResArt = rawArt.replaceAll('100x100bb', '600x600bb');

        tracks.add(
          MediaTrack(
            id: 'sp_$trackId',
            title: trackName,
            artist: artistName,
            album: albumName,
            duration: Duration(milliseconds: durationMs),
            artworkUrl: highResArt,
            source: TrackSource.spotify,
            artistId: item['artistId']?.toString(),
            releaseDate: item['releaseDate'] as String?,
            officialVia: 'catalog',
          ),
        );
      }

      if (_cache.length >= 100) _cache.remove(_cache.keys.first);
      _cache[cacheKey] = tracks;
      return List.unmodifiable(tracks);
    } catch (error) {
      PlaybackDiagnostics.record(
        'catalog.api.failed',
        source: TrackSource.spotify.name,
        url: 'https://itunes.apple.com',
        error: error,
      );
      return const [];
    }
  }

  /// Canonical discography via the structured iTunes artist lookup:
  /// `search?entity=musicArtist` resolves the artist id, `lookup?entity=song`
  /// returns their studio releases — cleaner than text search, which scatters
  /// features and compilations across the results.
  Future<List<MediaTrack>> artistTopSongs(
    String artistName, {
    int limit = 50,
  }) async {
    final catalog = await artistCatalog(artistName, limit: limit);
    return catalog.tracks;
  }

  /// Resolves the artist on iTunes and returns the canonical discography.
  ///
  /// iTunes lists many unrelated performers under one name, so the lookup
  /// only trusts:
  ///  * exact-name `musicArtist` candidates (case/spacing-insensitive, but
  ///    punctuation counts: "Villian$" is not "Villian");
  ///  * when several candidates share the name, the one whose songs overlap
  ///    [knownTitles] (YouTube Music top songs/albums/singles) wins; without
  ///    known titles only a candidate owning recordings can be chosen, and a
  ///    name shared by several such candidates stays unresolved instead of
  ///    showing a stranger's discography;
  ///  * lookup rows that either carry the canonical artist id or credit the
  ///    artist as a primary performer (before any "feat."), so karaoke rows
  ///    and guest spots on another act's album don't leak onto the page.
  Future<({String? artistId, List<MediaTrack> tracks})> artistCatalog(
    String artistName, {
    int limit = 50,
    Set<String> knownTitles = const {},
  }) async {
    final name = artistName.trim();
    if (name.isEmpty) {
      return (artistId: null, tracks: const <MediaTrack>[]);
    }
    final storefront = _cyrillic.hasMatch(name) ? 'ru' : 'us';
    final signature = (knownTitles.toList()..sort()).join('\u0001');
    final cacheKey =
        'artist|$storefront|${name.toLowerCase()}|$limit|${signature.hashCode}';
    final cached = _artistCatalogCache[cacheKey];
    if (cached != null) {
      return (
        artistId: cached.artistId,
        tracks: List<MediaTrack>.unmodifiable(cached.tracks),
      );
    }

    try {
      final artistResults = _resultsOf(
        await _get('https://itunes.apple.com/search', {
          'term': name,
          'entity': 'musicArtist',
          'limit': 12,
          'country': storefront,
        }),
      );
      final wanted = ArtistIdentity.artistKey(name);
      final candidates = <({int id, String name})>[];
      final seenIds = <int>{};
      for (final item in artistResults) {
        final id = (item['artistId'] as num?)?.toInt();
        final got = item['artistName'] as String? ?? '';
        if (id == null) continue;
        if (ArtistIdentity.artistKey(got) != wanted) continue;
        if (seenIds.add(id)) candidates.add((id: id, name: got));
      }
      if (candidates.isEmpty) {
        return (artistId: null, tracks: const <MediaTrack>[]);
      }

      final chosen = candidates.length == 1
          ? candidates.first
          : await _chooseCandidate(
              candidates,
              storefront: storefront,
              knownTitles: knownTitles,
              limit: limit,
            );
      if (chosen == null) {
        return (artistId: null, tracks: const <MediaTrack>[]);
      }
      final canonicalId = '${chosen.id}';

      final rows = await _lookupArtistSongs(
        chosen.id,
        storefront: storefront,
        limit: limit,
      );
      final seenSongs = <String>{};
      final tracks = <MediaTrack>[];
      for (final item in rows) {
        if (item['wrapperType'] != 'track' || item['kind'] != 'song') continue;
        final track = _trackFromItem(item);
        if (track == null) continue;
        if (!_catalogRowBelongs(track, canonicalId, name)) continue;
        // Same song surfaces once per album it appears on.
        final songKey =
            '${track.title.toLowerCase()}|${track.duration.inMilliseconds}';
        if (!seenSongs.add(songKey)) continue;
        tracks.add(track);
      }
      final result = (artistId: canonicalId, tracks: tracks);
      if (_artistCatalogCache.length >= 60) {
        _artistCatalogCache.remove(_artistCatalogCache.keys.first);
      }
      _artistCatalogCache[cacheKey] = result;
      return (
        artistId: result.artistId,
        tracks: List<MediaTrack>.unmodifiable(tracks),
      );
    } catch (error) {
      PlaybackDiagnostics.record(
        'catalog.artist.failed',
        source: TrackSource.spotify.name,
        detail: name,
        error: error,
      );
      return (artistId: null, tracks: const <MediaTrack>[]);
    }
  }

  /// Picks the right performer among exact-name iTunes candidates. Known
  /// titles (from the platform artist profile the user actually opened) are
  /// the decisive signal; without an overlap (or without known titles) a
  /// candidate must uniquely own recordings, otherwise the name stays
  /// unresolved instead of showing a stranger's discography.
  Future<({int id, String name})?> _chooseCandidate(
    List<({int id, String name})> candidates, {
    required String storefront,
    required Set<String> knownTitles,
    required int limit,
  }) async {
    final known = <String>{
      for (final title in knownTitles)
        if (ArtistIdentity.titleKey(title).isNotEmpty)
          ArtistIdentity.titleKey(title),
    };
    final inspected = <({({int id, String name}) candidate, int overlap, bool owns})>[];
    for (final candidate in candidates.take(_maxExactCandidates)) {
      final rows = await _lookupArtistSongs(
        candidate.id,
        storefront: storefront,
        limit: limit,
      );
      final canonicalId = '${candidate.id}';
      var overlap = 0;
      var ownsRecordings = false;
      for (final item in rows) {
        if (item['wrapperType'] != 'track' || item['kind'] != 'song') continue;
        final track = _trackFromItem(item);
        if (track == null) continue;
        if (!_catalogRowBelongs(track, canonicalId, candidate.name)) continue;
        if (track.artistId == canonicalId) ownsRecordings = true;
        if (known.contains(ArtistIdentity.titleKey(track.title))) overlap++;
      }
      inspected.add(
        (candidate: candidate, overlap: overlap, owns: ownsRecordings),
      );
    }

    ({int id, String name})? chosen;
    var bestOverlap = 0;
    for (final entry in inspected) {
      if (entry.overlap > bestOverlap) {
        bestOverlap = entry.overlap;
        chosen = entry.candidate;
      }
    }
    if (bestOverlap > 0) return chosen;

    final owners = [
      for (final entry in inspected)
        if (entry.owns) entry.candidate,
    ];
    return owners.length == 1 ? owners.first : null;
  }

  static bool _catalogRowBelongs(
    MediaTrack track,
    String canonicalId,
    String artistName,
  ) {
    final wanted = ArtistIdentity.artistKey(artistName);
    if (wanted.isEmpty) return false;
    final wantedId = canonicalId.trim();
    final trackId = (track.artistId ?? '').trim();
    if (trackId.isNotEmpty && wantedId.isNotEmpty) {
      if (trackId == wantedId) return true;
      // The same primary name on a different iTunes artist id is a same-named
      // homonym, not a collab.
      if (ArtistIdentity.artistKey(track.artist) == wanted) return false;
    }
    return ArtistIdentity.creditedAsPrimary(track.artist, artistName);
  }

  Future<List<Map<String, dynamic>>> _lookupArtistSongs(
    int artistId, {
    required String storefront,
    required int limit,
  }) async {
    final key = '$artistId|$storefront|$limit';
    final cached = _lookupCache[key];
    if (cached != null) return cached;
    final rows = _resultsOf(
      await _get('https://itunes.apple.com/lookup', {
        'id': artistId,
        'entity': 'song',
        'limit': limit,
        'country': storefront,
      }),
    );
    if (_lookupCache.length >= 160) _lookupCache.remove(_lookupCache.keys.first);
    _lookupCache[key] = rows;
    return rows;
  }

  Future<String?> _get(String url, Map<String, dynamic> query) async {
    final res = await _dio
        .get<String>(
          url,
          queryParameters: query,
          options: Options(headers: {'User-Agent': _userAgent}),
        )
        .timeout(const Duration(seconds: 7));
    return res.data;
  }

  static List<Map<String, dynamic>> _resultsOf(String? body) {
    if (body == null || body.isEmpty) return const [];
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final results = data['results'] as List?;
      if (results == null) return const [];
      return [
        for (final item in results)
          if (item is Map<String, dynamic>) item,
      ];
    } catch (_) {
      return const [];
    }
  }

  MediaTrack? _trackFromItem(Map<String, dynamic> item) {
    final trackId = item['trackId']?.toString();
    final trackName = item['trackName'] as String?;
    final artistName = item['artistName'] as String?;
    if (trackId == null || trackName == null || artistName == null) return null;
    final rawArt = item['artworkUrl100'] as String? ?? '';
    return MediaTrack(
      id: 'sp_$trackId',
      title: trackName,
      artist: artistName,
      album: item['collectionName'] as String?,
      duration: Duration(
        milliseconds: (item['trackTimeMillis'] as num?)?.toInt() ?? 0,
      ),
      artworkUrl: rawArt.replaceAll('100x100bb', '600x600bb'),
      source: TrackSource.spotify,
      artistId: item['artistId']?.toString(),
      releaseDate: item['releaseDate'] as String?,
      officialVia: 'catalog',
    );
  }

  void close() {
    _dio.close(force: true);
  }
}
