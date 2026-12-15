import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../data/audio_player_service.dart';
import 'player_state_provider.dart';

/// Lifecycle of one track's offline copy, kept in the audio cache.
enum TrackDownloadStatus { notDownloaded, downloading, downloaded, failed }

class TrackDownloadState {
  final TrackDownloadStatus status;

  /// 0..1 while [TrackDownloadStatus.downloading].
  final double progress;

  /// Bitrate reported by the source for the chosen stream, when known.
  final int? bitrateKbps;

  /// Human-readable identity carried along so global status announcements
  /// (and retry actions) do not need to look the track up elsewhere.
  final String? title;
  final MediaTrack? track;

  const TrackDownloadState({
    this.status = TrackDownloadStatus.notDownloaded,
    this.progress = 0,
    this.bitrateKbps,
    this.title,
    this.track,
  });
}

/// Tracks offline downloads across all screens: the track sheet, the player
/// header and the row badges all watch the same map, keyed per track.
class TrackDownloadsNotifier
    extends StateNotifier<Map<String, TrackDownloadState>> {
  TrackDownloadsNotifier({
    required this.downloadTrackFn,
    required this.cacheChecker,
    required this.cacheRemover,
  }) : super(const {});

  final Future<File?> Function(
    MediaTrack track, {
    void Function(double progress)? onProgress,
    void Function(int? bitrateKbps)? onResolved,
  })
  downloadTrackFn;
  final Future<bool> Function(String cacheKey) cacheChecker;
  final Future<void> Function(String cacheKey) cacheRemover;

  /// Same cache-key convention as [AudioPlayerService] itself.
  static String keyOf(MediaTrack track) =>
      '${track.source.name}_${track.id}';

  final Map<String, int> _generations = {};

  void _patch(String key, TrackDownloadState next) {
    if (!mounted) return;
    state = {...state, key: next};
  }

  /// Syncs the badge with what is actually on disk; a download in flight is
  /// never overwritten by a stale disk check.
  Future<void> refresh(MediaTrack track) async {
    final key = keyOf(track);
    if (state[key]?.status == TrackDownloadStatus.downloading) return;
    try {
      final cached = await cacheChecker(key);
      final current = state[key];
      if (current?.status == TrackDownloadStatus.downloading) return;
      _patch(
        key,
        TrackDownloadState(
          status: cached
              ? TrackDownloadStatus.downloaded
              : TrackDownloadStatus.notDownloaded,
          progress: cached ? 1 : 0,
          bitrateKbps: current?.bitrateKbps,
          title: track.title,
          track: track,
        ),
      );
    } catch (_) {
      // An unknown disk state must not flip the visible badge to "failed".
    }
  }

  /// Runs (or reuses) the offline copy for [track]. Completes with `true`
  /// only when the audio really landed in the cache — the playlist batch
  /// relies on this to tell saved tracks from failed ones.
  Future<bool> download(MediaTrack track) async {
    final key = keyOf(track);
    if (track.source == TrackSource.local) {
      _patch(
        key,
        TrackDownloadState(
          status: TrackDownloadStatus.downloaded,
          progress: 1,
          title: track.title,
          track: track,
        ),
      );
      return true;
    }
    if (state[key]?.status == TrackDownloadStatus.downloading) return false;
    final generation = (_generations[key] ?? 0) + 1;
    _generations[key] = generation;
    final bitrateBefore = state[key]?.bitrateKbps;
    // Announce the download before touching the disk so badges and snackbars
    // react on the same frame as the tap.
    _patch(
      key,
      TrackDownloadState(
        status: TrackDownloadStatus.downloading,
        title: track.title,
        track: track,
        bitrateKbps: bitrateBefore,
      ),
    );
    var cached = false;
    try {
      cached = await cacheChecker(key);
    } catch (_) {
      // The disk check is only a shortcut; the pipeline re-checks on its own.
    }
    if ((_generations[key] ?? 0) != generation) return false;
    if (cached) {
      _patch(
        key,
        TrackDownloadState(
          status: TrackDownloadStatus.downloaded,
          progress: 1,
          bitrateKbps: bitrateBefore,
          title: track.title,
          track: track,
        ),
      );
      return true;
    }
    var bitrate = bitrateBefore;
    try {
      final file = await downloadTrackFn(
        track,
        onProgress: (progress) {
          if ((_generations[key] ?? 0) != generation) return;
          _patch(
            key,
            TrackDownloadState(
              status: TrackDownloadStatus.downloading,
              progress: progress,
              bitrateKbps: bitrate,
              title: track.title,
              track: track,
            ),
          );
        },
        onResolved: (bitrateKbps) => bitrate = bitrateKbps,
      );
      if ((_generations[key] ?? 0) != generation) return false;
      final ok = file != null;
      _patch(
        key,
        TrackDownloadState(
          status: ok
              ? TrackDownloadStatus.downloaded
              : TrackDownloadStatus.failed,
          progress: ok ? 1 : 0,
          bitrateKbps: bitrate,
          title: track.title,
          track: track,
        ),
      );
      return ok;
    } catch (_) {
      if ((_generations[key] ?? 0) != generation) return false;
      _patch(
        key,
        TrackDownloadState(
          status: TrackDownloadStatus.failed,
          bitrateKbps: bitrate,
          title: track.title,
          track: track,
        ),
      );
      return false;
    }
  }

  Future<void> remove(MediaTrack track) async {
    final key = keyOf(track);
    if (state[key]?.status == TrackDownloadStatus.downloading) return;
    _generations[key] = (_generations[key] ?? 0) + 1;
    try {
      await cacheRemover(key);
    } catch (_) {
      // The badge follows the intent; a stubborn file is handled by cache UI.
    }
    _patch(
      key,
      TrackDownloadState(
        status: TrackDownloadStatus.notDownloaded,
        title: track.title,
        track: track,
      ),
    );
  }
}

final trackDownloadsProvider =
    StateNotifierProvider<TrackDownloadsNotifier, Map<String, TrackDownloadState>>(
        (ref) {
  final service = ref.watch(audioPlayerServiceProvider);
  final cache = ref.watch(audioCacheManagerProvider);
  return TrackDownloadsNotifier(
    downloadTrackFn: service.downloadTrack,
    cacheChecker: cache.isTrackCached,
    cacheRemover: cache.removeCachedTrack,
  );
});
