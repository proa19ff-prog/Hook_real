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

  List<MediaTrack> _tracksFor(HomeMix mix) => _loadedMixes[mix.id] ?? const [];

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
      showDragHandle: false, // The sheet draws its handle inside the surface.
      backgroundColor: Colors.transparent,
      builder: (_) => _MixTracksSheet(
        title: title,
        detail: mix.id == 'weekly'
            ? strings.mixUpdatedOn(
                MaterialLocalizations.of(
                  context,
                ).formatShortDate(HomeMixesService.weekStart(DateTime.now())),
              )
            : _detailFor(strings, mix.id),
        icon: _iconFor(mix.id),
        palette: _paletteFor(mix.id),
        theme: theme,
        initialTracks: _tracksFor(mix),
        loadTracks: ({bool refresh = false}) {
          if (refresh) ref.invalidate(homeMixTracksProvider(mix));
          return _fetchTracks(mix);
        },
        onPlayTrack: (tracks, index) => _playMixTrack(title, tracks, index),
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
    setState(() => _savingMixId = mix.id);
    try {
      var tracks = _tracksFor(mix);
      if (tracks.isEmpty) {
        tracks = await _fetchTracks(mix);
        if (!mounted) return;
      }
      if (tracks.isEmpty) {
        _showFailure(strings.mixFailed);
        return;
      }
      await ref.read(playlistsProvider.notifier).savePlaylist(title, tracks);
      if (!mounted) return;
      HookHaptics.tap();
      setState(() => _savedMixIds.add(mix.id));
      _showNotice(strings.mixSavedToPlaylists);
    } catch (_) {
      if (mounted) _showFailure(strings.mixSaveFailed);
    } finally {
      if (mounted) setState(() => _savingMixId = null);
    }
  }

  Future<void> _downloadMix(HomeMix mix, {required bool cancel}) async {
    final strings = AppLocalizations.of(context);
    final downloads = ref.read(playlistDownloadsProvider);
    if (cancel) {
      // The batch may have finished while the popup was open.
      if (!downloads.running || _downloadOwnerId != mix.id) return;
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

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final mixes = HomeMixesService.weeklyMixes();
    final playbackContext = ref.watch(playbackContextProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final busy = _loadingMixId != null || _savingMixId != null;
    final gutter = HookSpace.gutter(context);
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

    Widget mixCard(HomeMix mix) {
      final id = mix.id;
      final title = _titleFor(strings, id);
      final active = playbackContext == title;
      final downloading = downloads.running && _downloadOwnerId == id;
      final tracks = _tracksFor(mix);
      final position = active ? _positionInQueue(queue, currentTrack) : null;
      final status = position == null
          ? null
          : isPlaying
          ? strings.mixPlayingOf(position.index, position.total)
          : strings.mixPausedOf(position.index, position.total);

      return _MixCard(
        id: id,
        colors: colors,
        title: title,
        detail: _detailFor(strings, id),
        artwork: tracks.where((t) => t.artworkUrl.isNotEmpty).firstOrNull,
        trackCount: tracks.length,
        loading: _loadingMixId == id,
        playing: active && isPlaying,
        active: active,
        currentTitle: active ? currentTrack?.title : null,
        status: status,
        downloadLabel: downloading
            ? '${strings.downloading} ${strings.downloadsProgress(downloads.processed, downloads.total)}'
            : null,
        downloadProgress: downloading ? downloads.progress : null,
        onPlay: busy ? null : () => _play(mix, title),
        onShowTracks: () => _showMixTracks(mix, title),
        menu: _MixMenu(
          id: id,
          colors: colors,
          saved: _savedMixIds.contains(id),
          saving: _savingMixId == id,
          downloading: downloading,
          onSave: busy ? null : () => _saveMix(mix, title),
          onDownload: downloading || (!busy && !downloads.running)
              ? () => _downloadMix(mix, cancel: downloading)
              : null,
          onRebuild: busy ? null : () => _rebuildMix(mix),
        ),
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
                await Future<void>.delayed(const Duration(milliseconds: 420));
              },
              child: ListView(
                key: const ValueKey('mixes-scroll'),
                physics: const AlwaysScrollableScrollPhysics(
                  parent: BouncingScrollPhysics(),
                ),
                padding: EdgeInsetsDirectional.fromSTEB(
                  gutter,
                  HookSpace.lg,
                  gutter,
                  HookSpace.huge,
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          strings.mixes,
                          style: Theme.of(context).textTheme.displaySmall,
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('mixes-refresh-button'),
                        tooltip: strings.mixRefresh,
                        onPressed: _refreshMixes,
                        icon: Icon(
                          HookIcons.refresh,
                          size: 20,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: HookSpace.lg),
                  mixCard(mixes.first),
                  const SizedBox(height: HookSpace.md),
                  for (final mix in mixes.skip(1)) mixCard(mix),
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

String _formatTotalDuration(AppLocalizations strings, Duration total) {
  final minutes = total.inMinutes;
  if (minutes >= 60) {
    return strings.durationHoursMinutes(minutes ~/ 60, minutes % 60);
  }
  final shown = minutes > 0 ? minutes : (total > Duration.zero ? 1 : 0);
  return strings.durationMinutes(shown);
}

class _MixCard extends StatelessWidget {
  const _MixCard({
    required this.id,
    required this.colors,
    required this.title,
    required this.detail,
    required this.artwork,
    required this.trackCount,
    required this.loading,
    required this.active,
    required this.playing,
    required this.currentTitle,
    required this.status,
    required this.downloadLabel,
    required this.downloadProgress,
    required this.onPlay,
    required this.onShowTracks,
    required this.menu,
  });

  final String id;
  final HookColors colors;
  final String title;
  final String detail;
  final MediaTrack? artwork;
  final int trackCount;
  final bool loading;
  final bool active;
  final bool playing;
  final String? currentTitle;
  final String? status;
  final String? downloadLabel;
  final double? downloadProgress;
  final VoidCallback? onPlay;
  final VoidCallback onShowTracks;
  final Widget menu;

  bool get featured => id == 'supermix';

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final foreground = featured ? Colors.white : colors.textPrimary;
    final secondary = featured
        ? Colors.white.withValues(alpha: 0.88)
        : colors.textSecondary;
    final playLabel = playing ? strings.pause : strings.mixPlay;
    final subtitle = loading ? strings.mixLoading : currentTitle ?? detail;
    final progressLabel = downloadLabel ?? (loading ? null : status);
    final playIcon = loading
        ? SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: featured ? _inkOnCard : Colors.white,
            ),
          )
        : Icon(
            playing ? HookIcons.pause : HookIcons.play,
            size: featured ? 17 : 24,
          );
    final description = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: foreground,
            fontSize: featured ? 26 : HookType.heading,
            fontWeight: FontWeight.w700,
            height: 1.15,
            letterSpacing: featured ? -0.8 : -0.3,
          ),
        ),
        const SizedBox(height: HookSpace.xs),
        Text(
          subtitle,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: secondary,
            fontSize: featured ? HookType.body : HookType.bodySmall,
            height: 1.3,
          ),
        ),
        if (progressLabel != null) ...[
          const SizedBox(height: HookSpace.xs),
          Text(
            progressLabel,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: foreground, fontSize: HookType.label),
          ),
        ],
      ],
    );
    // Reuse the localized search tab label in sentence case.
    final shortLabel =
        strings.tracksUpper[0] + strings.tracksUpper.substring(1).toLowerCase();
    final preview = TextButton(
      key: ValueKey('mix-preview-$id'),
      onPressed: onShowTracks,
      style: TextButton.styleFrom(
        foregroundColor: featured
            ? foreground
            : Color.lerp(secondary, foreground, 0.5),
        backgroundColor: featured ? const Color(0x800F092B) : null,
        minimumSize: const Size(48, 48),
        padding: EdgeInsets.symmetric(
          horizontal: featured ? HookSpace.md : HookSpace.xs,
        ),
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              trackCount > 0
                  ? strings.tracksCount(trackCount)
                  : featured
                  ? strings.mixTracksTooltip
                  : shortLabel,
              semanticsLabel: '${strings.mixTracksTooltip}, $title',
            ),
          ),
          const SizedBox(width: HookSpace.xs),
          const Icon(HookIcons.chevronDown, size: 15),
        ],
      ),
    );
    final progressColor = featured ? Colors.white : colors.primary;
    final radius = featured ? HookRadius.xlAll : HookRadius.smAll;
    return Material(
      color: Colors.transparent,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          if (featured)
            Positioned.fill(
              child: CustomPaint(
                painter: _VinylPainter(Directionality.of(context)),
              ),
            ),
          Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey('mix-card-$id'),
              borderRadius: radius,
              onTap: onPlay,
              child: featured
                  ? _featuredContent(description, playIcon, playLabel, preview)
                  : _rowContent(description, playIcon, playLabel, preview),
            ),
          ),
          if (featured)
            PositionedDirectional(
              top: HookSpace.xs,
              end: HookSpace.xs,
              child: Material(color: Colors.transparent, child: menu),
            ),
          if (downloadLabel != null || (active && !loading))
            PositionedDirectional(
              start: 0,
              end: 0,
              bottom: 0,
              child: downloadLabel != null
                  ? LinearProgressIndicator(
                      value: downloadProgress,
                      minHeight: 3,
                      color: progressColor,
                      backgroundColor: progressColor.withValues(alpha: 0.16),
                    )
                  : _MixPlaybackProgress(color: progressColor),
            ),
        ],
      ),
    );
  }

  Widget _featuredContent(
    Widget description,
    Widget playIcon,
    String playLabel,
    Widget preview,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: HookSpace.lg,
        vertical: HookSpace.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: HookSpace.huge),
            child: description,
          ),
          const SizedBox(height: HookSpace.xxl),
          Wrap(
            spacing: HookSpace.sm,
            runSpacing: HookSpace.xs,
            children: [
              Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: HookSpace.md),
                decoration: const ShapeDecoration(
                  color: Colors.white,
                  shape: StadiumBorder(),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconTheme(
                      data: const IconThemeData(color: _inkOnCard),
                      child: playIcon,
                    ),
                    const SizedBox(width: HookSpace.sm),
                    Flexible(
                      child: Text(
                        playLabel,
                        style: const TextStyle(
                          color: _inkOnCard,
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              preview,
            ],
          ),
        ],
      ),
    );
  }

  Widget _rowContent(
    Widget description,
    Widget playIcon,
    String playLabel,
    Widget preview,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: HookSpace.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale =
              MediaQuery.textScalerOf(context).scale(HookType.bodySmall) /
              HookType.bodySmall;
          final compact = constraints.maxWidth < 320;
          // Reserve the cover, its gap and the menu before fitting text.
          final coverSize = compact ? 48.0 : 56.0;
          final available =
              constraints.maxWidth - coverSize - HookSpace.md - 48;
          final stacked = available < 164 * scale;
          return Row(
            children: [
              Tooltip(
                message: playLabel,
                child: _MixCover(
                  id: id,
                  artwork: artwork,
                  size: coverSize,
                  child: playIcon,
                ),
              ),
              const SizedBox(width: HookSpace.md),
              Expanded(
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [description, preview],
                      )
                    : description,
              ),
              if (!stacked)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: available * 0.5),
                  child: preview,
                ),
              menu,
            ],
          );
        },
      ),
    );
  }
}

