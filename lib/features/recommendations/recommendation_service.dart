import 'dart:math';

import '../../core/storage/local_storage_service.dart';
import '../extractor/artist_identity.dart';
import '../extractor/models/media_track.dart';
import '../extractor/recording_authenticity.dart';
import '../extractor/stream_resolver.dart';

/// Listening taste distilled from the device's own signals: favorites,
/// history and replay counters.
class _TasteProfile {
  /// Artist identity key -> affinity weight.
  final Map<String, double> affinity;

  /// Artist identity key -> display name (first spelling seen).
  final Map<String, String> display;

  /// Artist identity key -> accumulated listening count.
  final Map<String, int> plays;

  final Map<String, int> feedback;

  /// Artist identity key -> platform-scoped canonical artist id per source.
  final Map<String, Map<TrackSource, String>> hints;

  const _TasteProfile({
    required this.affinity,
    required this.display,
    required this.plays,
    required this.feedback,
    required this.hints,
  });

  bool get isEmpty => affinity.isEmpty;
}

class RecommendationService {
  final LocalStorageService _storage;
  final StreamResolver _resolver;

  RecommendationService({
    required LocalStorageService storage,
    required StreamResolver resolver,
  }) : _storage = storage, // ignore: prefer_initializing_formals
       _resolver = resolver; // ignore: prefer_initializing_formals

  static const List<String> popularStarters = [
    'The Weeknd',
    'Alan Walker',
    'Imagine Dragons',
    'Dua Lipa',
    'Arctic Monkeys',
    'Eminem',
    'Phonk mix',
    'Miyagi',
    'Billie Eilish',
    'Kizaru',
    'Post Malone',
    'DVRST',
    'Hans Zimmer',
    'Interworld',
  ];

  /// Starters that name a mood/genre mix rather than a performer. They top up
  /// a thin candidate pool but are never used as artist seeds.
  static const Set<String> _genericStarters = {'phonk mix'};

  /// Artist names with the strongest listening signals — the wave blends one
  /// catalog track per artist into every batch so radio gravitates toward
  /// the listener's own taste. Favorites weigh most, then history recency,
  /// then real replay counts fading with idle time.
  List<String> topPersonalArtists({int limit = 2}) {
    if (limit <= 0) return const [];
    final profile = _buildProfile(DateTime.now());
    final blocked = _dislikedKeys();
    final ranked =
        profile.affinity.entries
            .where((e) => !blocked.contains(e.key) && e.value > 0)
            .toList()
          ..sort((a, b) {
            final byScore = b.value.compareTo(a.value);
            if (byScore != 0) return byScore;
            return a.key.compareTo(b.key);
          });
    return [
      for (final entry in ranked.take(limit))
        profile.display[entry.key] ?? entry.key,
    ];
  }

