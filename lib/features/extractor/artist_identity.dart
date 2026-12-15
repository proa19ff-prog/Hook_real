import 'models/media_track.dart';

/// Performer identity rules shared by the catalog service, the resolver and
/// the recommendation engine.
///
/// Providers routinely return different acts that share a name: iTunes alone
/// lists more than a dozen artists called "Villian". Matching by track title
/// or by loose substring therefore attributes other people's songs to the
/// artist being viewed. These helpers keep name matching strict (identity
/// spelling) and let callers layer platform ids on top to veto same-named
/// homonyms.
class ArtistIdentity {
  ArtistIdentity._();

  static final RegExp _brackets = RegExp(r'[\(\[\{].*?[\)\]\}]');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
  static final RegExp _spaces = RegExp(r'\s+');
  static final RegExp _edgeOpen = RegExp(r'^[\s\(\[\{]+');
  static final RegExp _edgeClose = RegExp(r'[\s\)\]\}]+$');
  static final RegExp _featMarker = RegExp(
    r'[\(\[]?\s*\b(?:featuring|feat|ft)\b\.?\s*',
    caseSensitive: false,
  );
  static final RegExp _creditSeparator = RegExp(
    r'\s*(?:[,;&/]|\s(?:and|with|vs\.?|versus|x|и)\s)\s*',
    caseSensitive: false,
  );

  /// Normalized title: lowercase, `ё` → `е`, bracketed extras dropped,
  /// punctuation turned into spaces ("ДИНАСТИЯ (prod. x)" → "династия").
  static String titleKey(String raw) => raw
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_brackets, ' ')
      .replaceAll(_nonWord, ' ')
      .replaceAll(_spaces, ' ')
      .trim();

  /// Performer identity key: lowercase, `ё` → `е`, collapsed whitespace.
  /// Punctuation is preserved on purpose so "Villian$" stays a different
  /// stage name from "Villian".
  static String artistKey(String raw) =>
      raw.toLowerCase().replaceAll('ё', 'е').replaceAll(_spaces, ' ').trim();

  /// Performers credited on [raw] in credit order: "MadKid & VILLIAN" →
  /// [MadKid, VILLIAN], "A feat. B" → [A, B], "A и B" → [A, B].
  static List<String> credits(String raw) {
    final text = raw.replaceAllMapped(_featMarker, (_) => ', ');
    final out = <String>[];
    final seen = <String>{};
    for (final part in text.split(_creditSeparator)) {
      final clean = part
          .replaceAll(_spaces, ' ')
          .replaceAll(_edgeOpen, '')
          .replaceAll(_edgeClose, '')
          .trim();
      if (clean.isEmpty) continue;
      if (seen.add(artistKey(clean))) out.add(clean);
    }
    return out;
  }

  /// True when [artistName] appears in [artistField]'s credit list.
  static bool creditsArtist(String artistField, String artistName) {
    final wanted = artistKey(artistName);
    if (wanted.isEmpty) return false;
    if (artistKey(artistField) == wanted) return true;
    return credits(artistField).any((c) => artistKey(c) == wanted);
  }

  /// True when [artistName] is credited before any "feat." marker, i.e. a
  /// primary performer of the recording rather than a guest.
  static bool creditedAsPrimary(String artistField, String artistName) {
    final wanted = artistKey(artistName);
    if (wanted.isEmpty) return false;
    if (artistKey(artistField) == wanted) return true;
    final feat = _featMarker.firstMatch(artistField);
    final primaryBlock = feat == null
        ? artistField
        : artistField.substring(0, feat.start);
    return credits(primaryBlock).any((c) => artistKey(c) == wanted);
  }

  /// True when the track is crediting [artistName] at all.
  static bool trackCreditsArtist(MediaTrack track, String artistName) =>
      creditsArtist(track.artist, artistName);

  /// True when the track's title is just a credited performer's name
  /// ("Vill(i)an" by Villian): a name-squatting placeholder, not a song.
  static bool isSelfTitled(MediaTrack track) {
    final title = titleKey(track.title);
    if (title.isEmpty) return false;
    return credits(track.artist).any((c) => titleKey(c) == title);
  }

  /// Identity check for the artist page: is [track] really by the wanted
  /// performer? [platformArtistId] is the wanted artist's canonical id on the
  /// track's own platform (YouTube channel browseId for youtubeMusic tracks,
  /// iTunes artistId for catalog tracks, null when unknown).
  ///
  /// * matching platform ids mean the same performer even with a stylized
  ///   name;
  /// * a primary credit with the same name but a *different* platform id is a
  ///   same-named homonym and is rejected;
  /// * a secondary credit (collab / feature) matching the exact name is kept.
  static bool belongsTo(
    MediaTrack track, {
    required String artistName,
    String? platformArtistId,
  }) {
    final wanted = artistKey(artistName);
    if (wanted.isEmpty) return false;
    final wantedId = (platformArtistId ?? '').trim().toLowerCase();
    final trackId = (track.artistId ?? '').trim().toLowerCase();
    final comparable = wantedId.isNotEmpty && trackId.isNotEmpty;
    if (comparable && wantedId == trackId) return true;
    if (artistKey(track.artist) == wanted) return !comparable;
    final list = credits(track.artist);
    for (var i = 0; i < list.length; i++) {
      if (artistKey(list[i]) != wanted) continue;
      if (i == 0) return !comparable;
      return true;
    }
    return false;
  }
}
