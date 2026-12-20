import 'dart:async';
import 'dart:math' as math;

import '../../core/diagnostics/playback_diagnostics.dart';
import '../../core/storage/local_storage_service.dart';
import '../search/domain/search_query_normalizer.dart';
import 'artist_identity.dart';
import 'models/media_track.dart';
import 'models/resolved_stream.dart';
import 'recording_authenticity.dart';
import 'soundcloud/soundcloud_extractor.dart';
import 'sources/music_source.dart';
import 'sources/remote_resolver_source.dart';
import 'sources/youtube_innertube.dart';
import 'sources/youtube_music_source.dart';
import 'spotify/spotify_catalog_service.dart';

/// Loads the YouTube Music profile (browseId, top songs, releases) for an
/// artist. Injectable so tests and offline flows can replace the network.
typedef ArtistProfileLoader =
    Future<InnertubeArtistProfile?> Function(String name, {String? browseId});

class StreamResolver {
  /// How long the on-device YouTube resolve (InnerTube catalog, then the
  /// youtube_explode failsafe) may take before it is declared failed.
  static const Duration directYouTubeTimeout = Duration(seconds: 26);

  final SoundCloudExtractor _scExtractor;
  final SpotifyCatalogService _spotifyCatalog;
  final List<MusicSource> _additionalSources;
  final ArtistProfileLoader _artistProfileLoader;
  final LocalStorageService? storage;
  final Duration _catalogHeadStart;
  final Duration _searchTimeout;
  final Duration _resolveTimeout;
  late final Duration _officialGrace;
  final Map<String, List<MediaTrack>> _searchCache = {};
  bool _disposed = false;

  StreamResolver({
    SoundCloudExtractor? scExtractor,
    SpotifyCatalogService? spotifyCatalog,
    List<MusicSource>? additionalSources,
    ArtistProfileLoader? artistProfileLoader,
    this.storage,
    Duration? officialGrace,
    this._catalogHeadStart = const Duration(milliseconds: 900),
    this._searchTimeout = const Duration(seconds: 9),
    // Room for the YouTube client chain (7s cap per client) to try several
    // Innertube clients before the source is declared unavailable.
    this._resolveTimeout = const Duration(seconds: 20),
  }) : _scExtractor = scExtractor ?? SoundCloudExtractor(),
       _spotifyCatalog = spotifyCatalog ?? SpotifyCatalogService(),
       _artistProfileLoader =
           artistProfileLoader ?? YouTubeInnertube.fetchArtistProfile,
       _additionalSources =
           additionalSources ?? [YouTubeMusicSource(), RemoteResolverSource()] {
    // A strictly matched unverified upload is only a fallback: it waits this
    // long for a slower official release before the player takes it.
    _officialGrace =
        officialGrace ??
        Duration(
          milliseconds: math.max(300, _catalogHeadStart.inMilliseconds * 2),
        );
    _loadMatchCache();
  }

  /// Headless-safe resolver: none of the default sources touch the network
  /// until a search is actually requested. Tests and widget trees that never
  /// search never pay for a real client.
  factory StreamResolver.headless() => StreamResolver(
    additionalSources: const [],
  );

  static String fixKeyboardLayout(String input) =>
      SearchQueryNormalizer.fixKeyboardLayout(input);

  /// The self-hosted resolver, when one is wired in. The download path uses
  /// it to package tracks the device cannot save on its own network.
  RemoteResolverSource? get remoteSource {
    for (final source in _additionalSources) {
      if (source is RemoteResolverSource) return source;
    }
    return null;
  }

  /// The real YouTube source, when wired in, for the plain-video second pass
  /// of catalog matching.
  YouTubeMusicSource? get _youtubeMusicSource {
    for (final source in _additionalSources) {
      if (source is YouTubeMusicSource) return source;
    }
    return null;
  }

  List<String> getSearchQueries(String query) =>
      SearchQueryNormalizer.variants(query);

  static final _cyrillic = RegExp(r'[а-яё]', caseSensitive: false);
  static final _brackets = RegExp(r'[\(\[\{].*?[\)\]\}]');
  // `unicode: true` is required: without it `\p{L}` is not a letter class and
  // the old pattern stripped every letter, Cyrillic included.
  static final _nonWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
  static final _spaces = RegExp(r'\s+');