  _TasteProfile _buildProfile(DateTime now) {
    final affinity = <String, double>{};
    final display = <String, String>{};
    final plays = <String, int>{};
    final hints = <String, Map<TrackSource, String>>{};

    void bump(String credit, double delta) {
      final key = ArtistIdentity.artistKey(credit);
      if (key.isEmpty) return;
      display.putIfAbsent(key, () => credit);
      affinity[key] = (affinity[key] ?? 0.0) + delta;
    }

    void addPlays(String key, int count) {
      if (key.isEmpty || count <= 0) return;
      plays[key] = (plays[key] ?? 0) + count;
    }

    void addTrackSignals(MediaTrack track, double weight, int playWeight) {
      final credits = ArtistIdentity.credits(track.artist);
      for (var i = 0; i < credits.length; i++) {
        final credit = credits[i];
        final key = ArtistIdentity.artistKey(credit);
        if (key.isEmpty) continue;
        bump(credit, i == 0 ? weight : weight * 0.45);
        addPlays(key, i == 0 ? playWeight : playWeight ~/ 2);
        if (i == 0) {
          final artistId = (track.artistId ?? '').trim();
          if (artistId.isNotEmpty) {
            hints
                .putIfAbsent(key, () => {})
                .putIfAbsent(track.source, () => artistId);
          }
        }
      }
    }

    for (final track in _storage.getFavorites()) {
      addTrackSignals(track, 3.5, 3);
    }
    final history = _storage.getHistory();
    for (var index = 0; index < history.length; index++) {
      addTrackSignals(history[index], 1.2 / (1.0 + index * 0.05), 1);
    }

    // Replay counters recorded on the device sharpen the profile further:
    // repeated plays strengthen an artist's pull, stale ones fade out.
    final counts = _storage.getPlayCounts();
    final stamps = _storage.getPlayTimestamps();
    final nowMs = now.millisecondsSinceEpoch;
    counts.forEach((key, count) {
      final rawArtist = key.split('|').first.trim();
      if (rawArtist.isEmpty || count <= 0) return;
      var weight = min(count.toDouble(), 12.0) * 0.4;
      final stamp = stamps[key];
      if (stamp != null) {
        final hours = max(0, nowMs - stamp) / 3600000.0;
        weight *= 1.0 / (1.0 + hours / 48.0);
      }
      final credits = ArtistIdentity.credits(rawArtist);
      for (var i = 0; i < credits.length; i++) {
        final credit = credits[i];
        final idKey = ArtistIdentity.artistKey(credit);
        if (idKey.isEmpty) continue;
        bump(credit, i == 0 ? weight : weight * 0.45);
        addPlays(idKey, i == 0 ? count : count ~/ 2);
      }
    });

    // A start alone is weak evidence. Balance it against manual early
    // skips and completed plays, with a much smaller weight for old events.
    final feedback = _storage.getListenFeedback();
    feedback.forEach((key, value) {
      final artist = ArtistIdentity.credits(key.split('|').first).firstOrNull;
      if (artist == null) return;
      final age = max(0, nowMs - (stamps[key] ?? nowMs));
      final decay = 1 / (1 + age / const Duration(days: 7).inMilliseconds);
      bump(artist, value * (value < 0 ? 2.0 : 1.6) * decay);
    });

    return _TasteProfile(
      affinity: affinity,
      display: display,
      plays: plays,
      feedback: feedback,
      hints: hints,
    );
  }

  Set<String> _dislikedKeys() {
    final out = <String>{};
    for (final raw in _storage.getDislikedArtists()) {
      final credits = ArtistIdentity.credits(raw);
      if (credits.isEmpty) {
        final key = ArtistIdentity.artistKey(raw);
        if (key.isNotEmpty) out.add(key);
        continue;
      }
      for (final credit in credits) {
        final key = ArtistIdentity.artistKey(credit);
        if (key.isNotEmpty) out.add(key);
      }
    }
    return out;
  }

  /// Sums the listener's affinity for the track's credited performers; the
  /// primary credit counts in full, guests at half weight.
  static double _affinityOf(MediaTrack track, _TasteProfile profile) {
    final credits = ArtistIdentity.credits(track.artist);
    var total = 0.0;
    for (var i = 0; i < credits.length; i++) {
      final weight =
          profile.affinity[ArtistIdentity.artistKey(credits[i])] ?? 0.0;
      total += i == 0 ? weight : weight * 0.5;
    }
    return total;
  }

  static int _playsOf(MediaTrack track, _TasteProfile profile) {
    var best = 0;
    for (final credit in ArtistIdentity.credits(track.artist)) {
      final count = profile.plays[ArtistIdentity.artistKey(credit)] ?? 0;
      if (count > best) best = count;
    }
    return best;
  }

  /// Identity check for an artist-seeded candidate: the track must actually
  /// credit [artistName]. When the taste profile knows that artist's canonical
  /// id on the candidate's platform, a same-named homonym is vetoed.
  static bool _creditsSeed(
    MediaTrack track,
    String artistName,
    _TasteProfile profile,
  ) {
    final wantedId =
        profile.hints[ArtistIdentity.artistKey(artistName)]?[track.source];
    final candidateId = (track.artistId ?? '').trim();
    final platformId =
        (wantedId != null &&
            wantedId.trim().isNotEmpty &&
            candidateId.isNotEmpty)
        ? wantedId
        : null;
    return ArtistIdentity.belongsTo(
      track,
      artistName: artistName,
      platformArtistId: platformId,
    );
  }

