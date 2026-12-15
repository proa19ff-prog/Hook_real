import '../artwork/artwork_service.dart';
import '../extractor/artist_identity.dart';
import '../extractor/models/media_track.dart';
import '../extractor/stream_resolver.dart';

/// Builds repeat-free batches for track radio. Clean catalog tracks from the
/// seed artist anchor each batch; related tracks, collaborating artists, and
/// personal taste tracks keep the wave surprising, varied, and playable.
class TrackWaveService {
  final StreamResolver _resolver;

  TrackWaveService(this._resolver);

  static final RegExp _junkUploadPattern = RegExp(
    r'\b(cover|tribute|karaoke|nightcore|slowed|reverb|sped|bootleg|mash ?up|type beat)\b',
  );

  static String trackKey(MediaTrack track) =>
      '${track.artist.toLowerCase().trim()}|${track.title.toLowerCase().trim()}';

  Future<List<MediaTrack>> nextBatch(
    MediaTrack seed, {
    MediaTrack? relatedSeed,
    Set<String> excluded = const {},
    int limit = 12,
    List<String> personalArtists = const [],
  }) async {
    if (limit <= 0) return const [];
    final sourceForRelated = relatedSeed ?? seed;
    final split = ArtworkService.splitArtists(seed.artist);
    final primary = split.isNotEmpty ? split.first : seed.artist;
    final secondary = split.length > 1 ? split[1] : null;

    Future<List<MediaTrack>> guard(Future<List<MediaTrack>> request) =>
        request.catchError((Object _) => const <MediaTrack>[]);

    final seedArtistKeys = _artistKeys(seed.artist);
    final personal = <String>[
      for (final artist in personalArtists.take(2))
        if (!seedArtistKeys.contains(ArtistIdentity.artistKey(artist))) artist,
    ];

    final results = await Future.wait([
      guard(_resolver.relatedTracks(sourceForRelated, limit: 24)),
      guard(_resolver.search(query: primary, sources: {TrackSource.spotify})),
      if (secondary != null)
        guard(
          _resolver.search(query: secondary, sources: {TrackSource.spotify}),
        ),
      for (final artist in personal)
        guard(_resolver.search(query: artist, sources: {TrackSource.spotify})),
    ]);

    final related = results[0];
    final primaryTracks = results[1];
    var secondaryTracks = const <MediaTrack>[];
    var personalStartIdx = 2;
    if (secondary != null) {
      secondaryTracks = results[2];
      personalStartIdx = 3;
    }
    final personalBatches = results.skip(personalStartIdx).toList(
      growable: false,
    );

    final seen = <String>{
      ...excluded.map((key) => key.toLowerCase().trim()),
      trackKey(seed),
    };
    final protectedNames = _protectedArtistShapes(seed, relatedSeed);

    // The seed artist's own slice must actually credit them: a query for
    // "Villian" also returns tracks merely titled that way by other uploaders.
    // When the seed carries a canonical catalog artist id, it vetoes
    // same-named homonyms outright.
    final seedPlatformId =
        seed.source == TrackSource.spotify ? _cleanId(seed.artistId) : null;
    final eligiblePrimary = [
      for (final track in primaryTracks)
        if (_eligible(track, seed, seen, protectedNames) &&
            ArtistIdentity.belongsTo(
              track,
              artistName: primary,
              platformArtistId: seedPlatformId,
            ))
          track,
    ];

    final eligibleSecondary = [
      for (final track in secondaryTracks)
        if (_eligible(track, seed, seen, protectedNames) &&
            (secondary == null ||
                ArtistIdentity.creditsArtist(track.artist, secondary)))
          track,
    ];

    final eligiblePersonal = <MediaTrack>[];
    for (var i = 0; i < personalBatches.length; i++) {
      final artist = personal[i];
      for (final track in personalBatches[i]) {
        if (_eligible(track, seed, seen, protectedNames) &&
            ArtistIdentity.creditsArtist(track.artist, artist)) {
          eligiblePersonal.add(track);
        }
      }
    }

    final eligibleRelated = related
        .where((t) => _eligible(t, seed, seen, protectedNames))
        .toList();

    final output = <MediaTrack>[];
    var rIdx = 0, pIdx = 0, sIdx = 0, persIdx = 0;

    while (output.length < limit &&
        (rIdx < eligibleRelated.length ||
            pIdx < eligiblePrimary.length ||
            sIdx < eligibleSecondary.length ||
            persIdx < eligiblePersonal.length)) {
      // 1. Up to two related discoveries
      for (
        var i = 0;
        i < 2 && rIdx < eligibleRelated.length && output.length < limit;
        i++
      ) {
        final track = eligibleRelated[rIdx++];
        if (seen.add(trackKey(track))) output.add(track);
      }
      // 2. One familiar artist release
      if (pIdx < eligiblePrimary.length && output.length < limit) {
        final track = eligiblePrimary[pIdx++];
        if (seen.add(trackKey(track))) output.add(track);
      }
      // 3. One collaborating artist track if present
      if (sIdx < eligibleSecondary.length && output.length < limit) {
        final track = eligibleSecondary[sIdx++];
        if (seen.add(trackKey(track))) output.add(track);
      }
      // 4. One personal rotation track
      if (persIdx < eligiblePersonal.length && output.length < limit) {
        final track = eligiblePersonal[persIdx++];
        if (seen.add(trackKey(track))) output.add(track);
      }
    }

    // Fallback: if output hasn't reached limit, drain any remaining candidates
    final remaining = [
      ...eligiblePrimary.skip(pIdx),
      ...eligibleSecondary.skip(sIdx),
      ...eligibleRelated.skip(rIdx),
      ...eligiblePersonal.skip(persIdx),
    ];
    for (final track in remaining) {
      if (output.length >= limit) break;
      if (seen.add(trackKey(track))) output.add(track);
    }

    return output;
  }

