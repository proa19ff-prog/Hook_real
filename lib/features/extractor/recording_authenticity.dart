import 'dart:math' as math;

import 'artist_identity.dart';
import 'models/media_track.dart';

/// How strictly automatic recommendations and source selection treat
/// non-original recordings. Persisted as `name`; unknown values fall back to
/// [preferOriginals].
enum RecommendationQuality {
  originalsOnly,
  preferOriginals,
  allVersions;

  /// Mirror read by code far from the widget tree (resolver, wave, services),
  /// the same way playback statics are mirrored from settings providers.
  static RecommendationQuality current = RecommendationQuality.preferOriginals;

  static RecommendationQuality? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}

/// Reliability tiers for a playable recording, most trustworthy first.
/// Mirrors the source priority of the product spec:
/// 1 confirmed official release, 2 official YouTube Music audio,
/// 3 official artist/label channel, 4 confirmed SoundCloud publication,
/// 5 exact backup copy of the original recording, 6 unconfirmed upload.
enum OriginalityTier {
  officialRelease,
  ytMusicAudio,
  artistChannel,
  soundCloudOfficial,
  backupCopy,
  unverified,
}

class OriginalityAssessment {
  final OriginalityTier tier;

  /// Alternate-version kinds named in the title ("remix", "speed", ...).
  final Set<String> variantTags;

  /// Advertising/links/spam markers in the title or artist field.
  final bool spam;

  /// Weighted signal score (0..100): tier dominates, metadata completeness
  /// refines it, popularity is only a small auxiliary signal.
  final double score;

  final List<String> reasons;

  const OriginalityAssessment({
    required this.tier,
    required this.variantTags,
    required this.spam,
    required this.score,
    required this.reasons,
  });

  bool get isOfficial =>
      tier.index <= OriginalityTier.soundCloudOfficial.index;

  bool get isVariant => variantTags.isNotEmpty;

  /// Confirmed official publication of the plain studio/original recording.
  bool get isOriginalRecording => isOfficial && !isVariant && !spam;
}

/// One place that decides whether a track is an original recording and how
/// trustworthy its source is. Signals that grant official status are only set
/// by the extractors from real platform evidence (catalog rows, YouTube Music
/// songs, artist channels, verified SoundCloud/Audius accounts); a matching
/// author name or the word "Official" in a title never grants it.
class RecordingAuthenticity {
  RecordingAuthenticity._();

  /// Variant kinds named in a title. Covers Russian/English spellings; the
  /// same vocabulary drives playability matching and recording identity.
  static final Map<String, RegExp> _variantPatterns = {
    'remix': _words(r'(?:remix|rmx|rework|vip)'),
    'edit': _words(r'(?:edit|bootleg|flip)'),
    'mashup': _words(r'(?:mash ?up)'),
    'cover': _words(r'(?:cover|tribute)'),
    'speed': _words(
      r'(?:slowed|reverb|sped|speed ?up|nightcore|8d|bass ?boost(?:ed)?|'
      r'bassboost(?:ed)?|chopped|screwed)',
    ),
    'live': _words(r'(?:live|concert)'),
    'acoustic': _words(r'(?:acoustic|unplugged)'),
    'instrumental': _words(r'(?:instrumental|karaoke|backing track)'),
    'extended': _words(r'(?:extended)'),
    'demo': _words(r'(?:demo|snippet|preview|teaser)'),
  };

  /// Russian/Ukrainian forms are matched by explicit word lists because `\b`
  /// is ASCII-only in Dart and would never fire between Cyrillic letters.
  static final Map<String, RegExp> _variantPatternsRu = {
    'remix': _wordList(['ремикс', 'ремиксы', 'ремикса', 'ремиксом', 'ремикш']),
    'edit': _wordList(['бутлег', 'бутлега', 'бутлегом']),
    'mashup': _wordList(['мэшап', 'мешап', 'мэшапа', 'мешапа']),
    'cover': _wordList(['кавер', 'кавера', 'каверы', 'кавером', 'перепевка']),
    'speed': _wordList([
      'замедленная',
      'замедленный',
      'замедленное',
      'замедленно',
      'замедлен',
      'ускоренная',
      'ускоренный',
      'ускоренное',
      'ускоренно',
      'ускорен',
      'реверб',
      'реверба',
      'ревербом',
      'найткор',
      'найткора',
      'бассбуст',
      'басбуст',
      'бас буст',
    ]),
    'live': _wordList(['концерт', 'концерта', 'концертная', 'вживую', 'живьем']),
    'acoustic': _wordList(['акустика', 'акустическая', 'акустический']),
    'instrumental': _wordList([
      'минус',
      'минуса',
      'минусом',
      'минусовка',
      'минусовки',
      'караоке',
    ]),
    'extended': _wordList(['расширенная', 'расширенный', 'расширенное']),
    'demo': _wordList(['тизер', 'тизера', 'отрывок', 'отрывка', 'фрагмент']),
  };