  /// Generates themed or literal-query recommendations (home mixes, personal
  /// query mixes). Tracks the listener already heard are suppressed, disliked
  /// artists, self-titled placeholders and filler versions never surface.
  Future<List<MediaTrack>> getRecommendationsForQueries(
    List<String> queries, {
    int limit = 25,
  }) async {
    if (limit <= 0) return const [];
    final now = DateTime.now();
    final dislikedArtists = _dislikedKeys();
    final history = _storage.getHistory();
    final profile = _buildProfile(now);

    // Block history tracks by BOTH provider id AND (artist|title) key so a
    // Spotify-history version still suppresses a SoundCloud re-post.
    final blockedIds = <String>{};
    final blockedKeys = _storage.getHiddenSongs();
    for (final track in [...history, ..._storage.getFavorites()]) {
      blockedIds.add(_providerKey(track));
      blockedKeys.add(_titleArtistKey(track));
    }

    final candidatePool = <MediaTrack>[];
    final seenIds = <String>{};
    final seenTitleArtist = <String>{};
    void addCandidate(MediaTrack track) {
      if (seenIds.add(_providerKey(track)) &&
          seenTitleArtist.add(_titleArtistKey(track))) {
        candidatePool.add(track);
      }
    }

    for (final query in queries) {
      final trimmed = query.trim();
      if (trimmed.isEmpty) continue;
      try {
        final results = await _resolver.search(
          query: trimmed,
          includeSoundCloud: true,
          includeSpotify: true,
        );
        for (final track in results) {
          addCandidate(track);
        }
      } catch (_) {}
    }

    final artists = candidatePool.isEmpty && !profile.isEmpty
        ? topPersonalArtists(limit: 2)
        : <String>[];
    for (final artist in artists) {
      if (dislikedArtists.contains(ArtistIdentity.artistKey(artist))) continue;
      try {
        final results = await _resolver.search(
          query: artist,
          includeSoundCloud: false,
          includeSpotify: true,
        );
        // A performer-name query also matches tracks merely *titled* like the
        // artist; only recordings actually credited to them are candidates.
        for (final track in results) {
          if (_creditsSeed(track, artist, profile)) addCandidate(track);
        }
      } catch (_) {}
    }

    // Taste picks the compositions; canonical official releases are what
    // actually reaches the queue.
    final canonical = await _resolver.officialCardsForBatch(
      candidatePool,
      maxChecks: 16,
    );
    final eligible = _dedupe(canonical)
        .where(
          (track) => _isRecommendable(
            track,
            dislikedArtists: dislikedArtists,
            blockedIds: blockedIds,
            blockedKeys: blockedKeys,
            profile: profile,
          ),
        )
        .toList();
    if (eligible.isEmpty) return const [];
    return _applyDjCurator(eligible, limit: limit);
  }

