import 'dart:io';
import 'dart:ui';

import '../../features/extractor/models/media_track.dart';
import '../../features/lyrics/domain/lyrics_display_mode.dart';
import '../../l10n/generated/app_localizations.dart';
import 'supported_languages.dart';

/// Resolves localized strings outside the widget tree (e.g. background player
/// service or Android notification channel setup during app startup).
AppLocalizations resolvedAppStrings(String? savedLocaleCode) {
  final raw = (savedLocaleCode != null && savedLocaleCode != 'system')
      ? savedLocaleCode
      : Platform.localeName;
  final lang = raw.split(RegExp(r'[_-]')).first.toLowerCase();
  final match = supportedLanguages.any((pair) => pair.$1 == lang) ? lang : 'en';
  return lookupAppLocalizations(Locale(match));
}

extension LocalizedTrackSource on TrackSource {
  String labelFor(AppLocalizations strings) => switch (this) {
    TrackSource.soundcloud => strings.sourceSoundCloud,
    TrackSource.local => strings.sourceDevice,
    TrackSource.spotify => strings.sourceCatalog,
    TrackSource.youtubeMusic => strings.sourceYouTube,
    TrackSource.audius => strings.sourceAudius,
    TrackSource.remote => strings.sourceServer,
  };
}

extension LocalizedLyricsDisplayMode on LyricsDisplayMode {
  String labelFor(AppLocalizations strings) => switch (this) {
    LyricsDisplayMode.lines => strings.lyricsModeLines,
    LyricsDisplayMode.karaoke => strings.lyricsModeKaraoke,
    LyricsDisplayMode.focus => strings.lyricsModeFocus,
  };

  String descriptionFor(AppLocalizations strings) => switch (this) {
    LyricsDisplayMode.lines => strings.lyricsModeLinesDescription,
    LyricsDisplayMode.karaoke => strings.lyricsModeKaraokeDescription,
    LyricsDisplayMode.focus => strings.lyricsModeFocusDescription,
  };
}
