import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/playlist_downloads_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import '../home_mixes_service.dart';

/// Local favorites + history, used to paint a preview mosaic on mix cards
/// before the mix itself has ever been fetched. Never touches the network.
final _localMixPoolProvider = Provider<List<MediaTrack>>((ref) {
  try {
    final favorites = ref.watch(favoritesProvider);
    final history = ref.watch(historyProvider);
    final seen = <String>{};
    final pool = <MediaTrack>[];
    for (final track in [...favorites, ...history]) {
      if (seen.add('${track.source.name}:${track.id}')) pool.add(track);
    }
    return pool;
  } catch (_) {
    return const [];
  }
});

/// The mixes tab: every recommendation-powered mix lives here instead of on
/// the home screen. Building the tab costs nothing — a mix is only fetched
/// when its card is tapped, saved or downloaded.
class MixesScreen extends ConsumerStatefulWidget {
  final HookTheme theme;

  const MixesScreen({super.key, required this.theme});

  @override
  ConsumerState<MixesScreen> createState() => _MixesScreenState();
}

class _MixesScreenState extends ConsumerState<MixesScreen> {
  String? _loadingMixId;
  String? _savingMixId;
  String? _downloadOwnerId;
  final Map<String, List<MediaTrack>> _loadedMixes = {};
  final Set<String> _savedMixIds = {};

  List<MediaTrack> _tracksFor(HomeMix mix) =>
      _loadedMixes[mix.id] ?? const [];

  Future<List<MediaTrack>> _fetchTracks(HomeMix mix) async {
    List<MediaTrack> tracks;
    try {
      tracks = await ref.read(homeMixTracksProvider(mix).future);
    } catch (_) {
      tracks = const [];
    }
    if (tracks.isNotEmpty && mounted) {
      setState(() => _loadedMixes[mix.id] = tracks);
    }
    return tracks;
  }

  Future<void> _play(HomeMix mix, String title) async {
    if (_loadingMixId != null) return;
    HookHaptics.tap();
    final strings = AppLocalizations.of(context);
    final player = ref.read(audioPlayerServiceProvider);
    if (ref.read(playbackContextProvider) == title) {
      player.togglePlayPause();
      return;
    }
    setState(() => _loadingMixId = mix.id);
    final tracks = await _fetchTracks(mix);
    if (!mounted) return;
    setState(() => _loadingMixId = null);
    if (tracks.isEmpty) {
      _showFailure(strings.mixFailed);
      return;
    }
    await player.startMix(tracks, contextLabel: title);
  }