  /// Builds a personalized queue using artist affinity, ranked related tracks,
  /// recording quality, prior feedback and moderate artist spacing.
  Future<List<MediaTrack>> getPersonalizedRecommendations({
    int limit = 25,
    DateTime? currentTime,
  }) async {
    if (limit <= 0) return const [];
    final now = currentTime ?? DateTime.now();
    final favorites = _storage.getFavorites();
    final history = _storage.getHistory();
    final dislikedArtists = _dislikedKeys();
    final profile = _buildProfile(now);

    // Never hand back an exact favorite again, nor anything the listener has
    // recently heard (matched by provider id and by recording identity).
    final blockedIds = <String>{};
    final blockedKeys = _storage.getHiddenSongs();
    for (final track in favorites) {
      blockedIds.add(_providerKey(track));
      blockedKeys.add(_titleArtistKey(track));
    }
    for (final track in history) {
      blockedIds.add(_providerKey(track));
      blockedKeys.add(_titleArtistKey(track));
    }

    // 1. Seeds: the listener's strongest artists, padded with starters for a
    // fresh profile so a session always has somewhere to start.
    final artistSeeds = <String>[];
    final seedKeys = <String>{};
    final rankedArtists = profile.affinity.entries.toList()
      ..sort((a, b) {
        final byScore = b.value.compareTo(a.value);
        if (byScore != 0) return byScore;
        return a.key.compareTo(b.key);
      });
    for (final entry in rankedArtists) {
      if (artistSeeds.length >= 4) break;
      if (entry.value <= 0 || dislikedArtists.contains(entry.key)) continue;
      final name = profile.display[entry.key] ?? entry.key;
      if (seedKeys.add(entry.key)) artistSeeds.add(name);
    }
    if (profile.isEmpty && artistSeeds.length < 3) {
      final shuffled = List<String>.from(popularStarters)
        ..shuffle(Random(now.year * 10000 + now.month * 100 + now.day));
      for (final starter in shuffled) {
        if (artistSeeds.length >= 3) break;
        if (_genericStarters.contains(starter.toLowerCase())) continue;
        final key = ArtistIdentity.artistKey(starter);
        if (dislikedArtists.contains(key) || !seedKeys.add(key)) continue;
        artistSeeds.add(starter);
      }
    }

    // Candidate evidence is explicit: catalog rows of preferred artists and
    // related rankings from a few different well-liked recordings. Collect
    // results in request order, not network completion order.
    Future<List<MediaTrack>> collectArtistSeed(String artist) async {
      try {
        final results = await _resolver.search(
          query: artist,
          includeSoundCloud: true,
          includeSpotify: true,
        );
        return results.where((t) => _creditsSeed(t, artist, profile)).toList();
      } catch (_) {
        return const [];
      }
    }

    Future<List<MediaTrack>> collectDiscovery(MediaTrack anchor) async {
      try {
        final related = await _resolver.relatedTracks(anchor, limit: 18);
        return await _resolver.officialCardsForBatch(related, maxChecks: 8);
      } catch (_) {
        return const [];
      }
    }

    final anchors = _discoveryAnchors(
      favorites,
      history,
      profile,
      dislikedArtists,
    );
    final batches = await Future.wait<List<MediaTrack>>([
      for (final artist in artistSeeds) collectArtistSeed(artist),
      for (final anchor in anchors) collectDiscovery(anchor),
    ]);
    final evidence = <String, double>{};
    final candidatePool = <MediaTrack>[];
    for (var batchIndex = 0; batchIndex < batches.length; batchIndex++) {
      final batch = batches[batchIndex];
      final isRelated = batchIndex >= artistSeeds.length;
      for (var rank = 0; rank < batch.length; rank++) {
        final track = batch[rank];
        final key = _titleArtistKey(track);
        final relevance = (isRelated ? 1.0 : 0.75) / (1 + rank * 0.10);
        evidence.update(
          key,
          (old) => max(old, relevance),
          ifAbsent: () => relevance,
        );
        candidatePool.add(track);
      }
    }
    // Only users without a taste profile need a generic starter. A thin
    // personal pool should be short rather than padded with random genres.
    if (candidatePool.isEmpty && profile.isEmpty) {
      for (final starter in _genericStarters) {
        try {
          candidatePool.addAll(
            await _resolver.search(
              query: starter,
              includeSoundCloud: true,
              includeSpotify: true,
            ),
          );
        } catch (_) {}
      }
    }
    final canonicalPool = await _resolver.officialCardsForBatch(
      _dedupe(candidatePool),
      maxChecks: 16,
    );
    final eligible = _dedupe(canonicalPool)
        .where(
          (track) => _isRecommendable(
            track,
            dislikedArtists: dislikedArtists,
            blockedIds: blockedIds,
            blockedKeys: blockedKeys,
            profile: profile,
          ),
        )
        .toList();
    if (eligible.isEmpty) return const [];

    // Duration and words in a title do not reveal genre, tempo or mood.
    // Prefer actual listening signals, then source-provided related ranking.
    // Novelty has to come from related evidence, not the size of history.
    final scoredCandidates = <_ScoredTrack>[];
    for (final track in eligible) {
      final affinity = _affinityOf(track, profile);
      final normalizedAffinity = affinity / (affinity.abs() + 4);
      final relevance = evidence[_titleArtistKey(track)] ?? 0.30;
      final quality = RecordingAuthenticity.assess(track).isOfficial
          ? 0.15
          : 0.0;
      final familiarity = _playsOf(track, profile).clamp(0, 12) / 12;
      final score =
          0.95 * normalizedAffinity +
          0.85 * relevance +
          quality +
          (affinity > 0 ? 0.10 * familiarity : 0.0);
      scoredCandidates.add(_ScoredTrack(track: track, score: score));
    }
    scoredCandidates.sort((a, b) {
      final score = b.score.compareTo(a.score);
      return score != 0
          ? score
          : _providerKey(a.track).compareTo(_providerKey(b.track));
    });
    return _applyDjCurator(
      scoredCandidates.map((s) => s.track).toList(),
      limit: limit,
    );
  }

