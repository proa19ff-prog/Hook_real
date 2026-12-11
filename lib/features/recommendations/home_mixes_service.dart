import 'dart:math';

import '../extractor/models/media_track.dart';
import 'recommendation_service.dart';

/// A ready-to-play themed mix: procedural cover identity, a seed query for
/// the catalog search, and a personal-artist fraction for the wave-style
/// blend.
class HomeMix {
  final String id;
  final String seedQuery;

  const HomeMix({required this.id, required this.seedQuery});
}

/// Builds the home screen's mix cards ("Supermix", "Mix of the week", ...).
/// Content is personal when a listening profile exists and falls back to the
/// starter artists otherwise — the playlists themselves always come from the
/// user's own recommendation engine, so the card is a mood shortcut, not a
/// hardcoded editorial playlist.
class HomeMixesService {
  final RecommendationService _recommendations;

  HomeMixesService(this._recommendations);

  /// Deterministic weekly rotation: the same card order for everyone all
  /// week, so "Mix of the week" actually means something.
  static List<HomeMix> weeklyMixes() {
    const pool = <HomeMix>[
      HomeMix(id: 'supermix', seedQuery: ''),
      HomeMix(id: 'weekly', seedQuery: ''),
      HomeMix(id: 'throwback', seedQuery: '2010s hits'),
      HomeMix(id: 'energy', seedQuery: 'workout hits'),
      HomeMix(id: 'night', seedQuery: 'phonk'),
      HomeMix(id: 'chill', seedQuery: 'lofi chill'),
    ];
    final personal = List<HomeMix>.from(pool.take(2));
    final themed = List<HomeMix>.from(pool.skip(2));
    themed.shuffle(Random(_weekNumber(DateTime.now())));
    return [...personal, ...themed];
  }

  static int _weekNumber(DateTime date) {
    final firstDay = DateTime(date.year, 1, 1);
    return (date.difference(firstDay).inDays / 7).floor();
  }

  /// Tracks for a mix card. Personal mixes draw from the listener's profile;
  /// themed mixes blend a mood query with the listener's top artists, the way
  /// the wave does. Everything is deduped and shuffled with a stable weekly
  /// seed so reopening the app shows the same mix.
  Future<List<MediaTrack>> mixTracks(HomeMix mix, {int limit = 30}) async {
    if (mix.seedQuery.isEmpty) {
      final personal = await _recommendations
          .getPersonalizedRecommendations(limit: limit);
      return _stableShuffle(personal, mix.id);
    }
    final themed = await _recommendations
        .getRecommendationsForQueries(
          [mix.seedQuery],
          limit: limit,
        )
        .timeout(const Duration(seconds: 20), onTimeout: () => const []);
    return _stableShuffle(themed, mix.id);
  }

  /// A quick Connectivity-agnostic guard: the themed query is wasted when the
  /// personal profile alone already filled the card.
  Future<List<MediaTrack>> mixOrFallback(HomeMix mix, {int limit = 30}) async {
    final tracks = await mixTracks(mix, limit: limit);
    if (tracks.isNotEmpty) return tracks;
    return _recommendations.getPersonalizedRecommendations(limit: limit);
  }

  List<MediaTrack> _stableShuffle(List<MediaTrack> tracks, String salt) {
    if (tracks.length < 2) return tracks;
    final seed = salt.codeUnits.fold<int>(
      _weekNumber(DateTime.now()),
      (acc, c) => acc * 31 + c,
    );
    final shuffled = List<MediaTrack>.from(tracks)..shuffle(Random(seed));
    return shuffled;
  }
}