  /// Normalizes a title/artist string for matching: lowercase, `ё` → `е`,
  /// drops bracketed extras and punctuation, collapses whitespace.
  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_brackets, ' ')
      .replaceAll(_nonWord, ' ')
      .replaceAll(_spaces, ' ')
      .trim();

  /// Like [_norm], but keeps text inside parentheses/brackets. This matters
  /// for catalogue titles such as "Sunflower (Spider-Man...)": a cover often
  /// writes the subtitle plainly while the original keeps it in brackets.
  static String _normFull(String s) => s
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_nonWord, ' ')
      .replaceAll(_spaces, ' ')
      .trim();

  /// Maps stylized digits to letters so "madk1d" matches "madkid".
  static String _loose(String s) => s
      .replaceAll('0', 'o')
      .replaceAll('1', 'i')
      .replaceAll('3', 'e')
      .replaceAll('4', 'a')
      .replaceAll('5', 's');

  static List<String> _words(String s) =>
      s.split(' ').where((w) => w.isNotEmpty).toList();

  static int _editDistance(String a, String b, {int max = 3}) {
    if ((a.length - b.length).abs() > max) return max + 1;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    var previous = List<int>.generate(b.length + 1, (i) => i);
    for (var i = 1; i <= a.length; i++) {
      final current = <int>[i];
      var rowMin = i;
      for (var j = 1; j <= b.length; j++) {
        final value = math.min(
          math.min(current[j - 1] + 1, previous[j] + 1),
          previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
        );
        current.add(value);
        rowMin = math.min(rowMin, value);
      }
      if (rowMin > max) return max + 1;
      previous = current;
    }
    return previous.last;
  }

  static bool _fuzzyWordEquals(String a, String b) {
    if (a == b) return true;
    if (a.length < 4 || b.length < 4) return false;
    final limit = math.max(a.length, b.length) >= 8 ? 2 : 1;
    return _editDistance(a, b, max: limit) <= limit;
  }

  static bool _hasFuzzyPhrase(String text, String query) {
    final queryWords = _words(query);
    final textWords = _words(text);
    if (queryWords.isEmpty || textWords.length < queryWords.length) {
      return false;
    }
    for (
      var start = 0;
      start <= textWords.length - queryWords.length;
      start++
    ) {
      if (List.generate(
        queryWords.length,
        (i) => _fuzzyWordEquals(queryWords[i], textWords[start + i]),
      ).every((value) => value)) {
        return true;
      }
    }
    return false;
  }

  /// Whole-word phrase containment ("faded" in "alan walker faded").
  static bool _hasPhrase(String haystack, String needle) =>
      needle.isNotEmpty && ' $haystack '.contains(' $needle ');

  /// Spaces removed, so the uploader "theneighbourhood" equals "The Neighbourhood".
  static String _compact(String s) => s.replaceAll(' ', '');

  // Permit joined stage names (PostMalone), not substrings in another artist
  // (MadKid inside NotMadKid). Uploader titles may carry the performer credit.
  static bool _hasArtist(String text, String artist) {
    final wanted = _compact(_loose(_norm(artist)));
    if (wanted.isEmpty) return false;
    final words = _words(_loose(_normFull(text)));
    for (var start = 0; start < words.length; start++) {
      var phrase = '';
      for (var end = start; end < words.length; end++) {
        phrase += words[end];
        if (phrase == wanted) return true;
        if (phrase.length >= wanted.length) break;
      }
    }
    return false;
  }

  static List<String> _artists(String value) => value
      .split(
        RegExp(
          r'\s*(?:[,;&]|\bfeat\.?|\bft\.?)\s*|\s+(?:and|x)\s+',
          caseSensitive: false,
        ),
      )
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();

  /// Importing catalog metadata is not a free-text search: keep the exact
  /// song and every supplied performer. A title-only hit must not replace a
  /// precise export just because it scored above a generic search threshold.
  static bool isCatalogMetadataMatch(MediaTrack target, MediaTrack candidate) {
    if (_loose(_norm(_cleanTitle(target.title))) !=
        _loose(_norm(_cleanTitle(candidate.title)))) {
      return false;
    }
    final wantedTags = _variantTags(target.title);
    final foundTags = _variantTags(candidate.title);
    if (wantedTags.length != foundTags.length ||
        !wantedTags.containsAll(foundTags)) {
      return false;
    }
    return _artists(target.artist)
        .every((artist) => _hasArtist(candidate.artist, artist));
  }

  /// Kinds of alternate versions named in a title ("remix", "live", ...).
  /// Shared vocabulary with the originality assessment so ranking, matching
  /// and filtering never disagree about what counts as a version.
  static Set<String> _variantTags(String rawTitle) =>
      RecordingAuthenticity.variantTags(rawTitle);

  /// Public variant information used by radio/import quality filters.
  static Set<String> variantTags(String rawTitle) => _variantTags(rawTitle);

  /// Filler versions that radio should never recommend: covers, sped-up /
  /// slowed re-uploads, karaoke/instrumentals, demos and bootlegs.
  static bool looksLikeJunkTitle(String rawTitle) =>
      RecordingAuthenticity.looksLikeJunkTitle(rawTitle);

  /// Drops the artist from the start or end of a title, the way SoundCloud
  /// uploads are often named ("The Neighbourhood - Sweater Weather").
  static String _stripArtist(String title, String artist) {
    final target = _compact(artist);
    if (target.isEmpty) return title;
    final words = _words(title);
    for (var k = math.min(4, words.length - 1); k >= 1; k--) {
      if (_compact(_loose(words.take(k).join(' '))) == target) {
        return words.skip(k).join(' ');
      }
      if (_compact(_loose(words.skip(words.length - k).join(' '))) == target) {
        return words.take(words.length - k).join(' ');
      }
    }
    return title;
  }

  /// Scores a SoundCloud [candidate] as the playable copy of a catalog
  /// [target]. Alternate versions the catalog title doesn't name (a remix
  /// filed under the original title) are pushed far down, and the artist's
  /// own upload, recognized by its play count, rises to the top.
  static double scoreCandidate(
    MediaTrack target,
    MediaTrack candidate, {
    int plays = 0,
  }) {
    final primaryArtist = _primaryArtist(target.artist);
    final cleanTitle = _cleanTitle(target.title);
    final query = '$primaryArtist $cleanTitle'.trim();
    final normTitle = _norm(cleanTitle);
    final normArtist = _loose(_norm(primaryArtist));
    final artistWords = _words(normArtist).where((w) => w.length > 2).toList();

    final a = _loose(_norm(candidate.artist));
    final t = _stripArtist(_norm(candidate.title), normArtist);
    final tl = _loose(_norm(candidate.title));
    double s = scoreTrack(candidate, query);

    if (t == normTitle) {
      s += 150.0;
    } else if (_hasPhrase(t, normTitle)) {
      s += 60.0;
    }
    if (_compact(a) == _compact(normArtist)) {
      s += 140.0;
    } else if (_hasPhrase(a, normArtist)) {
      s += 50.0;
    }
    if (artistWords.isNotEmpty &&
        !artistWords.any((w) => tl.contains(w) || a.contains(w))) {
      s -= 160.0;
    }

    final wanted = _variantTags(target.title);
    for (final tag in _variantTags(candidate.title)) {
      if (!wanted.contains(tag)) s -= 260.0;
    }

    final wantSec = target.duration.inSeconds;
    final gotSec = candidate.duration.inSeconds;
    if (wantSec > 0 && gotSec > 0) {
      final diff = (wantSec - gotSec).abs();
      if (diff <= 4) {
        s += 90.0 - diff * 15.0;
      } else if (diff <= 12) {
        s += 40.0;
      } else if (diff > 30) {
        s -= 120.0;
      }
    }

    final count = plays > 0 ? plays : candidate.playbackCount;
    if (count > 0) {
      s += math.min(math.log(count) / math.ln10 * 15.0, 120.0);
    }

    // Recording trustworthiness outranks popularity: an official release or
    // verified artist upload beats an equally titled fan re-upload, and a
    // matching ISRC confirms it is the same recording.
    final assessment = RecordingAuthenticity.assess(
      candidate,
      isrcOfOriginal: target.isrc,
    );
    s += RecordingAuthenticity.matchBonus(assessment);
    final targetIsrc = RecordingAuthenticity.normalizeIsrc(target.isrc);
    final candidateIsrc = RecordingAuthenticity.normalizeIsrc(candidate.isrc);
    if (targetIsrc != null && candidateIsrc != null) {
      s += targetIsrc == candidateIsrc ? 220.0 : -500.0;
    }
    return s;
  }

  static bool isPlayableMatch(MediaTrack target, MediaTrack candidate) {
    final targetIsrc = RecordingAuthenticity.normalizeIsrc(target.isrc);
    final candidateIsrc = RecordingAuthenticity.normalizeIsrc(candidate.isrc);
    if (targetIsrc != null &&
        candidateIsrc != null &&
        targetIsrc != candidateIsrc) {
      // Both sides name a concrete recording and they disagree.
      return false;
    }
    if (RecordingAuthenticity.isSpam(candidate) &&
        !RecordingAuthenticity.isSpam(target)) {
      return false;
    }
    final primaryArtist = _primaryArtist(target.artist);
    final targetArtist = _loose(_norm(primaryArtist));
    final targetTitle = _loose(_norm(_cleanTitle(target.title)));
    final candidateFullTitle = _loose(_norm(candidate.title));
    final candidateTitle = _stripArtist(candidateFullTitle, targetArtist);
    if (targetArtist.isEmpty ||
        targetTitle.isEmpty ||
        candidateFullTitle.isEmpty) {
      return false;
    }

    final titleMatches =
        candidateTitle == targetTitle ||
        _hasPhrase(candidateTitle, targetTitle);
    final artistMatches = _artists(target.artist).every((artist) {
      final credit = _primaryArtist(artist);
      // Credits inside '(feat. ...)' are identity evidence too. Title matching
      // above still ignores decorations; alternate-version checks stay strict.
      return _hasArtist(candidate.artist, credit) ||
          _hasArtist(candidate.title, credit);
    });
    if (!titleMatches || !artistMatches) return false;

    final targetTags = _variantTags(target.title);
    final candidateTags = _variantTags(candidate.title);
    if (targetTags.length != candidateTags.length ||
        !targetTags.containsAll(candidateTags)) {
      return false;
    }

    final targetSeconds = target.duration.inSeconds;
    final candidateSeconds = candidate.duration.inSeconds;
    if (targetSeconds > 0) {
      // Unknown lengths and 30-second previews cannot satisfy a known release.
      if (candidateSeconds <= 0) return false;
      final allowedDifference = math.max(4, (targetSeconds * 0.03).round());
      if ((targetSeconds - candidateSeconds).abs() > allowedDifference) {
        return false;
      }
    }

    return true;
  }

  static String _primaryArtist(String artist) =>
      (_artists(artist).firstOrNull ?? '')
          .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), '')
          .trim();

  static String _cleanTitle(String title) =>
      title.replaceAll(RegExp(r'[\(\[].*?[\)\]]'), '').trim();

  /// Calculates a quality and relevance score for a track given the user's query.
  /// Original tracks get high bonuses; covers, 1-hour loops, and bootlegs are penalized.
  static double scoreTrack(MediaTrack track, String query) {
    final q = _norm(query);
    final title = _norm(track.title);
    final fullTitle = _normFull(track.title);
    final artist = _norm(track.artist);
    final rawTitle = track.title.toLowerCase();

    double score = 100.0;
    if (q.isEmpty) return score;

    // 1. Title matching. A query that is the start of a title ("sweater" for
    //    "Sweater Weather") counts almost as much as the exact title.
    double titleScore(String candidate) {
      if (candidate == q) return 200.0;
      if (candidate.startsWith('$q ')) return 190.0;
      if (_hasPhrase(candidate, q)) return 110.0;
      if (candidate.startsWith(q)) return 90.0;
      if (_hasFuzzyPhrase(candidate, q)) return 135.0;
      return 0.0;
    }

    final titleMatchScore = math.max(titleScore(title), titleScore(fullTitle));
    if (titleMatchScore > 0) {
      score += titleMatchScore;
    }

    // 2. Artist matching (digits loosened: "madk1d" == "madkid").
    final qLoose = _loose(q);
    final artistLoose = _loose(artist);
    if (artist.isNotEmpty) {
      if (_hasPhrase(qLoose, artistLoose)) {
        score += 120.0; // user typed the artist
      } else if (_hasPhrase(artistLoose, qLoose) ||
          artistLoose.startsWith(qLoose)) {
        score += 80.0;
      }
      if ('$artist $title' == q || '$title $artist' == q) score += 150.0;
    }

    // 3. Word-level coverage, with prefix matching for partial words.
    final qWords = _words(qLoose).where((w) => w.length >= 2).toList();
    if (qWords.isNotEmpty) {
      final titleWords = _words(_loose(fullTitle));
      final artistWords = _words(artistLoose);
      var matched = 0;
      for (final word in qWords) {
        var hit = false;
        if (titleWords.contains(word)) {
          score += 40.0;
          hit = true;
        } else if (titleWords.any((w) => w.startsWith(word))) {
          score += 25.0;
          hit = true;
        } else if (titleWords.any((w) => _fuzzyWordEquals(w, word))) {
          score += 28.0;
          hit = true;
        }
        if (artistWords.any((w) => w.startsWith(word))) {
          score += 40.0;
          hit = true;
        }
        if (hit) matched++;
      }
      if (matched == 0) {
        score -= 120.0;
      } else if (qWords.length >= 2 && matched == qWords.length) {
        score += 80.0;
      } else if (qWords.length >= 2) {
        // Popularity never compensates for missing the explicitly typed artist.
        score -= (qWords.length - matched) * 100.0;
      }
    }

    // 4. Heavily penalize unofficial edits, bootlegs, and loops.
    //    Variant vocabulary is shared with the authenticity assessment so
    //    Russian spellings and the explicit "user asked for it" check agree.
    final rawQuery = query.toLowerCase();
    final asksVariant = RecordingAuthenticity.queryAsksForVariant(rawQuery);
    final tags = RecordingAuthenticity.variantTags(track.title);
    if (!asksVariant) {
      if (tags.contains('remix')) score -= 80.0;
      if (tags.contains('cover')) score -= 100.0;
      if (tags.contains('speed')) score -= 140.0;
      if (tags.contains('instrumental') ||
          tags.contains('demo') ||
          tags.contains('mashup')) {
        score -= 150.0;
      }
      if (tags.contains('live') ||
          tags.contains('acoustic') ||
          tags.contains('extended') ||
          tags.contains('edit')) {
        score -= 25.0;
      }
    }
    final coverArtist = RegExp(
      r'\b(acoustic|cover|covers|tribute|karaoke|quartet|orchestra|ensemble|instrumental|piano version)\b',
    );
    if (!coverArtist.hasMatch(rawQuery) && coverArtist.hasMatch(artist)) {
      score -= 130.0;
    }

    if (rawTitle.contains('1 hour') ||
        rawTitle.contains('10 hour') ||
        rawTitle.contains('loop') ||
        rawTitle.contains('parody')) {
      score -= 150.0;
    }
    if (RecordingAuthenticity.isSpam(track)) score -= 220.0;

    // 5. Prefer normal song durations (between 2:00 and 6:00)
    final sec = track.duration.inSeconds;
    if (sec > 0) {
      if (sec < 60) {
        score -= 80.0; // too short (snippets/teasers)
      } else if (sec > 600) {
        score -= 90.0; // too long (mixes/loops)
      } else if (sec >= 120 && sec <= 360) {
        score += 30.0; // optimal radio/track length
      }
    }

    return score;
  }

  /// True when some result contains every query word (as a word prefix) in
  /// its title or artist.
  static bool _hasFullMatch(Iterable<MediaTrack> tracks, String query) {
    final qWords = _words(_loose(_norm(query)))
        .where((w) => w.length >= 2)
        .toList();
    if (qWords.isEmpty) return true;
    return tracks.any((t) {
      final words = _words(_loose(_norm('${t.title} ${t.artist}')));
      return qWords.every(
            (q) => words.any((w) => w.startsWith(q) || _fuzzyWordEquals(w, q)),
          ) ||
          _hasFuzzyPhrase(_normFull(t.title), _normFull(query));
    });
  }

  /// Popularity signal from the source's own ordering. The catalog orders by
  /// popularity; SoundCloud ordering is noisier, so its play count weighs in.
  int _playCount(MediaTrack track) => track.playbackCount > 0
      ? track.playbackCount
      : track.source == TrackSource.soundcloud
      ? _scExtractor.playbackCount(track.id)
      : 0;

  double _rankBonus(MediaTrack track, int position) {
    final plays = _playCount(track);
    if (plays > 0) {
      // Comparable matches use the source's real views/plays, not just the
      // opaque search position. Bounded below one missing query-word penalty.
      return math.min(math.log(plays) / math.ln10 * 12.0, 90.0);
    }
    return math.max(0.0, 30.0 - 4.0 * position);
  }

  /// Searches independent sources in parallel. An explicit [sources] filter is
  /// respected exactly; catalog discovery never masquerades as Spotify audio.
  Future<List<MediaTrack>> search({
    required String query,
    bool includeSoundCloud = true,
    bool includeSpotify = true,
    Set<TrackSource>? sources,
  }) async {
    final normalizedQuery = SearchQueryNormalizer.normalize(query);
    if (normalizedQuery.isEmpty || _disposed) return const [];
    final selected =
        sources ??
        {
          if (includeSoundCloud) TrackSource.soundcloud,
          if (includeSpotify) TrackSource.spotify,
          ..._additionalSources.map((source) => source.source),
        };
    if (selected.isEmpty) return const [];
    final names = selected.map((source) => source.name).toList()..sort();
    final cacheKey = '$normalizedQuery|${names.join(',')}';
    final cached = _searchCache[cacheKey];
    if (cached != null) return List.unmodifiable(cached);

    final searchQueries = getSearchQueries(normalizedQuery);
    final rawResults = <MediaTrack>[];
    final bonus = <String, double>{};
    var hadFailure = false;

    Future<void> collect(
      Future<List<MediaTrack>> request,
      int queryIndex,
      TrackSource source, {
      Duration? timeout,
    }) async {
      try {
        final list = await request.timeout(timeout ?? _searchTimeout);
        PlaybackDiagnostics.record(
          'search.completed',
          source: source.name,
          count: list.length,
        );
        for (var i = 0; i < list.length; i++) {
          final track = list[i];
          if (!selected.contains(track.source)) continue;
          final rank = _rankBonus(track, i) * (queryIndex == 0 ? 1.0 : 0.8);
          bonus[_matchKey(track)] = math.max(
            bonus[_matchKey(track)] ?? 0,
            rank,
          );
          rawResults.add(track);
        }
      } catch (error) {
        // One blocked source must not discard another source's results.
        PlaybackDiagnostics.record(
          'search.failed',
          source: source.name,
          error: error,
        );
        // Supplementary sources (SoundCloud, the self-hosted pool) are dead on
        // plenty of networks; the answer from the remaining sources is still
        // complete, so it stays cacheable. A core catalog failure is transient
        // and must not poison the cache with a half-empty list.
        if (source != TrackSource.remote && source != TrackSource.soundcloud) {
          hadFailure = true;
        }
      }
    }

    Future<void> retrieve(String q) => Future.wait<void>([
      if (selected.contains(TrackSource.spotify))
        collect(
          _spotifyCatalog.searchTracks(
            q,
            country: _cyrillic.hasMatch(q) ? 'ru' : 'us',
          ),
          searchQueries.indexOf(q),
          TrackSource.spotify,
        ),
      if (selected.contains(TrackSource.soundcloud))
        collect(
          _scExtractor.searchTracks(q),
          searchQueries.indexOf(q),
          TrackSource.soundcloud,
          timeout: const Duration(seconds: 4),
        ),
      for (final source in _additionalSources)
        if (selected.contains(source.source))
          collect(
            source.searchTracks(q),
            searchQueries.indexOf(q),
            source.source,
            timeout: source.source == TrackSource.remote
                ? const Duration(seconds: 3)
                : null,
          ),
    ]).then((_) {});

    final layout = fixKeyboardLayout(normalizedQuery);
    // Always retrieve meaningful phonetic variants, even if the original query
    // already returned many irrelevant uploads. Pure layout guessing is last.
    final primary = searchQueries.where(
      (q) => q == normalizedQuery || q != layout,
    );
    await Future.wait(primary.map(retrieve));
    if (layout != normalizedQuery &&
        searchQueries.contains(layout) &&
        !primary.any((q) => _hasFullMatch(rawResults, q))) {
      await retrieve(layout);
    }
    if (_disposed || rawResults.isEmpty) return const [];

    final quality = RecommendationQuality.current;
    final wantsVariant = RecordingAuthenticity.queryAsksForVariant(
      normalizedQuery,
    );

    double scoreOf(MediaTrack track) {
      var best = scoreTrack(track, normalizedQuery);
      for (final variant in searchQueries.skip(1)) {
        best = math.max(best, scoreTrack(track, variant) - 25);
      }
      if (track.source.isCatalog &&
          searchQueries.any((q) => _hasFullMatch([track], q))) {
        best += 55;
      }
      final assessment = RecordingAuthenticity.assess(track);
      best += RecordingAuthenticity.searchBonus(
        assessment,
        quality: quality,
        queryWantsVariant: wantsVariant,
      );
      return best + (bonus[_matchKey(track)] ?? 0);
    }

    bool allowed(MediaTrack track) {
      final assessment = RecordingAuthenticity.assess(track);
      // Advertising, links and "download free" spam is never a search answer.
      if (assessment.spam) return false;
      switch (quality) {
        case RecommendationQuality.originalsOnly:
          if (!assessment.isOfficial) return false;
          // Official alternate versions stay reachable when explicitly asked.
          return wantsVariant || !assessment.isVariant;
        case RecommendationQuality.preferOriginals:
        case RecommendationQuality.allVersions:
          return true;
      }
    }

    final groups =
        <
          String,
          ({MediaTrack track, double score, int tier})
        >{};
    for (final track in rawResults) {
      if (!allowed(track)) continue;
      if (!track.source.isCatalog) _rememberDiscovery(track);
      final score = scoreOf(track);
      final tier = RecordingAuthenticity.tierOf(track).index;
      final tags = _variantTags(track.title).toList()..sort();
      var key =
          '${_norm(track.title)}|${_loose(_norm(track.artist))}|${tags.join(',')}';
      var existing = groups[key];
      // Don't hide a materially different recording with identical metadata.
      if (existing != null &&
          track.duration > Duration.zero &&
          existing.track.duration > Duration.zero &&
          (existing.track.duration - track.duration).inSeconds.abs() > 5) {
        key = '$key|${track.duration.inSeconds}';
        existing = groups[key];
      }
      // Same composition across platforms merges into one card: a more
      // trustworthy recording always replaces a weaker one, then catalog
      // metadata and relevance decide.
      final preferNew =
          existing == null ||
          tier < existing.tier ||
          (tier == existing.tier &&
              !existing.track.source.isCatalog &&
              (track.source.isCatalog || score > existing.score));
      groups[key] = (
        track: preferNew ? track : existing.track,
        score: math.max(score, existing?.score ?? score),
        tier: math.min(tier, existing?.tier ?? tier),
      );
    }
    final ranked = groups.values.toList()
      ..sort((a, b) {
        final score = b.score.compareTo(a.score);
        return score != 0
            ? score
            : _matchKey(a.track).compareTo(_matchKey(b.track));
      });
    final output = ranked
        .take(40)
        .map((entry) => entry.track)
        .toList(growable: false);
    if (!hadFailure) {
      if (_searchCache.length >= 50) {
        _searchCache.remove(_searchCache.keys.first);
      }
      _searchCache[cacheKey] = output;
    }
    return List.unmodifiable(output);
  }

  /// Loads the YouTube Music profile for [artistName] (or an explicit channel
  /// [browseId]). Swallows network errors; overridable in tests.
  Future<InnertubeArtistProfile?> loadArtistProfile(
    String artistName, {
    String? browseId,
  }) async {
    try {
      return await _artistProfileLoader(artistName, browseId: browseId);
    } catch (_) {
      return null;
    }
  }

  /// Resolves the canonical iTunes catalog for [artistName], using
  /// [knownTitles] (YouTube Music top songs/releases) to pick the right
  /// performer among same-named candidates. Overridable in tests.
  Future<({String? artistId, List<MediaTrack> tracks})> loadArtistCatalog(
    String artistName, {
    int limit = 50,
    Set<String> knownTitles = const {},
  }) async {
    try {
      return await _spotifyCatalog.artistCatalog(
        artistName,
        limit: limit,
        knownTitles: knownTitles,
      );
    } catch (_) {
      return (artistId: null, tracks: const <MediaTrack>[]);
    }
  }

  /// Recordings by one artist for the artist screen: the structured catalog
  /// discography merged with the artist's YouTube Music profile and a
  /// multi-source text search. Anything not actually by the wanted performer
  /// is dropped — text search and catalog lookups freely return same-named
  /// homonyms or songs that merely share the artist's name in their title.
  ///
  /// Identity is anchored per platform: the YouTube channel id ([browseId] or
  /// the profile's browseId) for YouTube tracks and the canonical iTunes
  /// artist id for catalog tracks. Both are used to veto same-named homonyms
  /// while keeping the performer's own stylized credits and collabs.
  Future<List<MediaTrack>> artistTracks(
    String artistName, {
    int limit = 50,
    String? browseId,
  }) async {
    final name = artistName.trim();
    if (name.isEmpty || limit <= 0 || _disposed) return const [];

    final searchFuture = search(
      query: name,
      sources: {
        TrackSource.spotify,
        TrackSource.soundcloud,
        ..._additionalSources.map((source) => source.source),
      },
    );
    final explicitBrowseId = (browseId != null && browseId.trim().isNotEmpty)
        ? browseId.trim()
        : null;
    // Profile and catalog are independent network lookups; run them together
    // so opening an artist page costs one round-trip chain, not two.
    final profileFuture = loadArtistProfile(name, browseId: explicitBrowseId);
    final catalogFuture = loadArtistCatalog(name, limit: limit);
    final profile = await profileFuture;
    if (_disposed) return const [];

    final profileBrowseId =
        (profile != null && profile.browseId.trim().isNotEmpty)
            ? profile.browseId.trim()
            : null;
    final ytId = explicitBrowseId ?? profileBrowseId;
    final knownTitles = <String>{
      for (final track in profile?.topSongs ?? const <MediaTrack>[])
        ArtistIdentity.titleKey(track.title),
      for (final release in profile?.albums ?? const <InnertubeArtistRelease>[])
        ArtistIdentity.titleKey(release.title),
      for (final release in profile?.singles ?? const <InnertubeArtistRelease>[])
        ArtistIdentity.titleKey(release.title),
    }..removeWhere((title) => title.isEmpty);

    var catalog = await catalogFuture;
    // The fast parallel lookup ran without identity hints. When it could not
    // settle the artist on its own, retry using the profile's titles to pick
    // the right performer among same-named namesakes.
    if (catalog.artistId == null && knownTitles.isNotEmpty && !_disposed) {
      catalog = await loadArtistCatalog(
        name,
        limit: limit,
        knownTitles: knownTitles,
      );
    }
    final searched = await searchFuture;
    if (_disposed) return const [];
    final itunesId = catalog.artistId;

    bool belongs(MediaTrack track) {
      switch (track.source) {
        case TrackSource.youtubeMusic:
          return ArtistIdentity.belongsTo(
            track,
            artistName: name,
            platformArtistId: ytId,
          );
        case TrackSource.spotify:
          return ArtistIdentity.belongsTo(
            track,
            artistName: name,
            platformArtistId: itunesId,
          );
        default:
          return ArtistIdentity.belongsTo(track, artistName: name);
      }
    }

    String dedupKey(MediaTrack track) {
      final tags = _variantTags(track.title).toList()..sort();
      return '${ArtistIdentity.titleKey(track.title)}|${tags.join(',')}';
    }

    final output = <MediaTrack>[];
    final seen = <String>{};
    void addAll(Iterable<MediaTrack> list, {bool trustSource = false}) {
      for (final track in list) {
        if (!trustSource && !belongs(track)) continue;
        if (!trustSource &&
            ArtistIdentity.isSelfTitled(track) &&
            !knownTitles.contains(ArtistIdentity.titleKey(track.title))) {
          continue;
        }
        if (!seen.add(dedupKey(track))) continue;
        output.add(track);
      }
    }

    // The canonical discography anchors the list; the artist's own channel
    // top songs are authoritative as-is, and search hits only fill in what
    // the structured sources don't carry.
    addAll(catalog.tracks);
    addAll(profile?.topSongs ?? const <MediaTrack>[], trustSource: true);
    addAll(searched);
    return List.unmodifiable(output.take(limit).toList());
  }

  /// Artist shelves often omit durations. When both feeds identify the same
  /// release, keep the catalog's duration and the channel's exact video as
  /// the preferred candidate. Direct uploads outside the shelf stay direct.
  MediaTrack artistSong(MediaTrack song, Iterable<MediaTrack> releases) {
    final album = song.album?.trim().toLowerCase();
    if (song.source != TrackSource.youtubeMusic ||
        song.duration > Duration.zero ||
        album == null ||
        album.isEmpty) {
      return song;
    }
    for (final release in releases) {
      if (!release.source.isCatalog ||
          release.duration <= Duration.zero ||
          release.album?.trim().toLowerCase() != album ||
          !isCatalogMetadataMatch(song, release) ||
          !isCatalogMetadataMatch(release, song)) {
        continue;
      }
      final candidate = song.copyWith(duration: release.duration);
      _rememberDiscovery(candidate);
      return release;
    }
    return song;
  }

  /// Source-specific entries retain their identity. Only catalog entries are
  /// matched across providers; a selected upload never silently becomes another.
  Future<ResolvedStream?> resolveStream(MediaTrack track) async {
    if (_disposed) return null;
    if (track.source.isCatalog) return resolveSpotifyTrack(track);
    if (track.source == TrackSource.local) {
      final url = track.streamUrl;
      return url == null || url.isEmpty
          ? null
          : ResolvedStream(url, source: track.source);
    }
    if (track.source == TrackSource.remote) {
      final url = track.streamUrl;
      if (url != null && url.isNotEmpty) {
        return ResolvedStream(
          RemoteResolverSource.canonicalStreamUrl(url),
          source: track.source,
          duration: track.duration,
        );
      }
    }
    if (track.source == TrackSource.soundcloud) {
      if (_scExtractor.isTemporarilyUnavailable) {
        return _resolveSoundCloudViaYouTubeMusic(track);
      }
      // A stalled SoundCloud API must not spend the playback budget before
      // the strict recording matcher can start. A miss never beats a hit.
      final match = Completer<ResolvedStream?>();
      var finished = false;
      void startMatch() {
        if (finished || match.isCompleted) return;
        match.complete(
          _resolveSoundCloudViaYouTubeMusic(track, cancelled: () => finished),
        );
      }

      final timer = Timer(_catalogHeadStart, startMatch);
      try {
        final direct = _soundCloudStream(track).then((stream) {
          if (stream == null) startMatch();
          return stream;
        });
        await for (final stream in Stream.fromFutures([direct, match.future])) {
          if (stream != null) return stream;
        }
        return null;
      } finally {
        finished = true;
        timer.cancel();
      }
    }
    for (final source in _additionalSources) {
      if (source.source != track.source) continue;
      final remote = remoteSource;
      Object? directFailure;
      StackTrace? directStack;
      Object? ageFailure;
      var soundCloudTried = false;
      Future<ResolvedStream?> trySoundCloud() async {
        if (soundCloudTried) return null;
        soundCloudTried = true;
        return _resolveViaSoundCloud(track);
      }

      // Keep direct playback first, but leave the server time to return the
      // very same video before the player's 25 s resolution budget expires.
      Future<ResolvedStream?> serverAttempt() async {
        if (remote == null || remote == source || _disposed) return null;
        try {
          final result = await remote.resolveTrack(track);
          if (result != null && !result.isEmpty) return result;
        } on AgeRestrictedStreamException catch (error) {
          ageFailure = error;
        } catch (_) {
          // Keep the original error if both paths fail.
        }
        return null;
      }

      Future<ResolvedStream?>? server;
      Timer? timer;
      try {
        final attempt = source.resolveTrack(track);
        final local = source is YouTubeMusicSource
            ? attempt.timeout(directYouTubeTimeout)
            : attempt;
        final early = Completer<ResolvedStream?>();
        if (track.source == TrackSource.youtubeMusic &&
            remote != null && RemoteResolverSource.enabled) {
          timer = Timer(_catalogHeadStart, () {
            server = serverAttempt();
            server!.then((stream) {
              if (stream != null) early.complete(stream);
            });
          });
        }
        final direct = timer == null
            ? await local
            : await Future.any([local, early.future]);
        if (direct != null && !direct.isEmpty) return direct;
      } catch (error, stack) {
        directFailure = error;
        directStack = stack;
      } finally {
        timer?.cancel();
      }
      if (directFailure is AgeRestrictedStreamException) {
        ageFailure = directFailure;
        // YouTube refuses the 18+ video on the device itself. The same
        // recording is often on SoundCloud as the artist's own upload, which
        // needs no cookies and starts in about a second.
        final viaSoundCloud = await trySoundCloud();
        if (viaSoundCloud != null && !viaSoundCloud.isEmpty) {
          return viaSoundCloud;
        }
      }
      final viaServer = await (server ?? serverAttempt());
      if (viaServer != null) {
        PlaybackDiagnostics.record('playback.server.fallback', source: source.source.name);
        return viaServer;
      }
      final refusal = ageFailure;
      if (refusal != null) {
        final viaSoundCloud = await trySoundCloud();
        if (viaSoundCloud != null && !viaSoundCloud.isEmpty) {
          return viaSoundCloud;
        }
        throw refusal;
      }
      if (directFailure != null) {
        Error.throwWithStackTrace(directFailure, directStack!);
      }
      return null;
    }
    return null;
  }

  Future<ResolvedStream?> _soundCloudStream(MediaTrack track) async {
    if (_scExtractor.isTemporarilyUnavailable) return null;
    try {
      final stream = await _scExtractor.resolveAudioStream(track.id);
      if (stream == null || stream.url.isEmpty) return null;
      return ResolvedStream(
        stream.url,
        source: track.source,
        duration: track.duration,
        bitrateKbps: stream.bitrateKbps,
      );
    } catch (error) {
      PlaybackDiagnostics.record(
        'soundcloud.resolve.failed',
        source: track.source.name,
        error: error,
      );
      return null;
    }
  }

  /// Resolves the same recording from SoundCloud when YouTube refuses it with
  /// an age gate. Goes through the strict catalog matcher, so a remix, a
  /// slowed edit or a different song never stands in for the original.
  Future<ResolvedStream?> _resolveViaSoundCloud(MediaTrack track) async {
    if (_disposed || _scExtractor.isTemporarilyUnavailable) return null;
    try {
      final match = await _findSoundCloudMatch(track);
      if (match == null) return null;
      final stream = await _scExtractor.resolveAudioStream(match.id);
      if (stream == null || stream.url.isEmpty) return null;
      PlaybackDiagnostics.record(
        'playback.soundcloud.fallback',
        source: track.source.name,
        detail: match.id,
      );
      return ResolvedStream(
        stream.url,
        source: TrackSource.soundcloud,
        duration: match.duration,
        bitrateKbps: stream.bitrateKbps,
      );
    } catch (error) {
      PlaybackDiagnostics.record(
        'playback.soundcloud.fallback.failed',
        source: track.source.name,
        error: error,
      );
      return null;
    }
  }

  /// Resolve the selected recording for an unchanged, full-file download.
  /// YouTube's native playback probe uses Range; a full GET can still work
  /// when that probe or the device's streaming decoder fails.
  Future<ResolvedStream?> resolveDownloadStream(MediaTrack track) async {
    if (_disposed) return null;
    if (track.source == TrackSource.youtubeMusic) {
      for (final provider in _additionalSources) {
        if (provider is YouTubeMusicSource) {
          return provider
              .resolveDownloadTrack(track)
              .timeout(directYouTubeTimeout);
        }
      }
    }
    if (track.source == TrackSource.soundcloud) {
      if (_scExtractor.isTemporarilyUnavailable) {
        return _resolveSoundCloudViaYouTubeMusic(track);
      }
      // A single saveable file only: skip HLS playlists that stream fine but
      // cannot be stored as one audio file.
      try {
        final stream = await _scExtractor.resolveAudioStream(
          track.id,
          fullFileOnly: true,
        );
        if (stream != null && stream.url.isNotEmpty) {
          return ResolvedStream(
            stream.url,
            source: track.source,
            duration: track.duration,
            bitrateKbps: stream.bitrateKbps,
          );
        }
      } catch (error) {
        // Stale client_id or CDN errors must not kill the download: retry
        // with a fresh id, then fall back to the same recording elsewhere.
        PlaybackDiagnostics.record(
          'download.resolve.failed',
          source: track.source.name,
          error: error,
        );
      }
      final fresh = await _scExtractor.refreshClientId();
      if (fresh != null && fresh.isNotEmpty) {
        try {
          final retried = await _scExtractor.resolveAudioStream(
            track.id,
            fullFileOnly: true,
            isRetry: true,
          );
          if (retried != null && retried.url.isNotEmpty) {
            return ResolvedStream(
              retried.url,
              source: track.source,
              duration: track.duration,
              bitrateKbps: retried.bitrateKbps,
            );
          }
        } catch (error) {
          PlaybackDiagnostics.record(
            'download.resolve.failed',
            source: track.source.name,
            error: error,
          );
        }
      }
      // The track permalink is an HTML page, not audio: never hand it to the
      // downloader. Try the identical recording on YouTube Music instead.
      return _resolveSoundCloudViaYouTubeMusic(track);
    }
    // A catalog entry still goes through the strict recording matcher. Direct
    // uploads must never silently become another provider's upload.
    return resolveStream(track);
  }

  /// SoundCloud's API is blocked on some networks (TLS reset on carrier
  /// routes). The same recording usually exists on YouTube Music, where the
  /// strict catalog matcher requires identical title, artists and duration —
  /// never another upload that merely shares the name. Without that evidence
  /// the track stays unplayable instead of quietly turning into a different
  /// song.
  Future<ResolvedStream?> _resolveSoundCloudViaYouTubeMusic(
    MediaTrack track, {
    bool Function()? cancelled,
  }) async {
    final hasYouTube = _additionalSources.any(
      (source) => source.source == TrackSource.youtubeMusic,
    );
    if (!hasYouTube || _disposed) return null;
    final key = _matchKey(track);
    final generation = _matchGeneration[key] ?? 0;
    bool active() =>
        !_disposed &&
        cancelled?.call() != true &&
        (_matchGeneration[key] ?? 0) == generation;
    try {
      final match = await _resolveCatalogAtSource(
        track,
        TrackSource.youtubeMusic,
        active,
      ).timeout(_searchTimeout + _resolveTimeout, onTimeout: () => null);
      if (match == null || !active()) return null;
      _rememberMatch(key, match.track);
      PlaybackDiagnostics.record(
        'playback.youtube.fallback',
        source: track.source.name,
      );
      return match.stream;
    } catch (error) {
      PlaybackDiagnostics.record(
        'playback.youtube.fallback.failed',
        source: track.source.name,
        error: error,
      );
      return null;
    }
  }

  Future<String?> resolveStreamUrl(MediaTrack track) async =>
      (await resolveStream(track))?.url;

  Future<bool> checkYouTubeAvailability() {
    if (_disposed) return Future.value(false);
    for (final source in _additionalSources) {
      if (source is YouTubeMusicSource) return source.checkAvailability();
    }
    return Future.value(false);
  }

  final Map<String, MediaTrack> _matchCache = {};
  final Map<String, DateTime> _matchCacheAt = {};
  final Map<String, Future<ResolvedStream?>> _resolveInFlight = {};
  final Map<String, List<MediaTrack>> _canonicalCache = {};
  final Map<String, Future<List<MediaTrack>>> _canonicalInFlight = {};
  Timer? _matchSaveTimer;
  static const int _maxPersistedMatches = 200;
  static const Duration _matchCacheTtl = Duration(days: 14);

  MediaTrack? matchedRecording(MediaTrack track) => _matchCache[_matchKey(track)];

  /// True when the user marked this exact recording as a re-upload. Stored
  /// only on this device; the composition and the artist stay untouched.
  bool isReportedReupload(MediaTrack track) =>
      storage?.isReuploadReported(_matchKey(track)) ?? false;

  // Explicit change of provider. Reuse the catalog matcher without ever
  // changing the queue identity or creating an automatic alternate upload.
  Future<({MediaTrack track, ResolvedStream stream})?> alternateRecording(
    MediaTrack track,
    TrackSource provider,
  ) async {
    if (_disposed || track.duration <= Duration.zero ||
        (provider != TrackSource.soundcloud &&
         provider != TrackSource.youtubeMusic)) {
      return null;
    }
    var pending = true;
    try {
      final result = await _resolveCatalogAtSource(
        track, provider, () => pending && !_disposed,
      ).timeout(_searchTimeout + _resolveTimeout, onTimeout: () => null);
      if (result == null || result.stream.source != provider) return null;
      return result;
    } finally {
      pending = false;
    }
  }

  final Map<String, int> _matchGeneration = {};
  final Map<String, DateTime> _badMatches = {};
  final Map<String, List<MediaTrack>> _discoveryCache = {};

  String _matchKey(MediaTrack track) => '${track.source.name}:${track.id}';
  String _recordingKey(MediaTrack track) {
    final tags = _variantTags(track.title).toList()..sort();
    return '${_norm(_primaryArtist(track.artist))}|${_norm(_cleanTitle(track.title))}|${tags.join(',')}';
  }

  void _rememberDiscovery(MediaTrack track) {
    final key = _recordingKey(track);
    if (!_discoveryCache.containsKey(key) && _discoveryCache.length >= 200) {
      _discoveryCache.remove(_discoveryCache.keys.first);
    }
    final candidates = _discoveryCache.putIfAbsent(key, () => []);
    if (!candidates.contains(track) && candidates.length < 12) {
      candidates.add(track);
    }
  }

  bool _isBadMatch(MediaTrack track) {
    final failedAt = _badMatches[_matchKey(track)];
    return failedAt != null &&
        DateTime.now().difference(failedAt) < const Duration(minutes: 2);
  }

  void _markBad(MediaTrack track) {
    if (_badMatches.length >= 200) _badMatches.remove(_badMatches.keys.first);
    _badMatches[_matchKey(track)] = DateTime.now();
  }

  /// Blacklist failed matches briefly, with source-qualified IDs. A transient
  /// CDN failure must not ban a recording for the lifetime of the app.
  void forgetMatch(MediaTrack track) {
    final key = _matchKey(track);
    _matchGeneration[key] = (_matchGeneration[key] ?? 0) + 1;
    final previous = _matchCache.remove(key);
    _matchCacheAt.remove(key);
    if (previous != null) {
      _markBad(previous);
      _scheduleMatchSave();
    }
  }

  // --- Persisted recording-match cache (metadata only, no signed URLs) ---

  void _loadMatchCache() {
    final storage = this.storage;
    if (storage == null) return;
    final raw = storage.getRecordingMatches();
    final now = DateTime.now();
    final entries = <({String key, MediaTrack track, DateTime at})>[];
    raw.forEach((key, value) {
      if (value is! Map) return;
      final trackRaw = value['track'];
      final atRaw = value['at'];
      if (trackRaw is! Map<String, dynamic>) return;
      final at = atRaw is num
          ? DateTime.fromMillisecondsSinceEpoch(atRaw.toInt())
          : null;
      if (at == null || now.difference(at) > _matchCacheTtl) return;
      try {
        final track = MediaTrack.fromJson(trackRaw);
        if (track.id.isEmpty) return;
        entries.add((key: key, track: track, at: at));
      } catch (_) {}
    });
    entries.sort((a, b) => a.at.compareTo(b.at));
    final start = math.max(0, entries.length - _maxPersistedMatches);
    for (final entry in entries.skip(start)) {
      _matchCache[entry.key] = entry.track;
      _matchCacheAt[entry.key] = entry.at;
    }
  }

  void _rememberMatch(String key, MediaTrack track) {
    final now = DateTime.now();
    _matchCache.remove(key);
    _matchCacheAt.remove(key);
    _matchCache[key] = track;
    _matchCacheAt[key] = now;
    while (_matchCache.length > _maxPersistedMatches) {
      String? oldestKey;
      DateTime? oldestAt;
      _matchCacheAt.forEach((k, at) {
        if (oldestAt == null || at.isBefore(oldestAt!)) {
          oldestAt = at;
          oldestKey = k;
        }
      });
      if (oldestKey == null) break;
      _matchCache.remove(oldestKey);
      _matchCacheAt.remove(oldestKey);
    }
    _scheduleMatchSave();
  }

  void _scheduleMatchSave() {
    if (storage == null) return;
    _matchSaveTimer?.cancel();
    _matchSaveTimer = Timer(const Duration(seconds: 2), () {
      _matchSaveTimer = null;
      unawaited(_flushMatchCache());
    });
  }

  Future<void> _flushMatchCache() async {
    final storage = this.storage;
    if (storage == null) return;
    final payload = <String, dynamic>{};
    _matchCache.forEach((key, track) {
      final at = _matchCacheAt[key];
      if (at == null) return;
      payload[key] = {
        'at': at.millisecondsSinceEpoch,
        'track': track.toJson(),
      };
    });
    try {
      await storage.setRecordingMatches(payload);
    } catch (_) {}
  }

  // --- Canonical cards for automatic selection ---

  /// Official catalog/channel cards for the composition behind [track].
  ///
  /// An already official card is returned as is. An unverified upload is
  /// replaced by official cards of the very same recording (identical title,
  /// credited artists, variant tags and duration). When no official release
  /// exists it is dropped in "originals only" mode and kept as the last-resort
  /// copy in "prefer originals" mode; "all versions" keeps the original card.
  /// With [forceSearch] the quality-mode shortcuts and the reported-reupload
  /// guard are skipped: the track menu uses it to look for official
  /// alternatives to a specific recording even in "all versions" mode.
  Future<List<MediaTrack>> officialCardsFor(
    MediaTrack track, {
    bool forceSearch = false,
  }) {
    if (_disposed) return Future.value(const []);
    if (!forceSearch) {
      if (isReportedReupload(track) || RecordingAuthenticity.isSpam(track)) {
        return Future.value(const []);
      }
      final quality = RecommendationQuality.current;
      if (quality == RecommendationQuality.allVersions) {
        return Future.value(<MediaTrack>[track]);
      }
      final assessment = RecordingAuthenticity.assess(track);
      if (assessment.isOfficial) {
        return Future.value(<MediaTrack>[track]);
      }
    }
    final key = _recordingKey(track);
    if (forceSearch) {
      return _findOfficialCards(track, key, cache: false);
    }
    // "Только оригиналы" drops an upload without an official release;
    // "Предпочитать оригиналы" keeps it as the last-resort copy.
    List<MediaTrack> settle(List<MediaTrack> cards) {
      if (cards.isNotEmpty) return cards;
      return RecommendationQuality.current == RecommendationQuality.originalsOnly
          ? const <MediaTrack>[]
          : <MediaTrack>[track];
    }

    final cached = _canonicalCache[key];
    if (cached != null) return Future.value(settle(cached));
    final running = _canonicalInFlight[key];
    if (running != null) return running.then(settle);
    final future = _findOfficialCards(track, key).whenComplete(() {
      _canonicalInFlight.remove(key);
    });
    _canonicalInFlight[key] = future;
    return future.then(settle);
  }

  Future<List<MediaTrack>> _findOfficialCards(
    MediaTrack track,
    String key, {
    bool cache = true,
  }) async {
    final sources = <TrackSource>{
      TrackSource.spotify,
      if (_additionalSources.any((s) => s.source == TrackSource.youtubeMusic))
        TrackSource.youtubeMusic,
    };
    final compact =
        '${_primaryArtist(track.artist)} ${_cleanTitle(track.title)}'.trim();
    if (compact.isEmpty) {
      if (cache) _cacheCanonical(key, const []);
      return const [];
    }
    final queries = <String>{
      compact,
      '${track.artist} ${track.title}'.trim(),
    };
    final candidateMap = <String, MediaTrack>{};
    Future<void> searchOne(String query) async {
      try {
        final list = await search(
          query: query,
          sources: sources,
        ).timeout(_searchTimeout * 2);
        for (final candidate in list) {
          candidateMap[_matchKey(candidate)] = candidate;
        }
      } catch (error) {
        PlaybackDiagnostics.record(
          'canonical.search.failed',
          source: 'catalog',
          error: error,
        );
      }
    }

    await Future.wait([for (final query in queries) searchOne(query)]);
    if (_disposed) return const [];
    final cards =
        candidateMap.values
            .where(
              (candidate) =>
                  candidate.source != track.source ||
                  candidate.id != track.id,
            )
            .where(
              (candidate) =>
                  !_isBadMatch(candidate) &&
                  !isReportedReupload(candidate) &&
                  isPlayableMatch(track, candidate) &&
                  RecordingAuthenticity.assess(
                    candidate,
                    isrcOfOriginal: track.isrc,
                  ).isOfficial,
            )
            .toList()
          ..sort((a, b) {
            final tier = RecordingAuthenticity.tierOf(
              a,
              isrcOfOriginal: track.isrc,
            ).index.compareTo(
              RecordingAuthenticity.tierOf(
                b,
                isrcOfOriginal: track.isrc,
              ).index,
            );
            if (tier != 0) return tier;
            final catalog = (b.source.isCatalog ? 1 : 0).compareTo(
              a.source.isCatalog ? 1 : 0,
            );
            if (catalog != 0) return catalog;
            return scoreCandidate(
              track,
              b,
              plays: _playCount(b),
            ).compareTo(scoreCandidate(track, a, plays: _playCount(a)));
          });
    final result = List<MediaTrack>.unmodifiable(cards.take(2).toList());
    if (cache) _cacheCanonical(key, result);
    return result;
  }

  void _cacheCanonical(String key, List<MediaTrack> cards) {
    if (!_canonicalCache.containsKey(key) && _canonicalCache.length >= 300) {
      _canonicalCache.remove(_canonicalCache.keys.first);
    }
    _canonicalCache[key] = cards;
  }

  /// Replaces unverified uploads in [tracks] with their official cards,
  /// keeping order, checking at most [maxChecks] uploads with bounded
  /// concurrency. Uploads without an official release are dropped in
  /// "originals only" mode and kept as-is in "prefer originals" / "all
  /// versions" modes, so callers can feed the result straight into an
  /// automatic queue.
  Future<List<MediaTrack>> officialCardsForBatch(
    Iterable<MediaTrack> tracks, {
    int maxChecks = 12,
    int concurrency = 4,
  }) async {
    final input = tracks.toList(growable: false);
    if (input.isEmpty || _disposed) return const [];
    final quality = RecommendationQuality.current;
    final results = List<MediaTrack?>.filled(input.length, null);
    final pending = <int>[];
    for (var i = 0; i < input.length; i++) {
      final track = input[i];
      if (isReportedReupload(track) || RecordingAuthenticity.isSpam(track)) {
        continue;
      }
      if (quality == RecommendationQuality.allVersions) {
        results[i] = track;
        continue;
      }
      if (RecordingAuthenticity.assess(track).isOfficial) {
        results[i] = track;
      } else {
        pending.add(i);
      }
    }
    if (pending.isEmpty) {
      return [for (final track in results) if (track != null) track];
    }
    final queue = pending.take(math.max(0, maxChecks)).toList();
    var next = 0;
    Future<void> worker() async {
      while (next < queue.length && !_disposed) {
        final index = queue[next++];
        final cards = await officialCardsFor(input[index]);
        if (cards.isNotEmpty) results[index] = cards.first;
      }
    }

    await Future.wait([
      for (var w = 0; w < math.min(math.max(1, concurrency), queue.length); w++)
        worker(),
    ]);
    if (_disposed) return const [];
    return [for (final track in results) if (track != null) track];
  }

  Future<List<MediaTrack>> _searchSource(
    TrackSource source,
    String query,
  ) async {
    if (source == TrackSource.soundcloud) {
      return _scExtractor.searchTracks(query, limit: 24);
    }
    for (final provider in _additionalSources) {
      if (provider.source == source) {
        return provider.searchTracks(query, limit: 24);
      }
    }
    return const [];
  }

  /// Kept under its historical name for imports/saved catalog records. Each
  /// provider has its own search + resolve path; a blocked one cannot hold up
  /// a usable match from another. The winner alone is remembered.
  ///
  /// Prefer YouTube Music, but let strictly matched alternatives compete
  /// after a short head start. An official recording wins the moment it
  /// resolves; an unverified upload is only a fallback that waits a grace
  /// period for a slower official answer and is never used in
  /// "originals only" mode.
  Future<ResolvedStream?> resolveSpotifyTrack(
    MediaTrack track, {
    Set<TrackSource> excludedSources = const {},
  }) async {
    if (_disposed || !track.source.isCatalog) return null;
    final key = _matchKey(track);
    final excludedKey =
        (excludedSources.map((s) => s.name).toList()..sort()).join(',');
    final slot = '$key|${_matchGeneration[key] ?? 0}|$excludedKey';
    final inFlight = _resolveInFlight[slot];
    if (inFlight != null) return inFlight;
    final completer = Completer<ResolvedStream?>();
    _resolveInFlight[slot] = completer.future;
    unawaited(
      _resolveCatalogTrack(track, key, excludedSources).then(
        (value) {
          if (!completer.isCompleted) completer.complete(value);
        },
        onError: (Object _) {
          if (!completer.isCompleted) completer.complete(null);
        },
      ).whenComplete(() {
        _resolveInFlight.remove(slot);
      }),
    );
    return completer.future;
  }

  Future<ResolvedStream?> _resolveCatalogTrack(
    MediaTrack track,
    String key,
    Set<TrackSource> excludedSources,
  ) async {
    final generation = _matchGeneration[key] ?? 0;
    final preferred = TrackSource.youtubeMusic;
    final sources = {
      preferred,
      TrackSource.soundcloud,
      ..._additionalSources.map((s) => s.source),
    }.difference(excludedSources);
    if (sources.isEmpty) return null;
    bool active() => !_disposed && (_matchGeneration[key] ?? 0) == generation;

    final allowUnverified =
        RecommendationQuality.current != RecommendationQuality.originalsOnly;
    final requireOfficial = !allowUnverified;

    final winner = Completer<ResolvedStream?>();
    final releaseFallbacks = Completer<void>();
    final delayed = sources.contains(preferred) && sources.length > 1;
    final timer = delayed
        ? Timer(_catalogHeadStart, () {
            if (!releaseFallbacks.isCompleted) releaseFallbacks.complete();
          })
        : null;
    ({MediaTrack track, ResolvedStream stream})? fallback;
    var fallbackScore = double.negativeInfinity;
    Timer? fallbackTimer;

    void acceptFallback() {
      if (winner.isCompleted || !active()) return;
      final chosen = fallback;
      if (chosen == null) return;
      _rememberMatch(key, chosen.track);
      winner.complete(chosen.stream);
    }

    var remaining = sources.length;
    Future<void> run(TrackSource source) async {
      var finished = false;
      bool pending() => !finished && active() && !winner.isCompleted;
      try {
        if (delayed && source != preferred) await releaseFallbacks.future;
        if (!pending()) return;
        final match = await _resolveCatalogAtSource(
          track,
          source,
          pending,
          requireOfficial: requireOfficial,
        ).timeout(_searchTimeout + _resolveTimeout, onTimeout: () => null);
        if (match == null || !pending()) return;
        final assessment = RecordingAuthenticity.assess(
          match.track,
          isrcOfOriginal: track.isrc,
        );
        if (assessment.isOfficial && !assessment.spam) {
          _rememberMatch(key, match.track);
          winner.complete(match.stream);
          return;
        }
        if (!allowUnverified) return;
        final score = scoreCandidate(
          track,
          match.track,
          plays: _playCount(match.track),
        );
        if (fallback == null || score > fallbackScore) {
          fallback = match;
          fallbackScore = score;
        }
        fallbackTimer ??= Timer(_officialGrace, acceptFallback);
      } catch (error) {
        PlaybackDiagnostics.record(
          'catalog.failed',
          source: source.name,
          error: error,
        );
      } finally {
        finished = true;
        if (source == preferred && !releaseFallbacks.isCompleted) {
          timer?.cancel();
          releaseFallbacks.complete();
        }
        if (--remaining == 0 && !winner.isCompleted) {
          fallbackTimer?.cancel();
          final chosen = fallback;
          if (chosen != null && active()) {
            _rememberMatch(key, chosen.track);
            winner.complete(chosen.stream);
          } else {
            winner.complete(null);
          }
        }
      }
    }

    for (final source in sources) {
      unawaited(run(source));
    }
    try {
      return await winner.future;
    } finally {
      timer?.cancel();
      fallbackTimer?.cancel();
    }
  }

  Future<({MediaTrack track, ResolvedStream stream})?> _resolveCatalogAtSource(
    MediaTrack target,
    TrackSource source,
    bool Function() active, {
    bool requireOfficial = false,
  }) async {
    final tried = <String>{};
    Future<({MediaTrack track, ResolvedStream stream})?> tryCandidates(
      Iterable<MediaTrack> candidates,
    ) async {
      final ranked =
          candidates
              .where(
                (candidate) =>
                    candidate.source == source &&
                    !_isBadMatch(candidate) &&
                    !isReportedReupload(candidate) &&
                    isPlayableMatch(target, candidate) &&
                    (!requireOfficial ||
                        RecordingAuthenticity.assess(
                          candidate,
                          isrcOfOriginal: target.isrc,
                        ).isOfficial),
              )
              .toList()
            ..sort(
              (a, b) => scoreCandidate(
                target,
                b,
                plays: _playCount(b),
              ).compareTo(scoreCandidate(target, a, plays: _playCount(a))),
            );
      for (final candidate in ranked.take(3)) {
        if (!active()) return null;
        if (!tried.add(_matchKey(candidate))) continue;
        try {
          // Catalog sources already compete here. Do not start a second
          // YouTube search through SoundCloud or retry an excluded provider.
          final resolved = await (source == TrackSource.soundcloud
                  ? _soundCloudStream(candidate)
                  : resolveStream(candidate))
              .timeout(_resolveTimeout);
          if (resolved != null && !resolved.isEmpty && active()) {
            final duration = resolved.duration;
            if (duration != null &&
                !isPlayableMatch(
                  target,
                  candidate.copyWith(duration: duration),
                )) {
              continue;
            }
            return (track: candidate, stream: resolved);
          }
        } catch (error) {
          PlaybackDiagnostics.record(
            'catalog.resolve.failed',
            source: source.name,
            error: error,
          );
        }
      }
      return null;
    }

    final known = _matchCache[_matchKey(target)];
    final cached = await tryCandidates([
      if (known != null) known,
      ...?_discoveryCache[_recordingKey(target)],
    ]);
    if (cached != null || !active()) return cached;

    final compact =
        '${_primaryArtist(target.artist)} ${_cleanTitle(target.title)}'.trim();
    if (compact.isEmpty) return null;
    final queries = <String>{
      compact,
      '${target.artist} ${target.title}'.trim(),
      if (source == TrackSource.youtubeMusic) '$compact audio',
    };
    // A provider may stall on the "audio" variant despite returning an exact
    // recording for the artist and title. Start resolving as batches arrive.
    // The shared tried set prevents duplicate loads across variants.
    final batches = Stream.fromFutures(
      queries.map((query) async {
        try {
          return (
            query,
            await _searchSource(source, query).timeout(_searchTimeout),
          );
        } catch (error) {
          PlaybackDiagnostics.record(
            'catalog.search.failed',
            source: source.name,
            error: error,
          );
          return (query, <MediaTrack>[]);
        }
      }),
    );
    await for (final (query, candidates) in batches) {
      if (!active()) return null;
      PlaybackDiagnostics.record(
        'catalog.candidates',
        source: source.name,
        count: candidates.length,
      );
      final match = await tryCandidates(candidates);
      if (match != null) return match;
      if (source != TrackSource.youtubeMusic) continue;
      // The YouTube Music song index can answer with unrelated songs of the
      // same artist for a fresh or region-limited release, and a non-matching
      // answer never triggers searchTracks' own plain-search fallback. Check
      // plain YouTube videos for this query before giving up on it.
      final youtube = _youtubeMusicSource;
      if (youtube == null || !active()) continue;
      final List<MediaTrack> videos;
      try {
        videos = await youtube
            .searchVideos(query, limit: 20)
            .timeout(_searchTimeout);
      } catch (error) {
        PlaybackDiagnostics.record(
          'catalog.search.failed',
          source: source.name,
          error: error,
        );
        continue;
      }
      if (!active()) return null;
      if (videos.isEmpty) continue;
      PlaybackDiagnostics.record(
        'catalog.video_candidates',
        source: source.name,
        count: videos.length,
      );
      final videoMatch = await tryCandidates(videos);
      if (videoMatch != null) return videoMatch;
    }
    return null;
  }

  /// Gets related SoundCloud tracks for a seed, resolving a catalog seed to
  /// the best matching SoundCloud upload when necessary.
  Future<List<MediaTrack>> relatedTracks(
    MediaTrack seed, {
    int limit = 20,
  }) async {
    if (seed.source == TrackSource.soundcloud) {
      return _scExtractor.relatedTracks(seed.id, limit: limit);
    }
    final match = await _findSoundCloudMatch(seed);
    if (match == null) return const [];
    return _scExtractor.relatedTracks(match.id, limit: limit);
  }

  Future<MediaTrack?> _findSoundCloudMatch(MediaTrack track) async {
    final query = '${_primaryArtist(track.artist)} ${_cleanTitle(track.title)}'
        .trim();
    final candidates = await _scExtractor.searchTracks(query, limit: 20);
    final usable = candidates.where(
      (candidate) =>
          !_isBadMatch(candidate) &&
          !isReportedReupload(candidate) &&
          isPlayableMatch(track, candidate),
    );
    MediaTrack? best;
    var bestScore = double.negativeInfinity;
    for (final candidate in usable) {
      final score = scoreCandidate(
        track,
        candidate,
        plays: _scExtractor.playbackCount(candidate.id),
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  void dispose() {
    _disposed = true;
    _matchSaveTimer?.cancel();
    _matchSaveTimer = null;
    unawaited(_flushMatchCache());
    _scExtractor.close();
    _spotifyCatalog.close();
    for (final source in _additionalSources) {
      source.close();
    }
  }
}