  /// Distinct favorite/recent artists avoid building discovery around just
  /// one recording. Skip hidden, disliked and negatively rated anchors.
  List<MediaTrack> _discoveryAnchors(
    List<MediaTrack> favorites,
    List<MediaTrack> history,
    _TasteProfile profile,
    Set<String> disliked,
  ) {
    final hidden = _storage.getHiddenSongs();
    final pool = _dedupe([...favorites, ...history])
        .where(
          (track) =>
              _affinityOf(track, profile) > 0 &&
              !hidden.contains(_titleArtistKey(track)) &&
              !_artistKeysOf(track).any(disliked.contains) &&
              !_negativeTrack(track, profile),
        )
        .toList();
    pool.sort(
      (a, b) => _affinityOf(b, profile).compareTo(_affinityOf(a, profile)),
    );
    final seenArtists = <String>{};
    final out = <MediaTrack>[];
    for (final track in pool) {
      final artists = _artistKeysOf(track);
      if (artists.any(seenArtists.contains)) continue;
      seenArtists.addAll(artists);
      out.add(track);
      if (out.length == 3) break;
    }
    return out;
  }

  /// Exact negative feedback remains useful after a song leaves recent history.
  static bool _negativeTrack(MediaTrack track, _TasteProfile profile) =>
      (profile.feedback['${track.artist.toLowerCase().trim()}|${track.title.toLowerCase().trim()}'] ??
          0) <
      0;

  static List<MediaTrack> _dedupe(Iterable<MediaTrack> tracks) {
    final bySong = <String, MediaTrack>{};
    for (final track in tracks) {
      final key = _titleArtistKey(track);
      final old = bySong[key];
      if (old == null ||
          (!RecordingAuthenticity.assess(old).isOfficial &&
              RecordingAuthenticity.assess(track).isOfficial)) {
        bySong[key] = track;
      }
    }
    final seenIds = <String>{};
    return bySong.values
        .where((track) => seenIds.add(_providerKey(track)))
        .toList();
  }

  /// Preserve the source's related-track ranking within each group. Space
  /// out familiar voices and try a new artist every fourth slot when possible.
  List<MediaTrack> curateWave(
    List<MediaTrack> candidates, {
    required List<MediaTrack> queue,
    int limit = 12,
  }) {
    final disliked = _dislikedKeys();
    final profile = _buildProfile(DateTime.now());
    final seen = {
      ..._storage.getHiddenSongs(),
      ...queue.map(_titleArtistKey),
      ..._storage.getHistory().map(_titleArtistKey),
    };
    final quality = RecommendationQuality.current;
    final pool = _dedupe(candidates).where((track) {
      if (_resolver.isReportedReupload(track)) return false;
      final assessment = RecordingAuthenticity.assess(track);
      if (!RecordingAuthenticity.isAcceptableForRecommendation(
        assessment,
        quality: quality,
        allowVariant: true,
      )) {
        return false;
      }
      return !_negativeTrack(track, profile) &&
          _affinityOf(track, profile) >= -1.5 &&
          !_artistKeysOf(track).any(disliked.contains) &&
          seen.add(_titleArtistKey(track));
    }).toList();
    final recent = queue.reversed.take(3).map(_artistKeysOf).toList();
    final batch = <MediaTrack>[];
    while (batch.length < limit && pool.isNotEmpty) {
      var best = double.infinity;
      var pick = 0;
      for (var i = 0; i < pool.length; i++) {
        final artists = _artistKeysOf(pool[i]);
        final affinity = _affinityOf(pool[i], profile).clamp(-5.0, 5.0);
        var cost = i.toDouble() - affinity;
        for (var back = 0; back < recent.length; back++) {
          if (artists.any(recent[back].contains)) cost += (3 - back) * 9;
        }
        if (batch.length % 4 == 3 &&
            artists.any(profile.affinity.containsKey)) {
          cost += 3;
        }
        if (cost < best) {
          best = cost;
          pick = i;
        }
      }
      final next = pool.removeAt(pick);
      batch.add(next);
      recent.insert(0, _artistKeysOf(next));
      if (recent.length > 3) recent.removeLast();
    }
    return batch;
  }

