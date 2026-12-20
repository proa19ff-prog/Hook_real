import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/extractor/models/media_track.dart';

class LocalStorageService {
  static const String _favoritesKey = 'hook_favorites_tracks';
  static const String _historyKey = 'hook_history_tracks';
  static const String _playlistsKey = 'hook_user_playlists';
  static const String _activeThemeKey = 'hook_active_theme_id';
  static const String _customThemeJsonKey = 'hook_custom_theme_json';
  static const int _maxHistoryCount = 100;

  final SharedPreferences _prefs;
  final StreamController<void> _favoritesController =
      StreamController<void>.broadcast();
  final StreamController<String> _changesController =
      StreamController<String>.broadcast();

  Stream<void> get favoritesChanges => _favoritesController.stream;

  /// Emits the sync-relevant storage key ('favorites', 'history', …) after
  /// every local mutation. The account sync layer watches this to push.
  Stream<String> get changes => _changesController.stream;

  LocalStorageService(this._prefs);

  void _notify(String key) {
    if (!_changesController.isClosed) _changesController.add(key);
  }

  static Future<LocalStorageService> create() async {
    final prefs = await SharedPreferences.getInstance();
    return LocalStorageService(prefs);
  }

  // --- THEME PERSISTENCE ---
  static const String _oledDefaultAppliedKey = 'hook_oled_default_applied';

  /// Whether the switch to OLED Monolith as the default theme already ran.
  bool get oledDefaultApplied =>
      _prefs.getBool(_oledDefaultAppliedKey) ?? false;
  Future<void> markOledDefaultApplied() =>
      _prefs.setBool(_oledDefaultAppliedKey, true);

  String? getSavedThemeId() => _prefs.getString(_activeThemeKey);
  Future<void> saveThemeId(String id) async {
    await _prefs.setString(_activeThemeKey, id);
    _notify('theme_id');
  }

  String? getSavedCustomThemeJson() => _prefs.getString(_customThemeJsonKey);
  Future<void> saveCustomThemeJson(String json) async {
    await _prefs.setString(_customThemeJsonKey, json);
    _notify('custom_theme_json');
  }

  // --- LOCALE ---
  String? getLocaleCode() => _prefs.getString('hook_locale_code');
  Future<void> saveLocaleCode(String code) =>
      _prefs.setString('hook_locale_code', code);

  // --- REMOTE RESOLVER ---
  String? getRemoteResolverUrl() =>
      _prefs.getString('hook_remote_resolver_url');
  Future<void> saveRemoteResolverUrl(String? url) =>
      url == null || url.trim().isEmpty
      ? _prefs.remove('hook_remote_resolver_url')
      : _prefs.setString('hook_remote_resolver_url', url.trim());

  // --- PLAYBACK PREFERENCES ---

  /// Haptics on taps. On by default: the rest of the UI was built assuming it.
  bool getHapticsEnabled() => _prefs.getBool('hook_haptics') ?? true;
  Future<void> saveHapticsEnabled(bool enabled) async {
    await _prefs.setBool('hook_haptics', enabled);
    _notify('haptics');
  }

  /// Forces the reduce-motion media query, whatever the OS says.
  bool getReduceMotion() => _prefs.getBool('hook_reduce_motion') ?? false;
  Future<void> saveReduceMotion(bool enabled) async {
    await _prefs.setBool('hook_reduce_motion', enabled);
    _notify('reduce_motion');
  }

  /// Warming the next tracks in the background. Defaults to on: skipping is
  /// the whole reason it exists.
  bool getBackgroundPrefetch() =>
      _prefs.getBool('hook_background_prefetch') ?? true;
  Future<void> saveBackgroundPrefetch(bool enabled) async {
    await _prefs.setBool('hook_background_prefetch', enabled);
    _notify('background_prefetch');
  }

  /// Denser track rows on every list. Off by default: the regular rhythm is
  /// the design default, compact is for people who want more songs on screen.
  bool getCompactLists() => _prefs.getBool('hook_compact_lists') ?? false;
  Future<void> saveCompactLists(bool enabled) async {
    await _prefs.setBool('hook_compact_lists', enabled);
    _notify('compact_lists');
  }

