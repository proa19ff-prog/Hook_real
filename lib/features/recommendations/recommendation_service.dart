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

  /// Artist identity key -> platform-scoped canonical artist id per source.
  final Map<String, Map<TrackSource, String>> hints;

  const _TasteProfile({
    required this.affinity,
    required this.display,
    required this.plays,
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
  })  : _storage = storage, // ignore: prefer_initializing_formals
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
    final ranked = profile.affinity.entries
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
        final hours = (nowMs - stamp) / 3600000.0;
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
    _storage.getListenFeedback().forEach((key, value) {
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
    final platformId = (wantedId != null &&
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
    for (final track in history) {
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

    final artists = profile.isEmpty ? <String>[] : topPersonalArtists(limit: 2);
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
    final eligible = canonical
        .where(
          (track) => _isRecommendable(
            track,
            dislikedArtists: dislikedArtists,
            blockedIds: blockedIds,
            blockedKeys: blockedKeys,
          ),
        )
        .toList();
    if (eligible.isEmpty) return const [];
    return _applyDjCurator(eligible, limit: limit);
  }

  /// Generates a personalized queue of recommended tracks by evaluating
  /// candidates through the multi-objective scoring formula:
  ///
  /// S(u, i, t) = (α * Sim_collab + β * Sim_audio + γ * Seq_trans) *
  ///              Φ_reward(u, i) * Ψ_fatigue(u, i, t) +
  ///              ε * Explore(i)
  ///
  /// Followed by DPP diversification and Markov duration smoothing.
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
    if (artistSeeds.length < 3) {
      final shuffled = List<String>.from(popularStarters)..shuffle();
      for (final starter in shuffled) {
        if (artistSeeds.length >= 3) break;
        if (_genericStarters.contains(starter.toLowerCase())) continue;
        final key = ArtistIdentity.artistKey(starter);
        if (dislikedArtists.contains(key) || !seedKeys.add(key)) continue;
        artistSeeds.add(starter);
      }
    }

    // 2. Candidate generation: artist catalog searches gated by credit
    // identity, plus the related feed of the strongest known recording for
    // discovery of new artists.
    final candidatePool = <MediaTrack>[];
    final seenIds = <String>{};
    final seenTitleArtist = <String>{};
    void addCandidates(Iterable<MediaTrack> list) {
      for (final track in list) {
        if (seenIds.add(_providerKey(track)) &&
            seenTitleArtist.add(_titleArtistKey(track))) {
          candidatePool.add(track);
        }
      }
    }

    Future<void> collectArtistSeed(String artist) async {
      try {
        final results = await _resolver.search(
          query: artist,
          includeSoundCloud: true,
          includeSpotify: true,
        );
        // A performer-name query also returns tracks by unrelated acts that
        // merely share the word ("Villian" by a random uploader). Only
        // recordings actually credited to the seed artist are candidates.
        addCandidates(
          results.where((t) => _creditsSeed(t, artist, profile)),
        );
      } catch (_) {}
    }

    final anchor = _discoveryAnchor(favorites, history, profile);
    Future<void> collectDiscovery() async {
      if (anchor == null) return;
      try {
        final related = await _resolver.relatedTracks(anchor, limit: 24);
        // A related feed suggests compositions; it never puts its own
        // uploads into the queue. Only official cards of those compositions
        // get through (or nothing when no official release exists).
        final cards = await _resolver.officialCardsForBatch(
          related,
          maxChecks: 12,
        );
        addCandidates(cards);
      } catch (_) {}
    }

    await Future.wait<void>([
      for (final artist in artistSeeds) collectArtistSeed(artist),
      collectDiscovery(),
    ]);

    var canonicalPool = await _resolver.officialCardsForBatch(
      candidatePool,
      maxChecks: 16,
    );
    if (canonicalPool.length < 10) {
      for (final starter in _genericStarters) {
        try {
          final fallbacks = await _resolver.search(
            query: starter,
            includeSoundCloud: true,
            includeSpotify: true,
          );
          addCandidates(fallbacks);
        } catch (_) {}
        if (candidatePool.length >= 25) break;
      }
      canonicalPool = await _resolver.officialCardsForBatch(
        candidatePool,
        maxChecks: 16,
      );
    }

    final eligible = canonicalPool
        .where(
          (track) => _isRecommendable(
            track,
            dislikedArtists: dislikedArtists,
            blockedIds: blockedIds,
            blockedKeys: blockedKeys,
          ),
        )
        .toList();
    if (eligible.isEmpty) return const [];

    // 3. Dynamic Alpha, Beta, Gamma weights: niche sessions with long tracks
    // favor acoustic resonance (Beta), mainstream sessions favor the
    // collaborative graph (Alpha).
    final avgSessionDurationSec = _avgSessionSeconds(history);
    final isNicheSession =
        avgSessionDurationSec > 300 ||
        artistSeeds.any((seed) {
          final lower = seed.toLowerCase();
          return lower.contains('phonk') || lower.contains('ambient');
        });
    final alpha = isNicheSession ? 0.25 : 0.50; // Sim_collab
    final beta = isNicheSession ? 0.50 : 0.25; // Sim_audio
    const gamma = 0.25; // Seq_trans
    const epsilon = 0.28; // Explore

    final totalHistorySize = max(1, history.length);
    final lastPlayedArtists = history.isEmpty
        ? const <String>{}
        : _artistKeysOf(history.first);
    final recentArtists = <String>{
      for (final track in history.take(3)) ..._artistKeysOf(track),
    };
    final hour = now.hour;

    // 4. Score each candidate for the listener at this moment.
    final scoredCandidates = <_ScoredTrack>[];
    for (final track in eligible) {
      final creditKeys = _artistKeysOf(track);

      // A. Core compatibility
      // 1. Sim_collab: overlap with the listener's favorite/history artists
      final simCollab =
          (_affinityOf(track, profile) / 10.0).clamp(0.0, 1.0);

      // 2. Sim_audio: duration resonance with the current listening session
      final trackDurSec = track.duration.inSeconds;
      final simAudio = trackDurSec <= 0
          ? 0.6
          : exp(
              -(trackDurSec - avgSessionDurationSec).abs() /
                  max(60, avgSessionDurationSec),
            ).clamp(0.1, 1.0);

      // 3. Seq_trans: continuity with the last track + time-of-day fit
      double seqTrans = 0.5;
      if (lastPlayedArtists.any(creditKeys.contains)) {
        seqTrans += 0.3; // artist continuity
      }
      final titleLower = track.title.toLowerCase();
      if ((hour >= 22 || hour < 6) &&
          (titleLower.contains('night') ||
              titleLower.contains('lo-fi') ||
              titleLower.contains('phonk') ||
              titleLower.contains('chill'))) {
        seqTrans += 0.25;
      } else if (hour >= 6 &&
          hour < 12 &&
          (titleLower.contains('acoustic') ||
              titleLower.contains('morning') ||
              titleLower.contains('pop'))) {
        seqTrans += 0.2;
      }
      seqTrans = seqTrans.clamp(0.1, 1.0);

      final compatibilityCore =
          (alpha * simCollab) + (beta * simAudio) + (gamma * seqTrans);

      // B. Multi-task engagement multiplier: Phi_reward(u, i)
      final trackPlays = _playsOf(track, profile);
      var phiReward = 1.0;
      if (trackPlays >= 2) phiReward += 1.8; // repeat / favorite factor

      // C. Fatigue & freshness: recently played artists rest for a while
      final psiFatigue =
          recentArtists.any(creditKeys.contains) ? 0.65 : 1.0;

      // D. Exploration bonus: UCB over unfamiliar artists, damped for known
      final knownArtist =
          creditKeys.any(profile.affinity.containsKey);
      final novelty = knownArtist ? 0.2 : 1.0;
      final ucb = sqrt(
        (2.0 * log(totalHistorySize + 2)) / (trackPlays + 1.0),
      );
      final exploreTerm = epsilon * ucb * novelty;

      final score =
          (compatibilityCore * phiReward * psiFatigue) + exploreTerm;
      scoredCandidates.add(_ScoredTrack(track: track, score: score));
    }

    scoredCandidates.sort((a, b) => b.score.compareTo(a.score));
    return _applyDjCurator(
      scoredCandidates.map((s) => s.track).toList(),
      limit: limit,
    );
  }

  /// Picks the strongest already-known recording as the seed for related
  /// discovery: favorites first, then history, by artist affinity.
  static MediaTrack? _discoveryAnchor(
    List<MediaTrack> favorites,
    List<MediaTrack> history,
    _TasteProfile profile,
  ) {
    MediaTrack? best;
    var bestWeight = 0.0;
    for (final track in [...favorites, ...history]) {
      final weight = _affinityOf(track, profile);
      if (weight > bestWeight) {
        bestWeight = weight;
        best = track;
      }
    }
    return best;
  }

  static int _avgSessionSeconds(List<MediaTrack> history) {
    final durations = history
        .take(5)
        .map((t) => t.duration.inSeconds)
        .where((seconds) => seconds > 30)
        .toList();
    if (durations.isEmpty) return 210;
    return durations.fold<int>(0, (a, b) => a + b) ~/ durations.length;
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
    final pool = candidates.where((track) {
      if (_resolver.isReportedReupload(track)) return false;
      final assessment = RecordingAuthenticity.assess(track);
      if (!RecordingAuthenticity.isAcceptableForRecommendation(
        assessment,
        quality: quality,
        allowVariant: true,
      )) {
        return false;
      }
      return !_artistKeysOf(track).any(disliked.contains) &&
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
        if (batch.length % 4 == 3 && artists.any(profile.affinity.containsKey)) {
          cost += 12;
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

  /// DJ-curator post-processing: preserves score order while enforcing DPP
  /// diversification (same artist spread at least 3-4 tracks apart) and
  /// eliminating abrupt duration jumps.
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
      final prevTrack = curatedQueue.last;

      var bestCandidateIdx = -1;
      var bestPenalty = double.infinity;

      for (var i = 0; i < remainingPool.length; i++) {
        final candidate = remainingPool[i];
        var penalty = i.toDouble(); // Preserves general score ordering

        // Determinantal Point Process (DPP): penalize recent artists.
        for (var back = 0; back < min(3, curatedQueue.length); back++) {
          final past = curatedQueue[curatedQueue.length - 1 - back];
          if (_sharesArtist(candidate, past)) {
            penalty += (3 - back) * 15.0;
          }
        }

        // Markov tempo / duration smoothing: penalize extreme jumps (> 2.5x).
        final prevSec = max(60, prevTrack.duration.inSeconds);
        final candSec = max(60, candidate.duration.inSeconds);
        final ratio = candSec / prevSec;
        if (ratio > 2.5 || ratio < 0.4) {
          penalty += 8.0;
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