  /// Final quality gate shared by every recommendation path.
  bool _isRecommendable(
    MediaTrack track, {
    required Set<String> dislikedArtists,
    required Set<String> blockedIds,
    required Set<String> blockedKeys,
    required _TasteProfile profile,
  }) {
    final credits = ArtistIdentity.credits(track.artist);
    if (credits.isEmpty) return false;
    for (final credit in credits) {
      if (dislikedArtists.contains(ArtistIdentity.artistKey(credit))) {
        return false;
      }
    }
    if (blockedIds.contains(_providerKey(track))) return false;
    if (blockedKeys.contains(_titleArtistKey(track))) return false;
    if (_negativeTrack(track, profile) || _affinityOf(track, profile) < -1.5) {
      return false;
    }
    // Self-titled recordings ("Villian" by Villian) answer a seed query
    // perfectly yet carry no discovery value.
    if (ArtistIdentity.isSelfTitled(track)) return false;
    if (_resolver.isReportedReupload(track)) return false;
    final quality = RecommendationQuality.current;
    final assessment = RecordingAuthenticity.assess(track);
    if (!RecordingAuthenticity.isAcceptableForRecommendation(
      assessment,
      quality: quality,
    )) {
      return false;
    }
    if (quality != RecommendationQuality.allVersions &&
        StreamResolver.looksLikeJunkTitle(track.title)) {
      return false;
    }
    final seconds = track.duration.inSeconds;
    if (seconds > 0 && (seconds < 45 || seconds > 600)) return false;
    return true;
  }

  /// Moderate artist spacing without moving weak candidates past dozens of
  /// stronger ones.
  List<MediaTrack> _applyDjCurator(
    List<MediaTrack> rawCandidates, {
    required int limit,
  }) {
    if (rawCandidates.isEmpty || limit <= 0) return const [];

    final curatedQueue = <MediaTrack>[];
    final remainingPool = List<MediaTrack>.from(rawCandidates);

    // Pick the top scored track as anchor.
    curatedQueue.add(remainingPool.removeAt(0));

    while (curatedQueue.length < limit && remainingPool.isNotEmpty) {
      var bestCandidateIdx = -1;
      var bestPenalty = double.infinity;

      for (var i = 0; i < remainingPool.length; i++) {
        final candidate = remainingPool[i];
        var penalty = i.toDouble(); // Preserves general score ordering

        // Penalize recent artists, but not enough to swamp relevance.
        for (var back = 0; back < min(3, curatedQueue.length); back++) {
          final past = curatedQueue[curatedQueue.length - 1 - back];
          if (_sharesArtist(candidate, past)) {
            penalty += (3 - back) * 3.0;
          }
        }

        if (penalty < bestPenalty) {
          bestPenalty = penalty;
          bestCandidateIdx = i;
          if (bestPenalty == 0) break; // Optimal match found
        }
      }

      if (bestCandidateIdx >= 0) {
        curatedQueue.add(remainingPool.removeAt(bestCandidateIdx));
      } else {
        curatedQueue.add(remainingPool.removeAt(0));
      }
    }

    return curatedQueue;
  }

  static bool _sharesArtist(MediaTrack a, MediaTrack b) {
    final aKeys = _artistKeysOf(a);
    if (aKeys.isEmpty) return false;
    for (final key in _artistKeysOf(b)) {
      if (aKeys.contains(key)) return true;
    }
    return false;
  }

  static Set<String> _artistKeysOf(MediaTrack track) => {
    for (final credit in ArtistIdentity.credits(track.artist))
      if (ArtistIdentity.artistKey(credit).isNotEmpty)
        ArtistIdentity.artistKey(credit),
  };

  static String _providerKey(MediaTrack track) =>
      '${track.source.name}:${track.id}';

  /// Normalized recording identity: clean title, alternate-version tags and
  /// the sorted performer keys, used to de-dup cross-provider copies and
  /// suppress tracks the listener already heard. Tags keep filler cuts
  /// ("Song (Cover)", "Song Slowed") from colliding with the original.
  static String _titleArtistKey(MediaTrack track) => songKey(track);

  static String songKey(MediaTrack track) {
    final artists = _artistKeysOf(track).toList()..sort();
    final tags = StreamResolver.variantTags(track.title).toList()..sort();
    return '${ArtistIdentity.titleKey(track.title)}'
        '|${tags.join(',')}|${artists.join(',')}';
  }
}

class _ScoredTrack {
  final MediaTrack track;
  final double score;

  const _ScoredTrack({required this.track, required this.score});
}