  // --- RECOMMENDATION QUALITY ---
  static const String _recommendationQualityKey =
      'hook_recommendation_quality';

  /// Stored mode name (`originalsOnly` / `preferOriginals` / `allVersions`).
  /// Null on first launch so callers apply the default.
  String? getRecommendationQuality() =>
      _prefs.getString(_recommendationQualityKey);
  Future<void> saveRecommendationQuality(String value) async {
    await _prefs.setString(_recommendationQualityKey, value);
    _notify('recommendation_quality');
  }

  // --- ONBOARDING ---
  bool getOnboardingDone() => _prefs.getBool('hook_onboarding_done') ?? false;
  Future<void> saveOnboardingDone() =>
      _prefs.setBool('hook_onboarding_done', true);

  // --- LYRICS PRESENTATION ---
  bool getLyricsAutoHide() => _prefs.getBool('hook_lyrics_auto_hide') ?? true;
  Future<void> saveLyricsAutoHide(bool enabled) async {
    await _prefs.setBool('hook_lyrics_auto_hide', enabled);
    _notify('lyrics_auto_hide');
  }

  bool getLyricsShowPerformers() =>
      _prefs.getBool('hook_lyrics_show_performers') ?? true;
  Future<void> saveLyricsShowPerformers(bool enabled) async {
    await _prefs.setBool('hook_lyrics_show_performers', enabled);
    _notify('lyrics_show_performers');
  }

  bool getLyricsShowSections() =>
      _prefs.getBool('hook_lyrics_show_sections') ?? true;
  Future<void> saveLyricsShowSections(bool enabled) async {
    await _prefs.setBool('hook_lyrics_show_sections', enabled);
    _notify('lyrics_show_sections');
  }

  bool getLyricsAutoIntroOffset() =>
      _prefs.getBool('hook_lyrics_auto_intro') ?? true;
  Future<void> saveLyricsAutoIntroOffset(bool enabled) async {
    await _prefs.setBool('hook_lyrics_auto_intro', enabled);
    _notify('lyrics_auto_intro');
  }

  String? getLyricsDisplayMode() =>
      _prefs.getString('hook_lyrics_display_mode');
  Future<void> saveLyricsDisplayMode(String mode) async {
    await _prefs.setString('hook_lyrics_display_mode', mode);
    _notify('lyrics_display_mode');
  }

  String getLyricsDefaultSource() =>
      _prefs.getString('hook_lyrics_default_source') ?? 'auto';
  Future<void> saveLyricsDefaultSource(String source) async {
    await _prefs.setString('hook_lyrics_default_source', source);
    _notify('lyrics_default_source');
  }

