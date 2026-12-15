import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extractor/models/media_track.dart';
import 'track_downloads_provider.dart';

class PlaylistDownloadState {
  const PlaylistDownloadState({
    this.total = 0,
    this.done = 0,
    this.failed = 0,
    this.running = false,
    this.cancelled = false,
  });

  final int total;
  final int done;
  final int failed;
  final bool running;

  /// True after [PlaylistDownloadsNotifier.cancel] stopped a batch early.
  final bool cancelled;

  int get processed => done + failed;

  int get remaining => (total - processed).clamp(0, total);

  /// 0..1, or null when idle.
  double? get progress =>
      total == 0 || !running ? null : (done + failed) / total;

  PlaylistDownloadState copyWith({
    int? total,
    int? done,
    int? failed,
    bool? running,
    bool? cancelled,
  }) {
    return PlaylistDownloadState(
      total: total ?? this.total,
      done: done ?? this.done,
      failed: failed ?? this.failed,
      running: running ?? this.running,
      cancelled: cancelled ?? this.cancelled,
    );
  }
}

/// Downloads a whole playlist track by track, reusing the per-track
/// download pipeline (candidates chain, cache, progress). One playlist at
/// a time; per-track states stay visible in the usual download rows.
class PlaylistDownloadsNotifier extends StateNotifier<PlaylistDownloadState> {
  PlaylistDownloadsNotifier(this._ref) : super(const PlaylistDownloadState());

  final Ref _ref;
  int _generation = 0;

  Future<void> downloadAll(List<MediaTrack> tracks) async {
    if (state.running || tracks.isEmpty) return;
    final generation = ++_generation;
    state = PlaylistDownloadState(total: tracks.length, running: true);
    final downloads = _ref.read(trackDownloadsProvider.notifier);
    var done = 0;
    var failed = 0;
    for (final track in tracks) {
      if (generation != _generation) return;
      var ok = false;
      try {
        ok = await downloads.download(track);
      } catch (_) {
        ok = false;
      }
      if (generation != _generation) return;
      if (ok) {
        done++;
      } else {
        failed++;
      }
      state = state.copyWith(done: done, failed: failed);
    }
    if (generation != _generation) return;
    state = state.copyWith(running: false);
  }

  void cancel() {
    if (!state.running) {
      state = const PlaylistDownloadState();
      return;
    }
    _generation++;
    state = state.copyWith(running: false, cancelled: true);
  }

  /// Clears a finished or cancelled batch so the button returns to idle.
  void reset() {
    if (state.running) return;
    _generation++;
    state = const PlaylistDownloadState();
  }
}

final playlistDownloadsProvider =
    StateNotifierProvider<PlaylistDownloadsNotifier, PlaylistDownloadState>(
        (ref) {
  return PlaylistDownloadsNotifier(ref);
});
