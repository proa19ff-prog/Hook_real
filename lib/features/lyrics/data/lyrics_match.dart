/// Decides whether a lyrics record from a provider belongs to the playing
/// track. A wrong match is worse than none: lyrics from another song (or a
/// remix with a different structure) never line up with the audio.
class LyricsMatch {
  static final _brackets = RegExp(r'[\(\[\{].*?[\)\]\}]');
  static final _feat = RegExp(r'\s(feat|ft|prod)\.?\s.*$', caseSensitive: false);
  static final _nonWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
  static final _spaces = RegExp(r'\s+');
  static final _artistSplit =
      RegExp(r'\s*(?:,|&|\bfeat\.?|\bft\.?|\bx\b|\band\b|\bи\b)\s*', caseSensitive: false);
  static final _variant = RegExp(
    r'\b(remix|rmx|live|acoustic|instrumental|karaoke|sped(?:[\s_-]*up)?|slowed|reverb|nightcore|8d|chopped|screwed|pitch(?:ed)?|cover|edit|mashup|remaster(?:ed)?)\b',
    caseSensitive: false,
  );

  static String norm(String s) => s
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll(_brackets, ' ')
      .replaceAll(_feat, ' ')
      .replaceAll(_nonWord, ' ')
      .replaceAll(_spaces, ' ')
      .trim();

  /// Spaces dropped and stylized digits read as letters ("madk1d" = "madkid").
  static String compact(String s) => norm(s)
      .replaceAll(' ', '')
      .replaceAll('0', 'o')
      .replaceAll('1', 'i')
      .replaceAll('3', 'e')
      .replaceAll('4', 'a');

  static Set<String> variants(String s) => {
        for (final m in _variant.allMatches(s))
          m.group(1)!.toLowerCase().replaceAll('remastered', 'remaster'),
      }..remove('remaster');

  static List<String> artistParts(String artist) => artist
      .split(_artistSplit)
      .map(compact)
      .where((p) => p.length >= 2)
      .toList();

  static const _cyrillicToLatin = <String, String>{
    'а': 'a',
    'б': 'b',
    'в': 'v',
    'г': 'g',
    'д': 'd',
    'е': 'e',
    'ж': 'zh',
    'з': 'z',
    'и': 'i',
    'й': 'i',
    'к': 'k',
    'л': 'l',
    'м': 'm',
    'н': 'n',
    'о': 'o',
    'п': 'p',
    'р': 'r',
    'с': 's',
    'т': 't',
    'у': 'u',
    'ф': 'f',
    'х': 'kh',
    'ц': 'ts',
    'ч': 'ch',
    'ш': 'sh',
    'щ': 'shch',
    'ъ': '',
    'ы': 'y',
    'ь': '',
    'э': 'e',
    'ю': 'yu',
    'я': 'ya',
  };

  /// Transliterates Cyrillic artist tokens so `"Кино"` matches `"Kino"` and
  /// `"Виктор Цой"` matches `"Viktor Tsoi"` when upstream uses Latin metadata.
  static String translitCompact(String s) {
    final base = compact(s);
    final out = StringBuffer();
    for (var i = 0; i < base.length; i++) {
      final ch = base[i];
      out.write(_cyrillicToLatin[ch] ?? ch);
    }
    return out.toString();
  }

  static bool _artistsMatch(String wantPart, String gotPart) {
    if (wantPart == gotPart ||
        gotPart.contains(wantPart) ||
        wantPart.contains(gotPart)) {
      return true;
    }
    final wt = translitCompact(wantPart);
    final gt = translitCompact(gotPart);
    if (wt.length < 2 || gt.length < 2) return false;
    return wt == gt || gt.contains(wt) || wt.contains(gt);
  }

  /// Returns a match score, or null when [title]/[artists] is not the track.
  static double? score({
    required String wantTitle,
    required String wantArtist,
    Duration? wantDuration,
    required String title,
    required List<String> artists,
    Duration? duration,
  }) {
    final wt = norm(wantTitle);
    final t = norm(title);
    if (wt.isEmpty || t.isEmpty) return null;

    double s;
    if (t == wt) {
      s = 3;
    } else if (' $t '.contains(' $wt ') || ' $wt '.contains(' $t ')) {
      s = 1.5;
    } else {
      return null;
    }

    // "Song (Live)" has different timings than "Song".
    if (variants(title).difference(variants(wantTitle)).isNotEmpty) {
      return null;
    }

    final want = artistParts(wantArtist);
    final got = artists.expand(artistParts).toList();
    final artistOk = want.any(
      (w) => got.any((g) => _artistsMatch(w, g)),
    );
    if (artistOk) s += 2;

    final wantSec = wantDuration?.inSeconds ?? 0;
    final gotSec = duration?.inSeconds ?? 0;
    int? diff;
    if (wantSec > 0 && gotSec > 0) {
      diff = (wantSec - gotSec).abs();
      if (diff > 20) return null;
      if (diff <= 3) {
        s += 2;
      } else if (diff <= 8) {
        s += 1;
      }
    }

    // A same-titled song by another artist is a different recording even
    // when the length coincides — showing its text under the track reads as
    // "wrong lyrics", which is worse than showing none.
    if (!artistOk) return null;
    return s;
  }
}