  static RegExp _words(String asciiPattern) => RegExp(
    '(?<![\\p{L}\\p{N}])(?:$asciiPattern)(?![\\p{L}\\p{N}])',
    caseSensitive: false,
    unicode: true,
  );

  static RegExp _wordList(List<String> words) {
    final escaped = words
        .map((w) => RegExp.escape(w).replaceAll(' ', r'\s+'))
        .join('|');
    return RegExp(
      '(?<![\\p{L}\\p{N}])(?:$escaped)(?![\\p{L}\\p{N}])',
      caseSensitive: false,
      unicode: true,
    );
  }

  /// Kinds of alternate versions named in a title ("remix", "live", ...).
  static Set<String> variantTags(String rawTitle) {
    final lower = rawTitle.toLowerCase();
    return {
      for (final entry in _variantPatterns.entries)
        if (entry.value.hasMatch(lower)) entry.key,
      for (final entry in _variantPatternsRu.entries)
        if (entry.value.hasMatch(lower)) entry.key,
    };
  }

  /// Filler versions that automatic radio should never surface on its own:
  /// covers, sped-up / slowed re-uploads, karaoke/instrumentals, demos, etc.
  static const Set<String> junkVariantTags = {
    'cover',
    'speed',
    'mashup',
    'instrumental',
    'demo',
  };

  static final RegExp _junkExtraPattern = RegExp(
    r'(?<![\p{L}\p{N}])(?:bootleg|re-?upload|full album|type beat|'
    r'1 hour|10 hours|1 hour loop|10 hour loop|loop)(?![\p{L}\p{N}])',
    caseSensitive: false,
    unicode: true,
  );

  static bool looksLikeJunkTitle(String rawTitle) {
    if (variantTags(rawTitle).any(junkVariantTags.contains)) return true;
    return _junkExtraPattern.hasMatch(rawTitle.toLowerCase());
  }

