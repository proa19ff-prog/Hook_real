enum LyricsDisplayMode {
  lines,
  karaoke,
  focus;

  String get assetPath => 'assets/animations/lyrics_$name.json';

  static LyricsDisplayMode fromName(String? value) => values.firstWhere(
        (mode) => mode.name == value,
        orElse: () => karaoke,
      );
}
