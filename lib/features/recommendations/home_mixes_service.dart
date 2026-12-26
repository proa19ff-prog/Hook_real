import 'dart:math';

import '../extractor/models/media_track.dart';
import 'recommendation_service.dart';

/// A ready-to-play themed mix: a seed query for the catalog search and a
/// relevance-ranked sequence of resulting tracks.
class HomeMix {
  final String id;
  final String seedQuery;

  const HomeMix({required this.id, required this.seedQuery});
}

/// Builds the mixes tab's cards ("Supermix", "Mix of the week", ...). The
/// service only fetches when a card is tapped — nothing here runs at startup.
/// The playlists come from the user's own recommendation engine, so a card is
/// a mood shortcut, not a hardcoded editorial playlist.
class HomeMixesService {
  final RecommendationService _recommendations;

  HomeMixesService(this._recommendations);

  /// Personal pools keyed by limit, shared between "Supermix" and "Mix of the
  /// week" so opening both costs one recommendation pass instead of two.
  final Map<int, Future<List<MediaTrack>>> _personalPools = {};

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

  /// Monday of the week containing [date]: the weekly rotation boundary shown
  /// on the "Mix of the week" card as its refresh date.
  static DateTime weekStart(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - DateTime.monday));
  }

  /// Tracks for a mix card. Personal mixes draw from the listener's profile;
  /// Themed mixes preserve mood-query relevance and fall back to the personal
  /// pool when the query yields nothing. The ranked order remains intact;
  /// weekly gets only a small stable rotation near the top.
  Future<List<MediaTrack>> mixTracks(HomeMix mix, {int limit = 30}) async {
    List<MediaTrack> tracks;
    if (mix.seedQuery.isEmpty) {
      tracks = await _personal(limit: limit);
    } else {
      tracks = await _recommendations
          .getRecommendationsForQueries([mix.seedQuery], limit: limit)
          .timeout(const Duration(seconds: 20), onTimeout: () => const []);
      if (tracks.isEmpty) tracks = await _personal(limit: limit);
    }
    return mix.id == 'weekly' ? _weeklyRotation(tracks) : tracks;
  }

  /// Drops cached pools so the next tap rebuilds mixes from fresh data.
  void clearCache() => _personalPools.clear();

  Future<List<MediaTrack>> _personal({required int limit}) {
    final cached = _personalPools[limit];
    if (cached != null) return cached;
    final future = _recommendations
        .getPersonalizedRecommendations(limit: limit)
        .timeout(const Duration(seconds: 20), onTimeout: () => const [])
        .catchError((_) => const <MediaTrack>[]);
    _personalPools[limit] = future;
    // An empty pass is usually a network hiccup; let the next tap retry.
    future.then((tracks) {
      if (tracks.isEmpty && identical(_personalPools[limit], future)) {
        _personalPools.remove(limit);
      }
    });
    return future;
  }

  List<MediaTrack> _weeklyRotation(List<MediaTrack> tracks) {
    if (tracks.length < 2) return tracks;
    final offset =
        1 + _weekNumber(DateTime.now()) % (tracks.length == 2 ? 1 : 2);
    return [...tracks.skip(offset), ...tracks.take(offset)];
  }
}