class _MixCover extends StatelessWidget {
  const _MixCover({
    required this.id,
    required this.artwork,
    required this.size,
    required this.child,
  });

  final String id;
  final MediaTrack? artwork;
  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = _paletteFor(id);
    return ClipRRect(
      borderRadius: HookRadius.smAll,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [palette.start, palette.end],
          ),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (artwork case final track?) ...[
              TrackArtwork(
                url: track.artworkUrl,
                artist: track.artist,
                title: track.title,
                duration: track.duration,
                size: size,
                borderRadius: HookRadius.smAll,
                placeholderColor: Colors.transparent,
                iconColor: Colors.transparent,
              ),
              const Positioned.fill(
                child: ColoredBox(color: Color(0x60000000)),
              ),
            ] else
              Positioned(
                top: -10,
                right: -14,
                child: Icon(
                  _iconFor(id),
                  size: size * 1.15,
                  color: Colors.white.withValues(alpha: 0.16),
                ),
              ),
            IconTheme(
              data: const IconThemeData(color: Colors.white),
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// The record is drawn at the trailing edge so the title stays on the dark
/// part of the sleeve, even in a right-to-left locale.
class _VinylPainter extends CustomPainter {
  const _VinylPainter(this.direction);

  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final bounds = Offset.zero & size;
    final paint = Paint();
    const sleeve = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF361874), Color(0xFF753BD2), Color(0xFFF565A3)],
    );
    canvas.drawRect(bounds, paint..shader = sleeve.createShader(bounds));
    final radius = (size.width * 0.39).clamp(110.0, 186.0);
    final inset = ((size.width - 350) * 0.32).clamp(-24.0, 110.0);
    final center = Offset(
      size.width - radius * 0.28 - inset,
      size.height * 0.60,
    );
    final disc = Rect.fromCircle(center: center, radius: radius);
    const vinyl = SweepGradient(
      colors: [
        Color(0xFF150E30),
        Color(0xFF6D408D),
        Color(0xFF201342),
        Color(0xFF110A25),
        Color(0xFF423576),
        Color(0xFF19112C),
        Color(0xFF120B28),
        Color(0xFF90579E),
        Color(0xFF291341),
        Color(0xFF150E30),
      ],
      stops: [0, 0.11, 0.16, 0.28, 0.40, 0.45, 0.54, 0.61, 0.69, 1],
    );
    canvas.drawCircle(center, radius, paint..shader = vinyl.createShader(disc));
    paint
      ..shader = null
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    for (var i = 0; i < 32; i++) {
      paint.color = i % 8 == 0
          ? const Color(0x52FFD4FF)
          : const Color(0x1CFFD4FF);
      canvas.drawCircle(center, radius * (0.99 - i * 0.02), paint);
    }
    paint
      ..color = Colors.white
      ..style = PaintingStyle.fill;
    const label = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFFFBE93), Color(0xFFFF619C), Color(0xFFA244CC)],
    );
    final sticker = Rect.fromCircle(center: center, radius: radius * 0.29);
    canvas.drawOval(sticker, paint..shader = label.createShader(sticker));
    canvas.drawCircle(
      center,
      radius * 0.036,
      paint
        ..shader = null
        ..color = _inkOnCard,
    );
    const shade = LinearGradient(
      colors: [Color(0xFF45208A), Color(0xDD512499), Color(0x00512499)],
      stops: [0, 0.41, 0.82],
    );
    canvas.drawRect(bounds, paint..shader = shade.createShader(bounds));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) =>
      oldDelegate.direction != direction;
}