  Future<void> _showMixTracks(HomeMix mix, String title) async {
    HookHaptics.tap();
    final strings = AppLocalizations.of(context);
    final theme = widget.theme;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _MixTracksSheet(
        title: title,
        detail: _detailFor(strings, mix.id),
        icon: _iconFor(mix.id),
        palette: _paletteFor(mix.id),
        theme: theme,
        initialTracks: _tracksFor(mix),
        loadTracks: ({bool refresh = false}) {
          if (refresh) ref.invalidate(homeMixTracksProvider(mix));
          return _fetchTracks(mix);
        },
        onPlayTrack: (tracks, index) =>
            _playMixTrack(title, tracks, index),
      ),
    );
  }

  Future<void> _playMixTrack(
    String title,
    List<MediaTrack> tracks,
    int index,
  ) async {
    if (index < 0 || index >= tracks.length) return;
    HookHaptics.tap();
    final player = ref.read(audioPlayerServiceProvider);
    final chosen = tracks[index];
    final active = ref.read(playbackContextProvider) == title;
    final current = ref.read(currentTrackProvider);
    if (active &&
        current != null &&
        current.id == chosen.id &&
        current.source == chosen.source) {
      await player.togglePlayPause();
      return;
    }
    if (active) {
      final queue = ref.read(queueProvider);
      var sameQueue = queue.length == tracks.length;
      if (sameQueue) {
        for (var i = 0; i < tracks.length; i++) {
          if (queue[i].id != tracks[i].id ||
              queue[i].source != tracks[i].source) {
            sameQueue = false;
            break;
          }
        }
      }
      if (sameQueue) {
        await player.playAt(index);
        return;
      }
    }
    await player.startMix(tracks, contextLabel: title, startIndex: index);
  }

  Future<void> _saveMix(HomeMix mix, String title) async {
    if (_savingMixId != null || _loadingMixId != null) return;
    HookHaptics.tap();
    final strings = AppLocalizations.of(context);
    var tracks = _tracksFor(mix);
    if (tracks.isEmpty) {
      setState(() => _savingMixId = mix.id);
      tracks = await _fetchTracks(mix);
      if (!mounted) return;
      setState(() => _savingMixId = null);
    }
    if (tracks.isEmpty) {
      _showFailure(strings.mixFailed);
      return;
    }
    try {
      await ref.read(playlistsProvider.notifier).savePlaylist(title, tracks);
      if (!mounted) return;
      HookHaptics.tap();
      setState(() => _savedMixIds.add(mix.id));
      _showNotice(strings.mixSavedToPlaylists);
    } catch (_) {
      if (mounted) _showFailure(strings.mixSaveFailed);
    }
  }

  Future<void> _downloadMix(HomeMix mix) async {
    final strings = AppLocalizations.of(context);
    final downloads = ref.read(playlistDownloadsProvider);
    if (downloads.running && _downloadOwnerId == mix.id) {
      HookHaptics.tap();
      ref.read(playlistDownloadsProvider.notifier).cancel();
      return;
    }
    if (downloads.running || _loadingMixId != null || _savingMixId != null) {
      return;
    }
    HookHaptics.tap();
    var tracks = _tracksFor(mix);
    if (tracks.isEmpty) {
      setState(() => _loadingMixId = mix.id);
      tracks = await _fetchTracks(mix);
      if (!mounted) return;
      setState(() => _loadingMixId = null);
    }
    if (tracks.isEmpty) {
      _showFailure(strings.mixFailed);
      return;
    }
    setState(() => _downloadOwnerId = mix.id);
    ref.read(playlistDownloadsProvider.notifier).downloadAll(tracks);
  }

  /// Rebuilds a single mix: drops its session cache and refetches right away
  /// while the other cards keep their tracks.
  Future<void> _rebuildMix(HomeMix mix) async {
    if (_loadingMixId != null) return;
    HookHaptics.tap();
    final strings = AppLocalizations.of(context);
    ref.read(homeMixesServiceProvider).clearCache();
    ref.invalidate(homeMixTracksProvider(mix));
    setState(() {
      _loadedMixes.remove(mix.id);
      _savedMixIds.remove(mix.id);
      _loadingMixId = mix.id;
    });
    final tracks = await _fetchTracks(mix);
    if (!mounted) return;
    setState(() => _loadingMixId = null);
    if (tracks.isEmpty) _showFailure(strings.mixFailed);
  }

  void _showFailure(String message) {
    final colors = widget.theme.colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: TextStyle(color: colors.textPrimary)),
          backgroundColor: colors.surface,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(
            HookSpace.lg,
            0,
            HookSpace.lg,
            HookSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: HookRadius.smAll,
            side: BorderSide(color: colors.border),
          ),
        ),
      );
  }

  void _showNotice(String message) {
    final colors = widget.theme.colors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: TextStyle(color: colors.background)),
          backgroundColor: colors.textPrimary,
          behavior: SnackBarBehavior.floating,
          margin: const EdgeInsets.fromLTRB(
            HookSpace.lg,
            0,
            HookSpace.lg,
            HookSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: HookRadius.smAll,
            side: BorderSide(color: colors.border),
          ),
        ),
      );
  }

  void _refreshMixes() {
    HookHaptics.tap();
    ref.read(homeMixesServiceProvider).clearCache();
    ref.invalidate(homeMixTracksProvider);
    if (!mounted) return;
    setState(() {
      _loadedMixes.clear();
      _savedMixIds.clear();
      _loadingMixId = null;
    });
  }

  ({int index, int total})? _positionInQueue(
    List<MediaTrack> queue,
    MediaTrack? current,
  ) {
    if (current == null || queue.isEmpty) return null;
    final index = queue.indexWhere(
      (track) => track.id == current.id && track.source == current.source,
    );
    if (index < 0) return null;
    return (index: index + 1, total: queue.length);
  }

  /// Overlapping covers for a card: real tracks once the mix is loaded,
  /// otherwise a deterministic sample of the local favorites/history pool so
  /// the preview is already personal before the first network fetch.
  List<MediaTrack> _thumbsFor(HomeMix mix, List<MediaTrack> localPool) {
    final loaded = _loadedMixes[mix.id];
    if (loaded != null && loaded.isNotEmpty) {
      final withArt = loaded
          .where((track) => track.artworkUrl.isNotEmpty)
          .toList();
      final source = withArt.isNotEmpty ? withArt : loaded;
      return source.take(3).toList(growable: false);
    }
    if (localPool.isEmpty) return const [];
    var start = 0;
    for (final unit in mix.id.codeUnits) {
      start = (start * 31 + unit) % localPool.length;
    }
    final rotated = [...localPool.skip(start), ...localPool.take(start)];
    final withArt = rotated
        .where((track) => track.artworkUrl.isNotEmpty)
        .toList();
    final source = withArt.isNotEmpty ? withArt : rotated;
    return source.take(3).toList(growable: false);
  }

  String? _metaForMix(
    HomeMix mix,
    List<MediaTrack> localPool,
    AppLocalizations strings,
  ) {
    final loaded = _loadedMixes[mix.id];
    final source = (loaded != null && loaded.isNotEmpty) ? loaded : localPool;
    if (source.isEmpty) return null;
    final total = source.fold<Duration>(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    return '${strings.tracksCount(source.length)} · '
        '${_formatTotalDuration(strings, total)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final mixes = HomeMixesService.weeklyMixes();
    final supermix = mixes.first;
    final weekly = mixes.length > 1 ? mixes[1] : null;
    final themed = mixes.skip(2).toList(growable: false);
    final playbackContext = ref.watch(playbackContextProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final busy = _loadingMixId != null || _savingMixId != null;
    final gutter = HookSpace.gutter(context);
    final localPool = ref.watch(_localMixPoolProvider);
    final queue = ref.watch(queueProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    final downloads = ref.watch(playlistDownloadsProvider);

    ref.listen<PlaylistDownloadState>(playlistDownloadsProvider, (
      previous,
      next,
    ) {
      if (previous?.running == true &&
          !next.running &&
          _downloadOwnerId != null) {
        setState(() => _downloadOwnerId = null);
      }
    });

    final weekDate = MaterialLocalizations.of(
      context,
    ).formatShortDate(HomeMixesService.weekStart(DateTime.now()));
    final updatedLabel = strings.mixUpdatedOn(weekDate);

    _MixCardInfo infoFor(HomeMix mix, {String? metaPrefix}) {
      final baseMeta = _metaForMix(mix, localPool, strings);
      final meta = metaPrefix == null
          ? baseMeta
          : (baseMeta == null ? metaPrefix : '$metaPrefix · $baseMeta');
      final active = playbackContext == _titleFor(strings, mix.id);
      String? statusLabel;
      String? currentTitle;
      if (active) {
        final position = _positionInQueue(queue, currentTrack);
        statusLabel = position == null
            ? strings.mixNowPlaying
            : isPlaying
            ? strings.mixPlayingOf(position.index, position.total)
            : strings.mixPausedOf(position.index, position.total);
        currentTitle = currentTrack?.title;
      }
      final downloading = downloads.running && _downloadOwnerId == mix.id;
      return _MixCardInfo(
        thumbs: _thumbsFor(mix, localPool),
        meta: meta,
        active: active,
        statusLabel: statusLabel,
        currentTitle: currentTitle,
        saved: _savedMixIds.contains(mix.id),
        saving: _savingMixId == mix.id,
        downloading: downloading,
        downloadProgress: downloads.progress,
        downloadLabel: downloading
            ? '${strings.downloading} '
                  '${strings.downloadsProgress(downloads.processed, downloads.total)}'
            : null,
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: HookBreakpoints.readingMax,
            ),
            child: RefreshIndicator(
              color: colors.primary,
              backgroundColor: colors.surface,
              onRefresh: () async {
                _refreshMixes();
                await Future<void>.delayed(
                  const Duration(milliseconds: 420),
                );
              },
              child: CustomScrollView(
                key: const ValueKey('mixes-scroll'),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        HookSpace.lg,
                        HookSpace.md,
                        HookSpace.lg,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  strings.mixes,
                                  style: TextStyle(
                                    color: colors.textPrimary,
                                    fontSize: HookType.display,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.7,
                                  ),
                                ),
                                const SizedBox(height: HookSpace.xs),
                                Text(
                                  strings.mixesDetail,
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontSize: HookType.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: HookSpace.sm),
                          IconButton(
                            key: const ValueKey('mixes-refresh-button'),
                            tooltip: strings.mixRefresh,
                            onPressed: _refreshMixes,
                            style: IconButton.styleFrom(
                              backgroundColor: colors.surface.withValues(
                                alpha: 0.72,
                              ),
                              foregroundColor: colors.textPrimary,
                              side: BorderSide(
                                color: colors.border.withValues(alpha: 0.6),
                                width: 0.7,
                              ),
                            ),
                            icon: const Icon(HookIcons.refresh, size: 19),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: gutter),
                      child: _SuperMixCard(
                        id: supermix.id,
                        mix: supermix,
                        title: strings.mixSupermix,
                        palette: _paletteFor(supermix.id),
                        loading: _loadingMixId == supermix.id,
                        enabled: !busy,
                        info: infoFor(supermix),
                        onTap: () => _play(supermix, strings.mixSupermix),
                        onShowTracks: () =>
                            _showMixTracks(supermix, strings.mixSupermix),
                        onSave: () => _saveMix(supermix, strings.mixSupermix),
                        onDownload: () => _downloadMix(supermix),
                        onRebuild: () => _rebuildMix(supermix),
                      ),
                    ),
                  ),
                  if (weekly != null) ...[
                    const SliverToBoxAdapter(
                      child: SizedBox(height: HookSpace.md),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: gutter),
                        child: _MixTile(
                          key: const ValueKey('mix-card-weekly'),
                          id: weekly.id,
                          title: strings.mixWeekly,
                          detail: strings.mixWeeklyDetail,
                          icon: HookIcons.mixWeekly,
                          palette: _paletteFor(weekly.id),
                          featured: true,
                          loading: _loadingMixId == weekly.id,
                          enabled: !busy,
                          info: infoFor(weekly, metaPrefix: updatedLabel),
                          onTap: () => _play(weekly, strings.mixWeekly),
                          onShowTracks: () =>
                              _showMixTracks(weekly, strings.mixWeekly),
                          onSave: () => _saveMix(weekly, strings.mixWeekly),
                          onDownload: () => _downloadMix(weekly),
                          onRebuild: () => _rebuildMix(weekly),
                        ),
                      ),
                    ),
                  ],
                  const SliverToBoxAdapter(
                    child: SizedBox(height: HookSpace.xxl),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      0,
                      gutter,
                      HookSpace.xxl + HookSpace.lg,
                    ),
                    sliver: SliverList.builder(
                      itemCount: themed.length,
                      itemBuilder: (context, index) {
                        final mix = themed[index];
                        final title = _titleFor(strings, mix.id);
                        return Padding(
                          padding: EdgeInsets.only(
                            bottom: index == themed.length - 1
                                ? 0
                                : HookSpace.md,
                          ),
                          child: _MixTile(
                            key: ValueKey('mix-card-${mix.id}'),
                            id: mix.id,
                            title: title,
                            detail: _detailFor(strings, mix.id),
                            icon: _iconFor(mix.id),
                            palette: _paletteFor(mix.id),
                            loading: _loadingMixId == mix.id,
                            enabled: !busy,
                            info: infoFor(mix),
                            onTap: () => _play(mix, title),
                            onShowTracks: () => _showMixTracks(mix, title),
                            onSave: () => _saveMix(mix, title),
                            onDownload: () => _downloadMix(mix),
                            onRebuild: () => _rebuildMix(mix),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _titleFor(AppLocalizations strings, String id) => switch (id) {
  'supermix' => strings.mixSupermix,
  'weekly' => strings.mixWeekly,
  'throwback' => strings.mixThrowback,
  'energy' => strings.mixEnergy,
  'night' => strings.mixNight,
  'chill' => strings.mixChill,
  _ => id,
};

String _detailFor(AppLocalizations strings, String id) => switch (id) {
  'supermix' => strings.mixSupermixDetail,
  'weekly' => strings.mixWeeklyDetail,
  'throwback' => strings.mixThrowbackDetail,
  'energy' => strings.mixEnergyDetail,
  'night' => strings.mixNightDetail,
  'chill' => strings.mixChillDetail,
  _ => '',
};

IconData _iconFor(String id) => switch (id) {
  'supermix' => HookIcons.mixSupermix,
  'weekly' => HookIcons.mixWeekly,
  'throwback' => HookIcons.mixThrowback,
  'energy' => HookIcons.mixEnergy,
  'night' => HookIcons.mixNight,
  'chill' => HookIcons.mixChill,
  _ => HookIcons.mixes,
};

/// Curated duotone palettes: rich enough for white type in any theme, so the
/// cards read as cover art instead of inheriting a low-contrast tint.
({Color start, Color end}) _paletteFor(String id) => switch (id) {
  'supermix' => (start: const Color(0xFF6D28D9), end: const Color(0xFFDB2777)),
  'weekly' => (start: const Color(0xFF4338CA), end: const Color(0xFF0EA5E9)),
  'throwback' => (start: const Color(0xFFEA580C), end: const Color(0xFF9D174D)),
  'energy' => (start: const Color(0xFFDC2626), end: const Color(0xFF7C3AED)),
  'night' => (start: const Color(0xFF312E81), end: const Color(0xFF0E7490)),
  'chill' => (start: const Color(0xFF4D7C0F), end: const Color(0xFF0F766E)),
  _ => (start: const Color(0xFF334155), end: const Color(0xFF0F172A)),
};

const _inkOnCard = Color(0xFF141419);

/// Snapshot of everything one mix card renders: preview mosaic, library
/// stats, live playback status and download/save flags.
class _MixCardInfo {
  const _MixCardInfo({
    required this.thumbs,
    required this.meta,
    required this.active,
    required this.statusLabel,
    required this.currentTitle,
    required this.saved,
    required this.saving,
    required this.downloading,
    required this.downloadProgress,
    required this.downloadLabel,
  });

  final List<MediaTrack> thumbs;
  final String? meta;
  final bool active;
  final String? statusLabel;
  final String? currentTitle;
  final bool saved;
  final bool saving;
  final bool downloading;
  final double? downloadProgress;
  final String? downloadLabel;
}

String _formatTotalDuration(AppLocalizations strings, Duration total) {
  final minutes = total.inMinutes;
  if (minutes >= 60) {
    return strings.durationHoursMinutes(minutes ~/ 60, minutes % 60);
  }
  final shown = minutes > 0 ? minutes : (total > Duration.zero ? 1 : 0);
  return strings.durationMinutes(shown);
}

class _SuperMixCard extends StatelessWidget {
  const _SuperMixCard({
    required this.id,
    required this.mix,
    required this.title,
    required this.palette,
    required this.loading,
    required this.enabled,
    required this.info,
    required this.onTap,
    required this.onShowTracks,
    required this.onSave,
    required this.onDownload,
    required this.onRebuild,
  });

  final String id;
  final HomeMix mix;
  final String title;
  final ({Color start, Color end}) palette;
  final bool loading;
  final bool enabled;
  final _MixCardInfo info;
  final VoidCallback onTap;
  final VoidCallback onShowTracks;
  final VoidCallback onSave;
  final VoidCallback onDownload;
  final VoidCallback onRebuild;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final statusLabel = loading
        ? strings.mixLoading
        : info.statusLabel ?? strings.mixPlay;
    final saveBusy = loading || info.saving;

    return HookTapScale(
      scaleDown: 0.98,
      child: ClipRRect(
        borderRadius: HookRadius.xlAll,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: HookRadius.xlAll,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.start, palette.end],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.12),
                width: 0.8,
              ),
            ),
            child: InkWell(
              key: const ValueKey('mix-card-supermix'),
              borderRadius: HookRadius.xlAll,
              onTap: enabled && !loading ? onTap : null,
              child: Stack(
                children: [
                  Positioned(
                    right: -44,
                    top: -48,
                    child: IgnorePointer(
                      child: Container(
                        width: 180,
                        height: 180,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.22),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    right: -10,
                    bottom: -26,
                    child: IgnorePointer(
                      child: Icon(
                        HookIcons.mixSupermix,
                        size: 172,
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(HookSpace.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            _MixMosaic(
                              tracks: info.thumbs,
                              icon: HookIcons.mixSupermix,
                              size: 46,
                              featured: true,
                            ),
                            const Spacer(),
                            _MixActionButton(
                              key: ValueKey('mix-preview-$id'),
                              icon: HookIcons.queue,
                              tooltip: strings.mixTracksTooltip,
                              onTap: onShowTracks,
                              size: 34,
                            ),
                            const SizedBox(width: HookSpace.sm),
                            _MixActionButton(
                              key: ValueKey('mix-save-$id'),
                              icon: info.saved
                                  ? HookIcons.playlistCheck
                                  : HookIcons.playlistAdd,
                              tooltip: info.saved
                                  ? strings.mixSaved
                                  : strings.mixSaveToPlaylists,
                              onTap: saveBusy ? null : onSave,
                              busy: info.saving,
                              size: 34,
                            ),
                            const SizedBox(width: HookSpace.sm),
                            _MixActionButton(
                              key: ValueKey('mix-download-$id'),
                              icon: info.downloading
                                  ? HookIcons.close
                                  : HookIcons.download,
                              tooltip: info.downloading
                                  ? strings.cancel
                                  : strings.mixDownload,
                              onTap: info.downloading
                                  ? onDownload
                                  : (loading ? null : onDownload),
                              progress: info.downloading
                                  ? info.downloadProgress
                                  : null,
                              size: 34,
                            ),
                            const SizedBox(width: HookSpace.sm),
                            _MixActionButton(
                              key: ValueKey('mix-rebuild-$id'),
                              icon: HookIcons.refresh,
                              tooltip: strings.mixRebuild,
                              onTap: enabled ? onRebuild : null,
                              size: 34,
                            ),
                          ],
                        ),
                        const SizedBox(height: HookSpace.lg),
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: HookType.title + 4,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: HookSpace.xs),
                        Text(
                          _detailFor(strings, mix.id),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.84),
                            fontSize: HookType.body,
                            height: 1.35,
                          ),
                        ),
                        if (info.downloadLabel != null) ...[
                          const SizedBox(height: HookSpace.sm),
                          Text(
                            info.downloadLabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: HookType.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ] else if (info.meta != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            info.meta!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.74),
                              fontSize: HookType.label,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        if (!loading && info.currentTitle != null) ...[
                          const SizedBox(height: HookSpace.sm),
                          Row(
                            children: [
                              Icon(
                                HookIcons.waveform,
                                size: 14,
                                color: Colors.white.withValues(alpha: 0.92),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  info.currentTitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.92),
                                    fontSize: HookType.bodySmall,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: HookSpace.lg),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: HookSpace.lg,
                            vertical: HookSpace.sm + 2,
                          ),
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            borderRadius: HookRadius.pillAll,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (loading)
                                const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: _inkOnCard,
                                  ),
                                )
                              else
                                Icon(
                                  info.active
                                      ? HookIcons.waveform
                                      : HookIcons.play,
                                  size: 16,
                                  color: _inkOnCard,
                                ),
                              const SizedBox(width: HookSpace.sm),
                              Flexible(
                                child: Text(
                                  statusLabel,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: _inkOnCard,
                                    fontSize: HookType.bodySmall,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (info.downloadLabel != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: info.downloadProgress ?? 0,
                        minHeight: 3,
                        color: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.16),
                      ),
                    )
                  else if (info.active && !loading)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _MixPlaybackProgress(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MixTile extends StatelessWidget {
  const _MixTile({
    super.key,
    required this.id,
    required this.title,
    required this.detail,
    required this.icon,
    required this.palette,
    required this.loading,
    required this.enabled,
    required this.info,
    required this.onTap,
    required this.onShowTracks,
    required this.onSave,
    required this.onDownload,
    required this.onRebuild,
    this.featured = false,
  });

  final String id;
  final String title;
  final String detail;
  final IconData icon;
  final ({Color start, Color end}) palette;
  final bool loading;
  final bool enabled;
  final _MixCardInfo info;
  final VoidCallback onTap;
  final VoidCallback onShowTracks;
  final VoidCallback onSave;
  final VoidCallback onDownload;
  final VoidCallback onRebuild;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final chipSize = featured ? 46.0 : 44.0;
    final subtitle = loading
        ? strings.mixLoading
        : info.statusLabel ?? detail;
    final activeSubtitle = !loading && info.statusLabel != null;
    final playTooltip = loading
        ? strings.mixLoading
        : info.active
        ? info.statusLabel ?? strings.mixNowPlaying
        : strings.mixPlay;
    final footerText = info.downloadLabel ?? info.meta;

    return HookTapScale(
      scaleDown: 0.98,
      child: ClipRRect(
        borderRadius: HookRadius.lgAll,
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              borderRadius: HookRadius.lgAll,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [palette.start, palette.end],
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.1),
                width: 0.8,
              ),
            ),
            child: InkWell(
              borderRadius: HookRadius.lgAll,
              onTap: enabled && !loading ? onTap : null,
              child: Stack(
                children: [
                  Positioned(
                    right: -12,
                    top: -16,
                    child: IgnorePointer(
                      child: Icon(
                        icon,
                        size: 108,
                        color: Colors.white.withValues(alpha: 0.11),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      HookSpace.lg,
                      featured ? HookSpace.lg + 2 : HookSpace.lg,
                      HookSpace.lg,
                      HookSpace.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            _MixMosaic(
                              tracks: info.thumbs,
                              icon: icon,
                              size: chipSize,
                              featured: featured,
                            ),
                            const SizedBox(width: HookSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: featured
                                          ? HookType.title - 2
                                          : HookType.heading,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.3,
                                    ),
                                  ),
                                  const SizedBox(height: HookSpace.hair),
                                  Text(
                                    subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: activeSubtitle
                                          ? Colors.white
                                          : Colors.white.withValues(
                                              alpha: 0.82,
                                            ),
                                      fontSize: HookType.bodySmall,
                                      fontWeight: activeSubtitle
                                          ? FontWeight.w600
                                          : null,
                                      height: 1.3,
                                    ),
                                  ),
                                  if (!loading && info.currentTitle != null) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      info.currentTitle!,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white.withValues(
                                          alpha: 0.72,
                                        ),
                                        fontSize: HookType.label,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            const SizedBox(width: HookSpace.sm),
                            Tooltip(
                              message: playTooltip,
                              child: SizedBox(
                                width: 40,
                                height: 40,
                                child: loading
                                    ? const Center(
                                        child: SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2.2,
                                            color: Colors.white,
                                          ),
                                        ),
                                      )
                                    : Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: info.active
                                              ? Colors.white.withValues(
                                                  alpha: 0.94,
                                                )
                                              : Colors.white.withValues(
                                                  alpha: 0.18,
                                                ),
                                          shape: BoxShape.circle,
                                          border: info.active
                                              ? null
                                              : Border.all(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.3),
                                                  width: 0.8,
                                                ),
                                        ),
                                        child: Icon(
                                          info.active
                                              ? HookIcons.waveform
                                              : HookIcons.play,
                                          size: 18,
                                          color: info.active
                                              ? _inkOnCard
                                              : Colors.white,
                                        ),
                                      ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                footerText ?? '',
                                maxLines: featured ? 2 : 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.72),
                                  fontSize: HookType.caption,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: HookSpace.xs),
                            _MixActionButton(
                              key: ValueKey('mix-preview-$id'),
                              icon: HookIcons.queue,
                              tooltip: strings.mixTracksTooltip,
                              onTap: loading ? null : onShowTracks,
                              size: 30,
                            ),
                            const SizedBox(width: 6),
                            _MixActionButton(
                              key: ValueKey('mix-save-$id'),
                              icon: info.saved
                                  ? HookIcons.playlistCheck
                                  : HookIcons.playlistAdd,
                              tooltip: info.saved
                                  ? strings.mixSaved
                                  : strings.mixSaveToPlaylists,
                              onTap: loading || info.saving ? null : onSave,
                              busy: info.saving,
                              size: 30,
                            ),
                            const SizedBox(width: 6),
                            _MixActionButton(
                              key: ValueKey('mix-download-$id'),
                              icon: info.downloading
                                  ? HookIcons.close
                                  : HookIcons.download,
                              tooltip: info.downloading
                                  ? strings.cancel
                                  : strings.mixDownload,
                              onTap: info.downloading
                                  ? onDownload
                                  : (loading ? null : onDownload),
                              progress: info.downloading
                                  ? info.downloadProgress
                                  : null,
                              size: 30,
                            ),
                            const SizedBox(width: 6),
                            _MixActionButton(
                              key: ValueKey('mix-rebuild-$id'),
                              icon: HookIcons.refresh,
                              tooltip: strings.mixRebuild,
                              onTap: enabled ? onRebuild : null,
                              size: 30,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (info.downloadLabel != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: info.downloadProgress ?? 0,
                        minHeight: 3,
                        color: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.16),
                      ),
                    )
                  else if (info.active && !loading)
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _MixPlaybackProgress(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Up to three overlapping covers: loaded mix tracks when known, otherwise a
/// sample from the local favorites/history pool. Falls back to the mix glyph.
class _MixMosaic extends StatelessWidget {
  const _MixMosaic({
    required this.tracks,
    required this.icon,
    required this.size,
    this.featured = false,
  });

  final List<MediaTrack> tracks;
  final IconData icon;
  final double size;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final visible = tracks.take(3).toList(growable: false);
    if (visible.isEmpty) {
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.18),
          shape: BoxShape.circle,
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.26),
            width: 0.8,
          ),
        ),
        child: Icon(icon, size: featured ? 23 : 21, color: Colors.white),
      );
    }
    const overlap = 14.0;
    final width = size + overlap * (visible.length - 1);
    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var i = visible.length - 1; i >= 0; i--)
            Positioned(
              left: i * overlap,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.38),
                    width: 1,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.24),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(11),
                  child: TrackArtwork(
                    url: visible[i].artworkUrl,
                    artist: visible[i].artist,
                    title: visible[i].title,
                    duration: visible[i].duration,
                    size: size,
                    borderRadius: BorderRadius.circular(11),
                    placeholderColor: Colors.white.withValues(alpha: 0.22),
                    iconColor: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MixActionButton extends StatelessWidget {
  const _MixActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.busy = false,
    this.progress,
    this.size = 34,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool busy;
  final double? progress;
  final double size;

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (busy || progress != null) {
      content = SizedBox(
        width: size * 0.52,
        height: size * 0.52,
        child: CircularProgressIndicator(
          value: progress != null && progress! > 0 ? progress : null,
          strokeWidth: 2,
          color: Colors.white,
          backgroundColor: Colors.white.withValues(alpha: 0.25),
        ),
      );
    } else {
      content = Icon(icon, size: size * 0.54, color: Colors.white);
    }
    return Tooltip(
      message: tooltip,
      child: HookTapScale(
        scaleDown: 0.9,
        child: Material(
          color: Colors.white.withValues(alpha: 0.16),
          shape: CircleBorder(
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.24),
              width: 0.8,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(child: content),
            ),
          ),
        ),
      ),
    );
  }
}

/// Thin played-progress line pinned to the bottom of the active mix card.
class _MixPlaybackProgress extends ConsumerWidget {
  const _MixPlaybackProgress();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionStreamProvider).valueOrNull;
    final duration = ref.watch(durationStreamProvider).valueOrNull;
    final total = duration?.inMilliseconds ?? 0;
    final value = total > 0 && position != null
        ? (position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    return LinearProgressIndicator(
      value: value,
      minHeight: 3,
      color: Colors.white,
      backgroundColor: Colors.white.withValues(alpha: 0.18),
    );
  }
}

