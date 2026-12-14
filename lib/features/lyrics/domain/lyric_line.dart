enum LyricPlacement { left, right, center }

enum LyricsSyncPrecision { syllable, word, line, unsynced }

class LyricWord {
  final String text;
  final Duration startTime;
  final Duration endTime;

  const LyricWord({
    required this.text,
    required this.startTime,
    required this.endTime,
  });

  Duration get duration =>
      endTime > startTime ? endTime - startTime : Duration.zero;

  bool get endsWithWhitespace =>
      text.isNotEmpty && _trailingSpace.hasMatch(text);

  bool get startsWithWhitespace =>
      text.isNotEmpty && _leadingSpace.hasMatch(text);

  bool isActiveAt(Duration position) =>
      position >= startTime && position < endTime;

  static final RegExp _trailingSpace = RegExp(r'\s$');
  static final RegExp _leadingSpace = RegExp(r'^\s');
}

/// Groups consecutive timed syllables that belong to the same written word
/// (for example `"e"` + `"nough"` or `"아파"` + `"트 "`), so line wrapping never
/// tears a word in half while keeping each syllable's individual timing.
List<List<LyricWord>> groupWordClusters(List<LyricWord> words) {
  if (words.isEmpty) return const [];
  final clusters = <List<LyricWord>>[];
  var current = <LyricWord>[words.first];
  var currentLen = words.first.text.trim().length;

  for (var i = 1; i < words.length; i++) {
    final prev = words[i - 1];
    final next = words[i];
    final nextLen = next.text.trim().length;
    final joinsSameWord =
        !prev.endsWithWhitespace &&
        !next.startsWithWhitespace &&
        prev.text.trim().isNotEmpty &&
        next.text.trim().isNotEmpty &&
        currentLen + nextLen <= 40 &&
        !_isUnspacedScriptBoundary(prev.text, next.text);

    if (joinsSameWord) {
      current.add(next);
      currentLen += nextLen;
    } else {
      clusters.add(current);
      current = <LyricWord>[next];
      currentLen = nextLen;
    }
  }
  clusters.add(current);
  return clusters;
}

bool _isUnspacedScriptBoundary(String prev, String next) {
  final a = prev.trimRight();
  final b = next.trimLeft();
  if (a.isEmpty || b.isEmpty) return false;
  final prevRune = a.runes.last;
  final nextRune = b.runes.first;
  // Keep multi-kanji / Chinese compound words together; break when switching
  // between ideographs and Japanese kana (okurigana / particles).
  return (_isCjkIdeograph(prevRune) && _isKana(nextRune)) ||
      (_isKana(prevRune) && _isCjkIdeograph(nextRune));
}

bool _isKana(int rune) => rune >= 0x3040 && rune <= 0x30FF;

bool _isCjkIdeograph(int rune) =>
    (rune >= 0x4E00 && rune <= 0x9FFF) || // CJK Unified Ideographs
    (rune >= 0x3400 && rune <= 0x4DBF); // CJK Extension A

class LyricLine {
  final Duration startTime;
  final Duration? endTime;
  final String text;
  final List<LyricWord> words;
  final bool hasRealWordTimings;
  final String? singer;
  final LyricPlacement placement;
  final bool isBacking;
  final List<LyricLine> backingVocals;
  final String? songPart;
  final String? performer;

  const LyricLine({
    required this.startTime,
    this.endTime,
    required this.text,
    this.words = const [],
    this.hasRealWordTimings = false,
    this.singer,
    this.placement = LyricPlacement.left,
    this.isBacking = false,
    this.backingVocals = const [],
    this.songPart,
    this.performer,
  });

  bool get hasWordTimings => words.isNotEmpty;

  Duration get vocalEnd => words.isNotEmpty
      ? words.fold(
          startTime,
          (end, word) => word.endTime > end ? word.endTime : end,
        )
      : (endTime ?? startTime);

  Duration get groupEnd => backingVocals.fold(
    endTime ?? vocalEnd,
    (end, line) => line.groupEnd > end ? line.groupEnd : end,
  );

  bool isActiveAt(Duration position) =>
      position >= startTime && (endTime == null || position < endTime!);

  LyricLine copyWith({
    List<LyricLine>? backingVocals,
    String? singer,
    LyricPlacement? placement,
    String? songPart,
    String? performer,
  }) => LyricLine(
    startTime: startTime,
    endTime: endTime,
    text: text,
    words: words,
    hasRealWordTimings: hasRealWordTimings,
    singer: singer ?? this.singer,
    placement: placement ?? this.placement,
    isBacking: isBacking,
    backingVocals: backingVocals ?? this.backingVocals,
    songPart: songPart ?? this.songPart,
    performer: performer ?? this.performer,
  );
}
