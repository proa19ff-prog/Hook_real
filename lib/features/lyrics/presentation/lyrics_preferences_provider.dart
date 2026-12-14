import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../data/lyrics_result.dart';
import '../domain/lyrics_display_mode.dart';

class LyricsDisplayModeNotifier extends StateNotifier<LyricsDisplayMode> {
  final LocalStorageService _storage;
  LyricsDisplayModeNotifier(this._storage)
    : super(LyricsDisplayMode.fromName(_storage.getLyricsDisplayMode()));

  Future<void> select(LyricsDisplayMode mode) async {
    state = mode;
    await _storage.saveLyricsDisplayMode(mode.name);
  }
}

final lyricsDisplayModeProvider =
    StateNotifierProvider<LyricsDisplayModeNotifier, LyricsDisplayMode>((ref) {
      return LyricsDisplayModeNotifier(ref.watch(localStorageServiceProvider));
    });

/// Stable per-track key for persisted and auto-intro lyrics timing offsets.
/// Uses the resolved recording duration when available so YouTube/SoundCloud
/// reuploads with intros keep their own alignment key.
String? lyricsOffsetKeyOf(MediaTrack? track, {Duration? resolvedDuration}) {
  if (track == null) return null;
  final effective =
      (resolvedDuration != null && resolvedDuration > Duration.zero)
      ? resolvedDuration
      : track.duration;
  return '${track.source.name}:${track.id}:${effective.inMilliseconds}';
}

/// Shared live registry of per-track lyrics timing offsets (manual + auto
/// intro compensation) so the main karaoke view and preview pill stay aligned.
class LyricsOffsetsNotifier extends StateNotifier<Map<String, double>> {
  final LocalStorageService _storage;
  final Set<String> _manualKeys = <String>{};

  LyricsOffsetsNotifier(this._storage) : super(_storage.getLyricsOffsets());

  double offsetFor(String? trackKey, {String? fallbackKey}) {
    if (trackKey == null) {
      return fallbackKey == null
          ? 0.0
          : (state[fallbackKey] ?? _storage.getLyricsOffset(fallbackKey));
    }
    if (state.containsKey(trackKey)) return state[trackKey]!;
    if (_storage.hasLyricsOffset(trackKey)) {
      return _storage.getLyricsOffset(trackKey);
    }
    if (fallbackKey != null && fallbackKey != trackKey) {
      if (state.containsKey(fallbackKey)) return state[fallbackKey]!;
      if (_storage.hasLyricsOffset(fallbackKey)) {
        return _storage.getLyricsOffset(fallbackKey);
      }
    }
    return 0.0;
  }

  bool hasManualOverride(String key, {String? fallbackKey}) =>
      _manualKeys.contains(key) ||
      _storage.hasLyricsOffset(key) ||
      (fallbackKey != null &&
          fallbackKey != key &&
          (_manualKeys.contains(fallbackKey) ||
              _storage.hasLyricsOffset(fallbackKey)));

  /// Stores an automatic intro offset only in session state unless the user
  /// already tuned this track manually.
  void setEphemeralAutoOffset(
    String trackKey,
    double seconds, {
    String? fallbackKey,
  }) {
    if (hasManualOverride(trackKey, fallbackKey: fallbackKey)) return;
    final normalized = double.parse(seconds.clamp(-95.0, 95.0).toStringAsFixed(1));
    if (state[trackKey] == normalized) return;
    state = {...state, trackKey: normalized};
  }

  Future<void> saveOffset(
    String trackKey,
    double seconds, {
    String? fallbackKey,
  }) async {
    _manualKeys.add(trackKey);
    if (fallbackKey != null && fallbackKey != trackKey) {
      _manualKeys.add(fallbackKey);
    }
    final normalized = double.parse(seconds.clamp(-95.0, 95.0).toStringAsFixed(1));
    final next = Map<String, double>.from(state);
    if (normalized == 0.0) {
      next.remove(trackKey);
    } else {
      next[trackKey] = normalized;
    }
    state = next;
    await _storage.saveLyricsOffset(trackKey, normalized);
  }
}

final lyricsOffsetsProvider =
    StateNotifierProvider<LyricsOffsetsNotifier, Map<String, double>>((ref) {
      return LyricsOffsetsNotifier(ref.watch(localStorageServiceProvider));
    });

/// Stable identifier used for per-track settings such as preferred lyrics source.
String lyricsTrackIdOf(MediaTrack track) => '${track.source.name}:${track.id}';

class LyricsDefaultSourceNotifier
    extends StateNotifier<LyricsSourcePreference> {
  final LocalStorageService _storage;

  LyricsDefaultSourceNotifier(this._storage)
    : super(LyricsSourcePreference.fromName(_storage.getLyricsDefaultSource()));

  Future<void> select(LyricsSourcePreference source) async {
    if (state == source) return;
    state = source;
    await _storage.saveLyricsDefaultSource(source.name);
  }
}

final lyricsDefaultSourceProvider =
    StateNotifierProvider<LyricsDefaultSourceNotifier, LyricsSourcePreference>((
      ref,
    ) {
      return LyricsDefaultSourceNotifier(
        ref.watch(localStorageServiceProvider),
      );
    });

class TrackLyricsSourcesNotifier
    extends StateNotifier<Map<String, LyricsSourcePreference>> {
  final LocalStorageService _storage;

  TrackLyricsSourcesNotifier(this._storage)
    : super({
        for (final entry in _storage.getLyricsTrackSources().entries)
          entry.key: LyricsSourcePreference.fromName(entry.value),
      });

  Future<void> selectForTrack(
    String trackId,
    LyricsSourcePreference source, {
    required LyricsSourcePreference defaultSource,
  }) async {
    final next = Map<String, LyricsSourcePreference>.from(state);
    final persisted = source == defaultSource ? null : source.name;
    if (persisted == null) {
      next.remove(trackId);
    } else {
      next[trackId] = source;
    }
    state = next;
    await _storage.saveLyricsTrackSource(trackId, persisted);
  }
}

final trackLyricsSourcesProvider =
    StateNotifierProvider<
      TrackLyricsSourcesNotifier,
      Map<String, LyricsSourcePreference>
    >((ref) {
      return TrackLyricsSourcesNotifier(ref.watch(localStorageServiceProvider));
    });