String _formatTrackDuration(Duration duration) {
  if (duration <= Duration.zero) return '';
  final minutes = duration.inMinutes;
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// Bottom sheet with the tracks a mix picked: opens instantly with whatever is
/// already loaded and fetches the mix on demand otherwise. Tapping a row plays
/// the mix starting from that track.
class _MixTracksSheet extends ConsumerStatefulWidget {
  const _MixTracksSheet({
    required this.title,
    required this.detail,
    required this.icon,
    required this.palette,
    required this.theme,
    required this.initialTracks,
    required this.loadTracks,
    required this.onPlayTrack,
  });

  final String title;
  final String detail;
  final IconData icon;
  final ({Color start, Color end}) palette;
  final HookTheme theme;
  final List<MediaTrack> initialTracks;
  final Future<List<MediaTrack>> Function({bool refresh}) loadTracks;
  final Future<void> Function(List<MediaTrack> tracks, int index) onPlayTrack;

  @override
  ConsumerState<_MixTracksSheet> createState() => _MixTracksSheetState();
}

class _MixTracksSheetState extends ConsumerState<_MixTracksSheet> {
  late List<MediaTrack> _tracks;
  late bool _loading;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _tracks = widget.initialTracks;
    _loading = _tracks.isEmpty;
    if (_tracks.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetch());
    }
  }

  Future<void> _fetch({bool refresh = false}) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    final tracks = await widget.loadTracks(refresh: refresh);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _tracks = tracks;
      _failed = tracks.isEmpty;
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = widget.theme.colors;
    final screenHeight = MediaQuery.sizeOf(context).height;
    final currentTrack = ref.watch(currentTrackProvider);
    final active = ref.watch(playbackContextProvider) == widget.title;
    final total = _tracks.fold<Duration>(
      Duration.zero,
      (sum, track) => sum + track.duration,
    );
    final meta = _tracks.isEmpty
        ? null
        : '${strings.tracksCount(_tracks.length)} · '
              '${_formatTotalDuration(strings, total)}';

    return Container(
      key: const ValueKey('mix-tracks-sheet'),
      constraints: BoxConstraints(maxHeight: screenHeight * 0.82),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(HookRadius.xl),
        ),
        border: Border.all(
          color: colors.border.withValues(alpha: 0.6),
          width: 0.7,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: HookSpace.md, bottom: HookSpace.xs),
            child: Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colors.textSecondary.withValues(alpha: 0.35),
                borderRadius: HookRadius.pillAll,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              HookSpace.xl,
              HookSpace.md,
              HookSpace.lg,
              HookSpace.md,
            ),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: HookRadius.mdAll,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [widget.palette.start, widget.palette.end],
                    ),
                  ),
                  child: Icon(widget.icon, color: Colors.white, size: 26),
                ),
                const SizedBox(width: HookSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: HookType.title - 2,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: HookType.bodySmall,
                        ),
                      ),
                      if (meta != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary.withValues(alpha: 0.85),
                            fontSize: HookType.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_tracks.isNotEmpty && !_loading) ...[
                  const SizedBox(width: HookSpace.sm),
                  Tooltip(
                    message: strings.mixPlay,
                    child: HookTapScale(
                      scaleDown: 0.92,
                      child: Material(
                        color: colors.primary,
                        shape: const CircleBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: const ValueKey('mix-tracks-play-all'),
                          onTap: () => widget.onPlayTrack(_tracks, 0),
                          child: SizedBox(
                            width: 42,
                            height: 42,
                            child: Icon(
                              active ? HookIcons.waveform : HookIcons.play,
                              size: 20,
                              color: colors.background,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          Divider(
            height: 1,
            thickness: 0.7,
            color: colors.border.withValues(alpha: 0.5),
          ),
          Flexible(
            child: _buildBody(
              context: context,
              strings: strings,
              currentTrack: currentTrack,
              active: active,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required AppLocalizations strings,
    required MediaTrack? currentTrack,
    required bool active,
  }) {
    final colors = widget.theme.colors;
    if (_loading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: HookSpace.huge),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: HookSpace.md),
            Text(
              strings.mixLoading,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.bodySmall,
              ),
            ),
          ],
        ),
      );
    }
    if (_failed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          HookSpace.xl,
          HookSpace.xxl,
          HookSpace.xl,
          HookSpace.xxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HookIcons.mixes,
              size: 32,
              color: colors.textSecondary.withValues(alpha: 0.7),
            ),
            const SizedBox(height: HookSpace.md),
            Text(
              strings.mixFailed,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.bodySmall,
              ),
            ),
            const SizedBox(height: HookSpace.sm),
            TextButton.icon(
              key: const ValueKey('mix-tracks-retry'),
              onPressed: () => _fetch(refresh: true),
              icon: const Icon(HookIcons.refresh, size: 16),
              label: Text(strings.retry),
            ),
          ],
        ),
      );
    }
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.only(top: HookSpace.xs, bottom: HookSpace.lg + bottomInset),
      itemCount: _tracks.length,
      itemBuilder: (context, index) {
        final track = _tracks[index];
        final isCurrent =
            active &&
            currentTrack != null &&
            currentTrack.id == track.id &&
            currentTrack.source == track.source;
        return _MixTrackRow(
          index: index,
          track: track,
          isCurrent: isCurrent,
          colors: colors,
          onTap: () => widget.onPlayTrack(_tracks, index),
        );
      },
    );
  }
}