  Map<String, String> getLyricsTrackSources() {
    try {
      final decoded = jsonDecode(
        _prefs.getString('hook_lyrics_track_sources') ?? '{}',
      );
      if (decoded is! Map) return const {};
      return {
        for (final entry in decoded.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> saveLyricsTrackSource(String trackId, String? source) async {
    final map = Map<String, String>.from(getLyricsTrackSources())
      ..remove(trackId);
    if (source != null) {
      map[trackId] = source;
    }
    while (map.length > 200) {
      map.remove(map.keys.first);
    }
    await _prefs.setString('hook_lyrics_track_sources', jsonEncode(map));
    _notify('lyrics_track_sources');
  }

  Map<String, dynamic> _lyricsOffsets() {
    try {
      final decoded = jsonDecode(
        _prefs.getString('hook_lyrics_offsets') ?? '{}',
      );
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  /// Every hand-tuned lyrics offset, keyed `source:id`, in seconds.
  Map<String, double> getLyricsOffsets() => {
        for (final entry in _lyricsOffsets().entries)
          if (entry.value is num && (entry.value as num).isFinite)
            entry.key: (entry.value as num).toDouble(),
      };

  double getLyricsOffset(String trackKey) {
    final value = _lyricsOffsets()[trackKey];
    return value is num && value.isFinite
        ? value.toDouble().clamp(-45.0, 45.0)
        : 0.0;
  }

  /// Whether the listener has tuned this track by hand. An absent entry
  /// means the auto intro compensation may take over.
  bool hasLyricsOffset(String trackKey) =>
      _lyricsOffsets().containsKey(trackKey);

  // --- Update checks -------------------------------------------------------

  static const _updateLastCheckKey = 'hook_update_last_check';

  DateTime? get lastUpdateCheck {
    final ms = _prefs.getInt(_updateLastCheckKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  Future<void> markUpdateChecked() => _prefs.setInt(
        _updateLastCheckKey,
        DateTime.now().millisecondsSinceEpoch,
      );

  Future<void> saveLyricsOffset(String trackKey, double seconds) async {
    if (!seconds.isFinite) return;
    final offsets = _lyricsOffsets()..remove(trackKey);
    if (seconds != 0) offsets[trackKey] = seconds.clamp(-45.0, 45.0);
    while (offsets.length > 200) {
      offsets.remove(offsets.keys.first);
    }
    await _prefs.setString('hook_lyrics_offsets', jsonEncode(offsets));
    _notify('lyrics_offsets');
  }

  // --- FAVORITES ---
  List<MediaTrack> getFavorites() {
    final raw = _prefs.getStringList(_favoritesKey) ?? [];
    return raw
        .map((str) {
          try {
            return MediaTrack.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<MediaTrack>()
        .toList();
  }

  Future<bool> isFavorite(String trackId, {TrackSource? source}) async {
    final favorites = getFavorites();
    return favorites.any(
      (t) => t.id == trackId && (source == null || t.source == source),
    );
  }

  Future<void> toggleFavorite(MediaTrack track) async {
    final favorites = getFavorites();
    final index = favorites.indexWhere(
      (t) => t.id == track.id && t.source == track.source,
    );
    if (index >= 0) {
      favorites.removeAt(index);
    } else {
      favorites.insert(0, track);
    }
    await _saveFavorites(favorites);
    if (!_favoritesController.isClosed) _favoritesController.add(null);
  }

  Future<void> _saveFavorites(List<MediaTrack> tracks) async {
    final serialized = tracks.map((t) => jsonEncode(t.toJson())).toList();
    await _prefs.setStringList(_favoritesKey, serialized);
  }

  // --- PLAYBACK HISTORY ---
  List<MediaTrack> getHistory() {
    final raw = _prefs.getStringList(_historyKey) ?? [];
    return raw
        .map((str) {
          try {
            return MediaTrack.fromJson(jsonDecode(str) as Map<String, dynamic>);
          } catch (_) {
            return null;
          }
        })
        .whereType<MediaTrack>()
        .toList();
  }

  Future<void> addToHistory(MediaTrack track) async {
    final history = getHistory();
    history.removeWhere((t) => t.id == track.id && t.source == track.source);
    history.insert(0, track);
    if (history.length > _maxHistoryCount) {
      history.removeLast();
    }
    final serialized = history.map((t) => jsonEncode(t.toJson())).toList();
    await _prefs.setStringList(_historyKey, serialized);
    _notify('history');
  }

  Future<void> clearHistory() async {
    await _prefs.remove(_historyKey);
    _notify('history');
  }

  Future<void> removeFromHistory(MediaTrack track) async {
    final history = getHistory()
      ..removeWhere((t) => t.id == track.id && t.source == track.source);
    final serialized = history.map((t) => jsonEncode(t.toJson())).toList();
    await _prefs.setStringList(_historyKey, serialized);
    _notify('history');
  }

  // --- SEARCH HISTORY ---
  static const String _searchHistoryKey = 'hook_search_history';
  static const int _maxSearchHistoryCount = 15;

  List<String> getSearchHistory() =>
      _prefs.getStringList(_searchHistoryKey) ?? [];

  Future<void> addSearchQuery(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || trimmed.length < 2) return;
    final history = getSearchHistory()
      ..removeWhere((q) => q.toLowerCase() == trimmed.toLowerCase());
    history.insert(0, trimmed);
    if (history.length > _maxSearchHistoryCount) history.removeLast();
    await _prefs.setStringList(_searchHistoryKey, history);
    _notify('search_history');
  }

  Future<void> removeSearchQuery(String query) async {
    final history = getSearchHistory()
      ..removeWhere((q) => q.toLowerCase() == query.trim().toLowerCase());
    await _prefs.setStringList(_searchHistoryKey, history);
    _notify('search_history');
  }

  Future<void> clearSearchHistory() async {
    await _prefs.remove(_searchHistoryKey);
    _notify('search_history');
  }

  // --- PLAY SIGNALS (personal recommendations) ---
  static const String _playCountsKey = 'hook_play_counts';
  static const String _playTimestampsKey = 'hook_play_timestamps';
  static const int _maxPlaySignalEntries = 500;

  Map<String, int> _intMap(String key) {
    try {
      final decoded = jsonDecode(_prefs.getString(key) ?? '{}');
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is num) entry.key as String: (entry.value as num).toInt(),
      };
    } catch (_) {
      return {};
    }
  }

  // Device-only feedback, independent of the synced play counters. Recently
  // skipped tracks can recover if the listener later plays them to the end.
  static const _feedbackKey = 'hook_listen_feedback';
  Map<String, int> getListenFeedback() => _intMap(_feedbackKey);

  Future<void> recordListen(String key, {required bool finished}) async {
    final values = getListenFeedback();
    final last = values.remove(key) ?? 0;
    values[key] = (last + (finished ? 1 : -1)).clamp(-3, 3);
    if (values.length > _maxPlaySignalEntries) values.remove(values.keys.first);
    await _prefs.setString(_feedbackKey, jsonEncode(values));
  }

  /// How many times a track (by artist|title key) was actually played.
  Map<String, int> getPlayCounts() => _intMap(_playCountsKey);

  /// Epoch milliseconds of the last play, for recency decay.
  Map<String, int> getPlayTimestamps() => _intMap(_playTimestampsKey);

  Future<void> registerPlay(String trackKey) async {
    final counts = getPlayCounts();
    counts[trackKey] = (counts[trackKey] ?? 0) + 1;
    while (counts.length > _maxPlaySignalEntries) {
      counts.remove(counts.keys.first);
    }
    final stamps = getPlayTimestamps()
      ..[trackKey] = DateTime.now().millisecondsSinceEpoch;
    while (stamps.length > _maxPlaySignalEntries) {
      stamps.remove(stamps.keys.first);
    }
    await _prefs.setString(_playCountsKey, jsonEncode(counts));
    await _prefs.setString(_playTimestampsKey, jsonEncode(stamps));
    _notify('play_counts');
    _notify('play_timestamps');
  }

  // --- DISLIKED ARTISTS (recommendation feedback) ---
  static const String _dislikedArtistsKey = 'hook_disliked_artists';
  static const _hiddenSongs = 'hook_hidden_songs_v1';
  static const _moments = 'hook_song_moments_v1';

  Set<String> getHiddenSongs() =>
      (_prefs.getStringList(_hiddenSongs) ?? const <String>[]).toSet();

  Future<bool> setSongHidden(String key, bool hidden) {
    final songs = getHiddenSongs();
    if (hidden) {
      songs.add(key);
    } else {
      songs.remove(key);
    }
    return _prefs.setStringList(_hiddenSongs, songs.toList());
  }

  // --- REUPLOAD REPORTS (device-only feedback) ---
  // "This is a re-upload" marks one concrete recording (source:id) so it is
  // never chosen automatically again. It never blocks the composition or the
  // artist and is never pushed to any server: only AutoSelection reads it.
  static const String _reuploadReportsKey = 'hook_reupload_reports_v1';
  static const int _maxReuploadReports = 300;

  /// recording key (`source:id`) -> song key (artist|title identity).
  Map<String, String> getReuploadReports() {
    try {
      final decoded = jsonDecode(_prefs.getString(_reuploadReportsKey) ?? '{}');
      if (decoded is Map) {
        return {
          for (final entry in decoded.entries)
            if (entry.value is String)
              entry.key.toString(): entry.value as String,
        };
      }
    } catch (_) {}
    return {};
  }

  bool isReuploadReported(String recordingKey) =>
      getReuploadReports().containsKey(recordingKey);

  Future<void> markReupload(String recordingKey, String songKey) async {
    final reports = getReuploadReports();
    reports.remove(recordingKey);
    reports[recordingKey] = songKey;
    while (reports.length > _maxReuploadReports) {
      reports.remove(reports.keys.first);
    }
    await _prefs.setString(_reuploadReportsKey, jsonEncode(reports));
  }

  Future<void> undoReupload(String recordingKey) async {
    final reports = getReuploadReports();
    if (reports.remove(recordingKey) == null) return;
    await _prefs.setString(_reuploadReportsKey, jsonEncode(reports));
  }

  // --- RECORDING MATCH CACHE (device-only) ---
  // Confirmed recording matches (target key -> matched track) persisted
  // separately from temporary signed stream URLs, so metadata verification
  // survives restarts without caching expiring CDN links.
  static const String _recordingMatchesKey = 'hook_recording_matches_v1';

  Map<String, dynamic> getRecordingMatches() {
    try {
      final decoded = jsonDecode(_prefs.getString(_recordingMatchesKey) ?? '{}');
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return const {};
  }

  Future<void> setRecordingMatches(Map<String, dynamic> matches) =>
      _prefs.setString(_recordingMatchesKey, jsonEncode(matches));

  // Store whole seconds, never signed URLs or local filenames.
  Map<String, dynamic> _readMoments() {
    try {
      final json = jsonDecode(_prefs.getString(_moments) ?? '{}');
      if (json is Map<String, dynamic>) return json;
    } on FormatException {
      return {};
    }
    return {};
  }

  List<int> songMoments(String key) {
    final value = _readMoments()[key];
    if (value is! List) return [];
    return value.whereType<int>().where((s) => s >= 0).toSet().toList()..sort();
  }

  Future<bool> setSongMoment(String key, int seconds, bool saved) {
    if (seconds < 0) return Future.value(false);
    final map = _readMoments();
    final values = songMoments(key).toSet();
    if (saved) {
      values.add(seconds);
    } else {
      values.remove(seconds);
    }
    if (values.isEmpty) {
      map.remove(key);
    } else {
      map[key] = values.toList()..sort();
    }
    return _prefs.setString(_moments, jsonEncode(map));
  }
  static const int _maxDislikedArtists = 300;

  List<String> getDislikedArtists() =>
      _prefs.getStringList(_dislikedArtistsKey) ?? [];

  bool isDislikedArtist(String artist) =>
      getDislikedArtists().contains(artist.trim());

  Future<void> toggleDislikedArtist(String artist) async {
    final name = artist.trim();
    if (name.isEmpty) return;
    final disliked = getDislikedArtists();
    if (!disliked.remove(name)) {
      disliked.insert(0, name);
      if (disliked.length > _maxDislikedArtists) {
        disliked.removeLast();
      }
    }
    await _prefs.setStringList(_dislikedArtistsKey, disliked);
    _notify('disliked_artists');
  }

  // --- PLAYLISTS ---
  Map<String, List<MediaTrack>> getPlaylists() {
    final raw = _prefs.getString(_playlistsKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final result = <String, List<MediaTrack>>{};
      decoded.forEach((key, value) {
        if (value is List) {
          result[key] = value
              .map((item) {
                try {
                  return MediaTrack.fromJson(item as Map<String, dynamic>);
                } catch (_) {
                  return null;
                }
              })
              .whereType<MediaTrack>()
              .toList();
        }
      });
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> savePlaylist(String name, List<MediaTrack> tracks) async {
    final playlists = getPlaylists();
    playlists[name] = tracks;
    final serialized = playlists.map(
      (key, list) => MapEntry(key, list.map((t) => t.toJson()).toList()),
    );
    await _prefs.setString(_playlistsKey, jsonEncode(serialized));
    _notify('playlists');
  }

  Future<void> deletePlaylist(String name) async {
    final playlists = getPlaylists();
    playlists.remove(name);
    final serialized = playlists.map(
      (key, list) => MapEntry(key, list.map((t) => t.toJson()).toList()),
    );
    await _prefs.setString(_playlistsKey, jsonEncode(serialized));
    _notify('playlists');
  }

  // --- SYNC APPLY (full-value writes used by the account sync layer) ---
  // These emit the same change signals as the user-facing mutators so every
  // listening notifier refreshes; the sync layer itself ignores events it
  // caused via its applying-remote flag.

  Future<void> setFavorites(List<MediaTrack> tracks) async {
    await _saveFavorites(tracks);
    if (!_favoritesController.isClosed) _favoritesController.add(null);
    _notify('favorites');
  }

  Future<void> setHistory(List<MediaTrack> tracks) async {
    final capped = tracks.length > _maxHistoryCount
        ? tracks.sublist(0, _maxHistoryCount)
        : tracks;
    final serialized = capped.map((t) => jsonEncode(t.toJson())).toList();
    await _prefs.setStringList(_historyKey, serialized);
    _notify('history');
  }

  Future<void> setPlaylists(Map<String, List<MediaTrack>> playlists) async {
    final serialized = playlists.map(
      (key, list) => MapEntry(key, list.map((t) => t.toJson()).toList()),
    );
    await _prefs.setString(_playlistsKey, jsonEncode(serialized));
    _notify('playlists');
  }

  Future<void> setSearchHistory(List<String> queries) async {
    final capped = queries.length > _maxSearchHistoryCount
        ? queries.sublist(0, _maxSearchHistoryCount)
        : queries;
    await _prefs.setStringList(_searchHistoryKey, capped);
    _notify('search_history');
  }

  Future<void> setPlayCounts(Map<String, int> counts) =>
      _prefs.setString(_playCountsKey, jsonEncode(counts));

  Future<void> setPlayTimestamps(Map<String, int> stamps) =>
      _prefs.setString(_playTimestampsKey, jsonEncode(stamps));

  Future<void> setLyricsOffsets(Map<String, double> offsets) =>
      _prefs.setString('hook_lyrics_offsets', jsonEncode(offsets));

  Future<void> setDislikedArtists(List<String> artists) =>
      _prefs.setStringList(_dislikedArtistsKey, artists);

  // --- WINDOW (Windows desktop) ---
  bool getWindowOnTop() => _prefs.getBool('hook_window_on_top') ?? false;
  Future<void> saveWindowOnTop(bool value) =>
      _prefs.setBool('hook_window_on_top', value);

  // --- RESUME STATE (continue listening on another device) ---
  static const String _resumeStateKey = 'hook_resume_state';

  /// The latest playing position snapshot, synced across devices. Shape:
  /// `{track: MediaTrack json, positionMs: int, device: String, at: epochMs}`.
  Map<String, dynamic>? getResumeState() {
    try {
      final decoded = jsonDecode(_prefs.getString(_resumeStateKey) ?? '');
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveResumeState(Map<String, dynamic> state) =>
      _prefs.setString(_resumeStateKey, jsonEncode(state));

  // --- SYNC META (engine bookkeeping: key timestamps + tombstones) ---

  static const String _syncMetaKey = 'hook_sync_meta';

  Map<String, dynamic> getSyncMeta() {
    try {
      final decoded = jsonDecode(_prefs.getString(_syncMetaKey) ?? '{}');
      return decoded is Map<String, dynamic> ? decoded : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> setSyncMeta(Map<String, dynamic> meta) =>
      _prefs.setString(_syncMetaKey, jsonEncode(meta));
}