  bool _eligible(
    MediaTrack track,
    MediaTrack seed,
    Set<String> seen,
    Set<String> protectedNames,
  ) {
    if (seen.contains(trackKey(track))) return false;
    if (ArtistIdentity.isSelfTitled(track)) return false;
    final seconds = track.duration.inSeconds;
    if (seconds > 0 && (seconds < 60 || seconds > 600)) return false;

    final seedTags = StreamResolver.variantTags(seed.title);
    final trackTags = StreamResolver.variantTags(track.title);
    if (seedTags.isEmpty && trackTags.isNotEmpty) return false;

    // Related feeds contain a lot of covers, karaoke and reposts. These are
    // useful only when the seed itself explicitly asks for an alternate version.
    if (seedTags.isEmpty) {
      if (StreamResolver.looksLikeJunkTitle(track.title)) return false;
      final raw = '${track.title} ${track.artist}'.toLowerCase();
      if (_junkUploadPattern.hasMatch(raw)) return false;
    }

    // Name-squatting: an upload titled just like the performer being played
    // ("Villian" by an unrelated uploader, or a one-letter lookalike) is
    // filler, not a discovery. A track genuinely crediting that performer is
    // judged by the normal credit/self-title rules instead.
    if (protectedNames.isNotEmpty &&
        _looksLikeProtectedName(track.title, protectedNames) &&
        !_creditsAnyShape(track, protectedNames)) {
      return false;
    }
    return true;
  }

  static String? _cleanId(String? raw) {
    final id = (raw ?? '').trim();
    return id.isEmpty ? null : id;
  }

  static Set<String> _artistKeys(String artistField) => {
    for (final credit in ArtistIdentity.credits(artistField))
      if (ArtistIdentity.artistKey(credit).isNotEmpty)
        ArtistIdentity.artistKey(credit),
  };

  /// Performer names being played right now, in title-comparison shape.
  static Set<String> _protectedArtistShapes(
    MediaTrack seed,
    MediaTrack? relatedSeed,
  ) {
    final out = <String>{};
    for (final track in [seed, if (relatedSeed != null) relatedSeed]) {
      for (final credit in ArtistIdentity.credits(track.artist)) {
        final shape = ArtistIdentity.titleKey(credit);
        if (shape.isNotEmpty) out.add(shape);
      }
    }
    return out;
  }

  static bool _creditsAnyShape(MediaTrack track, Set<String> protectedNames) {
    for (final credit in ArtistIdentity.credits(track.artist)) {
      if (protectedNames.contains(ArtistIdentity.titleKey(credit))) return true;
    }
    return false;
  }

  static bool _looksLikeProtectedName(String title, Set<String> protectedNames) {
    final shape = ArtistIdentity.titleKey(title);
    if (shape.isEmpty) return false;
    final compact = shape.replaceAll(' ', '');
    if (compact.isEmpty) return false;
    for (final name in protectedNames) {
      final nameCompact = name.replaceAll(' ', '');
      if (nameCompact.isEmpty) continue;
      if (compact == nameCompact) return true;
      if (nameCompact.length >= 5 &&
          compact.length >= 4 &&
          _withinOneEdit(compact, nameCompact)) {
        return true;
      }
    }
    return false;
  }

  /// Damerau-Levenshtein distance of at most one edit (substitution, insertion,
  /// deletion or adjacent transposition) — catches "Villain"/"Villian" slips.
  static bool _withinOneEdit(String a, String b) {
    if (a == b) return true;
    if ((a.length - b.length).abs() > 1) return false;
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        i++;
        j++;
        continue;
      }
      edits++;
      if (edits > 1) return false;
      if (a.length > b.length) {
        i++;
      } else if (b.length > a.length) {
        j++;
      } else if (i + 1 < a.length &&
          j + 1 < b.length &&
          a[i] == b[j + 1] &&
          a[i + 1] == b[j]) {
        i += 2;
        j += 2;
      } else {
        i++;
        j++;
      }
    }
    if (i < a.length || j < b.length) edits++;
    return edits <= 1;
  }
}