class _MixTrackRow extends StatelessWidget {
  const _MixTrackRow({
    required this.index,
    required this.track,
    required this.isCurrent,
    required this.colors,
    required this.onTap,
  });

  final int index;
  final MediaTrack track;
  final bool isCurrent;
  final HookColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = _formatTrackDuration(track.duration);
    return InkWell(
      key: ValueKey('mix-track-$index'),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HookSpace.xl,
          vertical: HookSpace.sm,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: Center(
                child: isCurrent
                    ? Icon(HookIcons.waveform, size: 16, color: colors.primary)
                    : Text(
                        '${index + 1}',
                        style: TextStyle(
                          color: colors.textSecondary.withValues(alpha: 0.7),
                          fontSize: HookType.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: HookSpace.sm),
            TrackArtwork(
              url: track.artworkUrl,
              artist: track.artist,
              title: track.title,
              duration: track.duration,
              size: 46,
              borderRadius: BorderRadius.circular(10),
              placeholderColor: colors.surfaceGlass,
              iconColor: colors.textSecondary,
            ),
            const SizedBox(width: HookSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent ? colors.primary : colors.textPrimary,
                      fontSize: HookType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: HookType.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            if (duration.isNotEmpty) ...[
              const SizedBox(width: HookSpace.sm),
              Text(
                duration,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: HookType.label,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