enum _MixAction { save, download, rebuild }

class _MixMenu extends StatelessWidget {
  const _MixMenu({
    required this.id,
    required this.colors,
    required this.saved,
    required this.saving,
    required this.downloading,
    required this.onSave,
    required this.onDownload,
    required this.onRebuild,
  });

  final String id;
  final HookColors colors;
  final bool saved;
  final bool saving;
  final bool downloading;
  final VoidCallback? onSave;
  final VoidCallback? onDownload;
  final VoidCallback? onRebuild;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final color = id == 'supermix' ? Colors.white : colors.textSecondary;
    PopupMenuItem<_MixAction> item(
      _MixAction action,
      IconData icon,
      String label,
      VoidCallback? callback,
    ) => PopupMenuItem(
      key: ValueKey('mix-${action.name}-$id'),
      value: action,
      enabled: callback != null,
      onTap: callback,
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: callback == null ? colors.textMuted : colors.textPrimary,
          ),
          const SizedBox(width: HookSpace.md),
          Flexible(child: Text(label)),
        ],
      ),
    );
    return PopupMenuButton<_MixAction>(
      key: ValueKey('mix-more-$id'),
      tooltip: strings.moreActions,
      icon: saving
          ? SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : Icon(HookIcons.more, size: 22, color: color),
      itemBuilder: (_) => [
        item(
          _MixAction.save,
          saved ? HookIcons.check : HookIcons.add,
          saved ? strings.mixSaved : strings.mixSaveToPlaylists,
          saved ? null : onSave,
        ),
        item(
          _MixAction.download,
          downloading ? HookIcons.close : HookIcons.download,
          downloading ? strings.cancel : strings.mixDownload,
          onDownload,
        ),
        item(
          _MixAction.rebuild,
          HookIcons.refresh,
          strings.mixRebuild,
          onRebuild,
        ),
      ],
    );
  }
}

/// Thin played-progress line pinned to the bottom of the active mix card.
class _MixPlaybackProgress extends ConsumerWidget {
  const _MixPlaybackProgress({required this.color});
  final Color color;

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
      color: color,
      backgroundColor: color.withValues(alpha: 0.18),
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
            padding: const EdgeInsets.only(
              top: HookSpace.md,
              bottom: HookSpace.xs,
            ),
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
                              color: colors.onPrimary,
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
      padding: EdgeInsets.only(
        top: HookSpace.xs,
        bottom: HookSpace.lg + bottomInset,
      ),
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