  /// Text that advertises links, channels, sales or "download for free"
  /// instead of naming the recording. A title carrying it is not the clean
  /// original card even when the audio itself is the right song.
  static final RegExp _linkMarker = RegExp(
    r'(?:https?://|www\.|t\.me/|vk\.com|vk\.ru|telegram|телеграм|'
    r'whatsapp|ватсап|instagram|инстаграм|tiktok|тикток|onlyfans)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _callToAction = _wordList([
    'скачать',
    'скачивай',
    'скачивайте',
    'скачай',
    'промокод',
    'подпишись',
    'подписывайтесь',
    'подписаться',
    'казино',
    'букмекер',
    'букмекерская',
    'регистрируйся',
    'регистрация',
    'реклама',
    'жми',
    'ссылка',
    'ссылке',
    'ссылку',
    'бесплатно',
    'в описании',
    'в описание',
    'описание канала',
    'download',
    'subscribe',
    'link in bio',
    'link in description',
  ]);

  static bool isSpamText(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return false;
    if (_linkMarker.hasMatch(trimmed)) return true;
    return _callToAction.hasMatch(trimmed);
  }

  static bool isSpam(MediaTrack track) =>
      isSpamText(track.title) || isSpamText(track.artist);

  /// Normalized ISRC for comparisons (case/separators ignored).
  static String? normalizeIsrc(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    return cleaned.length >= 8 ? cleaned : null;
  }

  static bool sameIsrc(String? a, String? b) {
    final left = normalizeIsrc(a);
    final right = normalizeIsrc(b);
    return left != null && right != null && left == right;
  }

  static const List<double> _tierBase = [100, 90, 80, 70, 40, 10];

  static OriginalityTier tierOf(MediaTrack track, {String? isrcOfOriginal}) {
    switch ((track.officialVia ?? '').trim().toLowerCase()) {
      case 'catalog':
        return OriginalityTier.officialRelease;
      case 'ytm':
        return OriginalityTier.ytMusicAudio;
      case 'channel':
      case 'audius':
        return OriginalityTier.artistChannel;
      case 'soundcloud':
        return OriginalityTier.soundCloudOfficial;
      case 'backup':
        return OriginalityTier.backupCopy;
    }
    if (sameIsrc(track.isrc, isrcOfOriginal)) return OriginalityTier.backupCopy;
    return OriginalityTier.unverified;
  }

  static const Map<OriginalityTier, String> _tierReason = {
    OriginalityTier.officialRelease: 'official catalog release',
    OriginalityTier.ytMusicAudio: 'official YouTube Music song',
    OriginalityTier.artistChannel: 'official artist or label channel',
    OriginalityTier.soundCloudOfficial: 'verified SoundCloud artist page',
    OriginalityTier.backupCopy: 'confirmed copies of the original recording',
    OriginalityTier.unverified: 'no official evidence',
  };

  /// Weighs the available signals. Tier dominates; metadata completeness
  /// (album, artwork, release date, ISRC, duration, catalog fields) refines
  /// the score; play counts add a small bounded auxiliary bonus only.
  static OriginalityAssessment assess(
    MediaTrack track, {
    String? isrcOfOriginal,
  }) {
    final tier = tierOf(track, isrcOfOriginal: isrcOfOriginal);
    final tags = variantTags(track.title);
    final spam = isSpam(track);
    final reasons = <String>[_tierReason[tier] ?? tier.name];

    var score = _tierBase[tier.index];
    if ((track.album ?? '').trim().isNotEmpty) {
      score += 3;
      reasons.add('album metadata');
    }
    if (track.artworkUrl.trim().isNotEmpty) score += 2;
    if ((track.releaseDate ?? '').trim().isNotEmpty) {
      score += 2;
      reasons.add('release date');
    }
    if (normalizeIsrc(track.isrc) != null) {
      score += 4;
      reasons.add('ISRC');
    }
    if (track.duration > Duration.zero) score += 1;
    final plays = track.playbackCount;
    if (plays > 0) {
      // Popularity is auxiliary: bounded so a heavily viewed re-upload can
      // never compensate for missing official evidence.
      score += math.min(math.log(plays + 1) / math.ln10 * 2.0, 8.0);
      reasons.add('popularity (auxiliary)');
    }
    if (tags.isNotEmpty) {
      score -= 18.0 * tags.length;
      reasons.add('alternate version: ${tags.join(', ')}');
    }
    if (spam) {
      score -= 55;
      reasons.add('advertising or links in metadata');
    }
    return OriginalityAssessment(
      tier: tier,
      variantTags: tags,
      spam: spam,
      score: score.clamp(0.0, 100.0),
      reasons: List.unmodifiable(reasons),
    );
  }

  /// Ranking bonus used in source matching: official recordings vastly
  /// outrank unverified uploads; the largest play-count bonus elsewhere
  /// (120) cannot outweigh a single tier step.
  static double matchBonus(OriginalityAssessment assessment) {
    final base = switch (assessment.tier) {
      OriginalityTier.officialRelease => 520.0,
      OriginalityTier.ytMusicAudio => 470.0,
      OriginalityTier.artistChannel => 420.0,
      OriginalityTier.soundCloudOfficial => 370.0,
      OriginalityTier.backupCopy => 140.0,
      OriginalityTier.unverified => 0.0,
    };
    return base - (assessment.spam ? 300.0 : 0.0);
  }

  /// Ranking bonus inside multi-source search results. Big enough that a
  /// popular re-upload cannot outvote an official release, small enough to
  /// leave title/artist relevance decisive.
  static double searchBonus(
    OriginalityAssessment assessment, {
    required RecommendationQuality quality,
    required bool queryWantsVariant,
  }) {
    final base = switch (assessment.tier) {
      OriginalityTier.officialRelease => 110.0,
      OriginalityTier.ytMusicAudio => 100.0,
      OriginalityTier.artistChannel => 90.0,
      OriginalityTier.soundCloudOfficial => 80.0,
      OriginalityTier.backupCopy => 30.0,
      OriginalityTier.unverified => 0.0,
    };
    var bonus = base;
    if (assessment.spam) bonus -= 260.0;
    if (!queryWantsVariant && quality != RecommendationQuality.allVersions) {
      for (final tag in assessment.variantTags) {
        bonus -= junkVariantTags.contains(tag) ? 170.0 : 70.0;
      }
    }
    return bonus;
  }

  static final RegExp _queryVariantIntent = RegExp(
    r'(?:remix|rmx|slowed|reverb|sped|speed ?up|nightcore|8d|bass ?boost|'
    r'cover|karaoke|instrumental|mashup|acoustic|extended|'
    r'ремикс|ремикш|замедлен|ускорен|кавер|караоке|минус|мэшап|акустик|'
    r'бутлег|концерт)',
    caseSensitive: false,
    unicode: true,
  );

  /// True when the user explicitly asked for an alternate version, e.g.
  /// "Song slowed + reverb" or "Artist — Track (Remix)". Such searches must
  /// keep showing those versions in every quality mode.
  static bool queryAsksForVariant(String query) =>
      _queryVariantIntent.hasMatch(query.toLowerCase());

  /// Whether [track] may be recommended automatically under [quality].
  /// Variants are allowed when explicitly requested or in "all versions".
  static bool isAcceptableForRecommendation(
    OriginalityAssessment assessment, {
    required RecommendationQuality quality,
    bool allowVariant = false,
  }) {
    if (assessment.spam) return false;
    switch (quality) {
      case RecommendationQuality.allVersions:
        return true;
      case RecommendationQuality.originalsOnly:
        if (!assessment.isOfficial) return false;
        return allowVariant || !assessment.isVariant;
      case RecommendationQuality.preferOriginals:
        // Official recordings win upstream; when the composition has no
        // official release the best matching copy stays usable as a fallback.
        if (allowVariant) return true;
        return !assessment.isVariant;
    }
  }

  /// Composition key without performer names, used only for diagnostics.
  static String compositionKey(MediaTrack track) =>
      ArtistIdentity.titleKey(track.title);
}
