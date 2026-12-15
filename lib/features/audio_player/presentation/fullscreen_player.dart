import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localized_labels.dart';
import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../../lyrics/data/lyrics_result.dart';
import '../../lyrics/presentation/karaoke_lyrics_view.dart';
import '../../lyrics/presentation/lyrics_mode_selector.dart';
import '../../lyrics/presentation/lyrics_preferences_provider.dart';
import '../../search/presentation/artist_screen.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/dynamic_shader_background.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import '../data/audio_player_service.dart';
import 'fullscreen_lyrics_bottom_bar.dart';
import 'lyrics_focus_frame.dart';
import 'playback_controls.dart';
import 'player_state_provider.dart';
import 'spotify_track_tile.dart';
import 'swipe_track_transition.dart';
import 'track_downloads_provider.dart';

/// Shared Hero tag linking the mini-player thumbnail and the fullscreen
/// artwork card so the cover glides between the two surfaces.
String playerArtworkHeroTag(MediaTrack track) =>
    'now-playing-artwork-${track.source.name}:${track.id}';

class FullscreenPlayer extends ConsumerStatefulWidget {
  final HookTheme theme;
  const FullscreenPlayer({
    super.key,
    required this.theme,
    this.initialLyrics = false,
  });

  /// Opens straight into the lyrics panel, used by the "lyrics" button on the
  /// desktop player bar.
  final bool initialLyrics;

  @override
  ConsumerState<FullscreenPlayer> createState() => _FullscreenPlayerState();
}

class _FullscreenPlayerState extends ConsumerState<FullscreenPlayer>
    with SingleTickerProviderStateMixin {
  late bool _showLyrics = widget.initialLyrics;
  bool _lyricsFullscreen = false;
  bool _isChangingTrack = false;
  bool _randomBusy = false;
  final Set<String> _recentRandomKeys = <String>{};
  String? _refreshedDownloadKey;
  final _trackTransitionKey = GlobalKey<SwipeTrackTransitionState>();
  double _sheetDrag = 0;
  static const double _maxUpDrag = 200;
  bool _chromeHidden = false;
  VoidCallback? _restoreChrome;
  bool _dragRevealed = false;
  late final AnimationController _sheetSnap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 230),
  );
  Animation<double>? _sheetSnapAnimation;

  @override
  void initState() {
    super.initState();
    _sheetSnap.addListener(() {
      final animation = _sheetSnapAnimation;
      if (animation == null || !mounted) return;
      setState(() => _sheetDrag = animation.value);
    });
  }

  @override
  void dispose() {
    _sheetSnap.dispose();
    super.dispose();
  }

  void _onSheetDragStart(DragStartDetails _) {
    _sheetSnap.stop();
    _dragRevealed = false;
  }

  void _onSheetDragUpdate(DragUpdateDetails details) {
    final canReveal =
        (_chromeHidden && _restoreChrome != null) || _dragRevealed;
    final minDrag = canReveal ? -_maxUpDrag : 0.0;
    final next = (_sheetDrag + details.delta.dy)
        .clamp(minDrag, 640.0)
        .toDouble();
    // Pulling up over hidden controls brings the bar back mid-gesture,
    // even when the lyrics fit on screen and never scroll.
    if (next < -24 &&
        !_dragRevealed &&
        _chromeHidden &&
        _restoreChrome != null) {
      _dragRevealed = true;
      HookHaptics.tap();
      _restoreChrome!.call();
    }
    setState(() => _sheetDrag = next);
  }

  void _onSheetDragEnd(DragEndDetails details) {
    final height = MediaQuery.sizeOf(context).height;
    final velocity = details.primaryVelocity ?? 0;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final revealed = _dragRevealed;
    _dragRevealed = false;
    if (_sheetDrag < 0) {
      if (!revealed &&
          _chromeHidden &&
          _restoreChrome != null &&
          (_sheetDrag < -40 || velocity < -400)) {
        HookHaptics.tap();
        _restoreChrome!.call();
      }
      _snapSheetBack(reduceMotion);
      return;
    }
    final dismiss = _sheetDrag > height * 0.14 || velocity > 900;
    if (dismiss) {
      HookHaptics.tap();
      if (reduceMotion) setState(() => _sheetDrag = 0);
      Navigator.of(context).pop();
      return;
    }
    if (_sheetDrag == 0) return;
    _snapSheetBack(reduceMotion);
  }

  /// Scrolling the lyrics upward while the controls are hidden counts as
  /// leaving the immersive mode: the bottom bar slides back in.
  bool _onLyricsScroll(
    ScrollNotification notification,
    bool hidden,
    VoidCallback restore,
  ) {
    if (!hidden) return false;
    final bool pulledUp;
    if (notification is ScrollUpdateNotification) {
      pulledUp =
          notification.dragDetails != null &&
          (notification.scrollDelta ?? 0) > 0;
    } else if (notification is OverscrollNotification) {
      pulledUp =
          notification.dragDetails != null && notification.overscroll > 0;
    } else {
      return false;
    }
    if (pulledUp) {
      HookHaptics.tap();
      restore();
    }
    return false;
  }

  void _snapSheetBack(bool reduceMotion) {
    if (reduceMotion) {
      setState(() => _sheetDrag = 0);
      return;
    }
    final animation = Tween<double>(begin: _sheetDrag, end: 0).animate(
      CurvedAnimation(parent: _sheetSnap, curve: Curves.easeOutCubic),
    );
    _sheetSnapAnimation = animation;
    _sheetSnap.reset();
    _sheetSnap.forward().then((_) {
      if (!mounted) return;
      if (identical(_sheetSnapAnimation, animation)) {
        setState(() => _sheetDrag = 0);
      }
    });
  }

  String _trackKey(MediaTrack? track) =>
      track == null ? 'empty' : '${track.source.name}:${track.id}';

  /// Rolls the dice over the listener's personalized pool and starts a wave
  /// from the winner, so the music keeps flowing after the picked track.
  Future<void> _playRandomPick() async {
    if (_randomBusy) return;
    setState(() => _randomBusy = true);
    try {
      final pool = await ref
          .read(recommendationServiceProvider)
          .getPersonalizedRecommendations(limit: 40)
          .timeout(const Duration(seconds: 20));
      final track = pickRandomTrack(
        pool,
        current: ref.read(currentTrackProvider),
        avoidKeys: _recentRandomKeys,
      );
      if (track == null || !mounted) return;
      final key = '${track.source.name}:${track.id}';
      if (_recentRandomKeys.length >= 6) {
        _recentRandomKeys.remove(_recentRandomKeys.first);
      }
      _recentRandomKeys.add(key);
      await ref.read(queueProvider.notifier).startWave(track);
    } catch (_) {
      // The profile is unreachable right now; the player stays as it was.
    } finally {
      if (mounted) setState(() => _randomBusy = false);
    }
  }

  void _showQueueSheet() {
    final strings = AppLocalizations.of(context);
    final colors = widget.theme.colors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) => Consumer(
        builder: (context, ref, _) {
          final player = ref.watch(audioPlayerServiceProvider);
          ref.watch(queueChangesProvider);
          final queue = player.trackQueue;
          return DraggableScrollableSheet(
            initialChildSize: 0.65,
            minChildSize: 0.35,
            maxChildSize: 0.95,
            expand: false,
            builder: (context, controller) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 8, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${strings.playbackQueue} · ${queue.length}',
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: strings.close,
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        icon: const Icon(HookIcons.close),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: queue.isEmpty
                      ? Center(
                          child: Text(
                            strings.queueEmpty,
                            style: TextStyle(color: colors.textSecondary),
                          ),
                        )
                      : ListView.builder(
                          controller: controller,
                          padding: EdgeInsets.only(
                            bottom: MediaQuery.paddingOf(context).bottom + 16,
                          ),
                          // The wave grows asynchronously: while the playing
                          // track is the last one, the next batch is still
                          // being fetched — say so instead of looking broken.
                          itemCount: queue.length + (player.waveActive ? 1 : 0),
                          itemBuilder: (context, index) {
                            if (index >= queue.length) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: colors.accent,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      strings.waveLoading,
                                      style: TextStyle(
                                        color: colors.textSecondary,
                                        fontSize: HookType.bodySmall,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            return SpotifyTrackTile(
                              theme: widget.theme,
                              track: queue[index],
                              isCurrent: index == player.currentIndex,
                              onTap: () {
                                ref.read(queueProvider.notifier).playAt(index);
                                Navigator.of(sheetContext).pop();
                              },
                            );
                          },
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildFullscreenLyricsView({
    required BuildContext context,
    required AppLocalizations strings,
    required HookColors colors,
    required MediaTrack? track,
    required AudioPlayerService player,
  }) {
    final ambient = AmbientThemeScope.of(context);
    final isLight = ambient?.isLight ?? !widget.theme.isDark;
    final text = ambient?.textPrimary ?? colors.textPrimary;
    final muted = ambient?.textSecondary ?? colors.textSecondary;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          // Top bar matching BitChord's lyrics view: compact cover + track
          // info on the left, mode selector and exit controls on the right.
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 10, 6),
            child: Row(
              children: [
                HookGlassCircleButton(
                  key: const ValueKey('player-fullscreen-lyrics-collapse-top'),
                  tooltip: strings.exitFullscreenLyrics,
                  icon: HookIcons.collapse,
                  color: text,
                  isLightBackdrop: isLight,
                  diameter: 38,
                  iconSize: 20,
                  onPressed: () {
                    HookHaptics.tap();
                    setState(() => _lyricsFullscreen = false);
                  },
                ),
                if (track != null) ...[
                  const SizedBox(width: 4),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isLight
                            ? Colors.black.withValues(alpha: 0.10)
                            : Colors.white.withValues(alpha: 0.16),
                        width: 0.6,
                      ),
                    ),
                    child: TrackArtwork(
                      url: track.artworkUrl,
                      artist: track.artist,
                      title: track.title,
                      duration: track.duration,
                      size: 38,
                      borderRadius: BorderRadius.circular(8),
                      placeholderColor: colors.surface,
                      iconColor: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 10),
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
                            color: text,
                            fontSize: HookType.bodySmall,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: muted,
                            fontSize: HookType.label,
                          ),
                        ),
                      ],
                    ),
                  ),
                ] else
                  const Spacer(),
                const SizedBox(width: 8),
                LyricsModeButton(theme: widget.theme),
                HookGlassCircleButton(
                  key: const ValueKey('player-fullscreen-lyrics-exit-top'),
                  tooltip: strings.exitFullscreenLyrics,
                  icon: HookIcons.fullscreenExit,
                  color: text,
                  isLightBackdrop: isLight,
                  diameter: 38,
                  iconSize: 19,
                  onPressed: () {
                    HookHaptics.tap();
                    setState(() => _lyricsFullscreen = false);
                  },
                ),
              ],
            ),
          ),

          // Main Expanded Lyrics Area
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: HookBreakpoints.readingMax,
                ),
                child: KaraokeLyricsView(theme: widget.theme),
              ),
            ),
          ),

          // Persistent Bottom Player Bar
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: HookBreakpoints.readingMax,
              ),
              child: FullscreenLyricsBottomBar(
                theme: widget.theme,
                track: track,
                onCollapse: () {
                  HookHaptics.tap();
                  setState(() => _lyricsFullscreen = false);
                },
                onNext: () => _trackTransitionKey.currentState
                    ?.navigate(TrackSwipeDirection.next),
                onPrevious: () => _trackTransitionKey.currentState?.navigate(
                  TrackSwipeDirection.previous,
                  action: player.previous,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final track = ref.watch(currentTrackProvider);
    final source = ref.watch(playbackSourceProvider);
    final player = ref.watch(audioPlayerServiceProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final autoHide = ref.watch(lyricsAutoHideProvider);
    final allLyrics = ref.watch(trackLyricsProvider).valueOrNull;
    final lyrics = _showLyrics ? allLyrics : null;
    final colors = widget.theme.colors;

    // Keep the header badge honest when the app comes back or the track
    // changes: one disk check per newly opened track, never while downloading.
    final trackKey = _trackKey(track);
    if (track != null && _refreshedDownloadKey != trackKey) {
      _refreshedDownloadKey = trackKey;
      Future.microtask(
        () => ref.read(trackDownloadsProvider.notifier).refresh(track),
      );
    }
    final dlState = track == null
        ? null
        : ref.watch(
            trackDownloadsProvider.select(
              (downloads) => downloads[TrackDownloadsNotifier.keyOf(track)],
            ),
          );
    final isDownloading = dlState?.status == TrackDownloadStatus.downloading;
    final isDownloaded = dlState?.status == TrackDownloadStatus.downloaded;
    final isFailed = dlState?.status == TrackDownloadStatus.failed;
    final downloadProgress = dlState?.progress ?? 0;

    final isFavorite =
        track != null &&
        ref
            .watch(favoritesProvider)
            .any((item) => item.id == track.id && item.source == track.source);
    final sourceLabel =
        source?.labelFor(strings) ??
        (track == null
            ? 'Hook'
            : track.source.isCatalog
            ? strings.selectingSource
            : track.source.labelFor(strings));

    final screenHeight = MediaQuery.sizeOf(context).height;
    final sheetProgress = screenHeight <= 0
        ? 0.0
        : (_sheetDrag / (screenHeight * 0.35)).clamp(0.0, 1.0);
    Widget sheet = Scaffold(
      backgroundColor: Colors.transparent,
      body: DynamicShaderBackground(
          theme: widget.theme,
          artworkUrl: track?.artworkUrl,
          flowSpeed: isPlaying ? 1.0 : 0.16,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            switchInCurve: Curves.easeInOutCubic,
            switchOutCurve: Curves.easeInOutCubic,
            child: _lyricsFullscreen
                ? KeyedSubtree(
                    key: const ValueKey('lyrics-fullscreen-view'),
                    child: _buildFullscreenLyricsView(
                      context: context,
                      strings: strings,
                      colors: colors,
                      track: track,
                      player: player,
                    ),
                  )
                : KeyedSubtree(
                    key: const ValueKey('player-standard-view'),
                    child: SafeArea(
                      child: LyricsFocusFrame(
                        active:
                            _showLyrics &&
                            track != null &&
                            lyrics != null &&
                            !lyrics.isEmpty,
                        enabled: autoHide,
                        trackKey: _trackKey(track),
                        builder: (context, hidden, restore) {
                          _chromeHidden = hidden;
                          _restoreChrome = restore;
                          return NotificationListener<ScrollNotification>(
                            onNotification: (notification) =>
                                _onLyricsScroll(notification, hidden, restore),
                            child: Stack(
                            fit: StackFit.expand,
              children: [
                Center(
                  child: LayoutBuilder(
                    builder: (context, viewport) {
                      final wideStage =
                          viewport.maxWidth >= HookBreakpoints.medium &&
                          track != null;
                      return ConstrainedBox(
                        // Wide windows get a side-by-side artwork + live lyrics
                        // stage; narrow screens keep one focused column.
                        constraints: BoxConstraints(
                          maxWidth: wideStage
                              ? HookBreakpoints.expanded
                              : HookBreakpoints.readingMax,
                        ),
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                        final ambient = AmbientThemeScope.of(context);
                        final isLight = ambient?.isLight ?? !widget.theme.isDark;
                        final text = ambient?.textPrimary ?? colors.textPrimary;
                        final muted =
                            ambient?.textSecondary ?? colors.textSecondary;
                        final reduceMotion = MediaQuery.disableAnimationsOf(
                          context,
                        );
                        Widget buildArtworkCard() => LayoutBuilder(
                          builder: (context, bounds) {
                            final width = (bounds.maxWidth - 48)
                                .clamp(0.0, 420.0);
                            final size = (bounds.maxHeight - 28)
                                .clamp(0.0, width);
                            final artworkScale = reduceMotion
                                ? 1.0
                                : (isPlaying ? 1.0 : 0.88);
                            return Center(
                              child: AnimatedScale(
                                scale: artworkScale,
                                duration: const Duration(milliseconds: 360),
                                curve: Curves.easeOutCubic,
                                child: Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(
                                      color: isLight
                                          ? Colors.black.withValues(alpha: 0.08)
                                          : Colors.white.withValues(
                                              alpha: 0.14,
                                            ),
                                      width: 0.75,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: isPlaying ? 0.34 : 0.18,
                                        ),
                                        blurRadius: isPlaying ? 22 : 12,
                                        spreadRadius: -4,
                                        offset: Offset(0, isPlaying ? 8 : 4),
                                      ),
                                    ],
                                  ),
                                  child: HookTapScale(
                                    scaleDown: 0.98,
                                    enableHaptic: true,
                                    onTap: player.togglePlayPause,
                                    child: Hero(
                                      tag: playerArtworkHeroTag(track!),
                                      child: TrackArtwork(
                                        url: track.artworkUrl,
                                        artist: track.artist,
                                        title: track.title,
                                        duration: track.duration,
                                        size: size,
                                        borderRadius: BorderRadius.circular(22),
                                        placeholderColor: colors.surface,
                                        iconColor: colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        );
                        final header = Padding(
                          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 36,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: text.withValues(alpha: 0.28),
                                  borderRadius: HookRadius.pillAll,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  HookGlassCircleButton(
                                    tooltip: strings.collapsePlayer,
                                    onPressed: () => Navigator.of(context).pop(),
                                    icon: HookIcons.collapse,
                                    color: text,
                                    isLightBackdrop: isLight,
                                    diameter: 40,
                                    iconSize: 20,
                                  ),
                                  Expanded(
                                    child: Text(
                                      sourceLabel,
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: muted,
                                        fontSize: HookType.label,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.15,
                                      ),
                                    ),
                                  ),
                                  HookGlassCircleButton(
                                    tooltip: isDownloading
                                        ? '${strings.downloading} '
                                              '${(downloadProgress * 100).round()}%'
                                        : isDownloaded
                                        ? strings.removeDownload
                                        : isFailed
                                        ? strings.retryDownload
                                        : strings.download,
                                    onPressed: track == null || isDownloading
                                        ? null
                                        : () {
                                            final notifier = ref.read(
                                              trackDownloadsProvider.notifier,
                                            );
                                            if (isDownloaded) {
                                              notifier.remove(track);
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    strings
                                                        .trackRemovedFromCache,
                                                  ),
                                                  behavior:
                                                      SnackBarBehavior.floating,
                                                ),
                                              );
                                            } else {
                                              notifier.download(track);
                                            }
                                          },
                                    icon: isDownloaded
                                        ? HookIcons.downloadDone
                                        : HookIcons.download,
                                    color: isDownloaded
                                        ? colors.accent
                                        : isFailed
                                        ? colors.danger
                                        : text,
                                    isLightBackdrop: isLight,
                                    diameter: 40,
                                    iconSize: 19,
                                    child: isDownloading
                                        ? SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              value: downloadProgress > 0
                                                  ? downloadProgress
                                                  : null,
                                              strokeWidth: 2.2,
                                              color: colors.accent,
                                              backgroundColor: colors.accent
                                                  .withValues(alpha: 0.22),
                                            ),
                                          )
                                        : null,
                                  ),
                                  PopupMenuButton<String>(
                                    tooltip: strings.moreActions,
                                    icon: Container(
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: isLight
                                            ? Colors.black.withValues(
                                                alpha: 0.07,
                                              )
                                            : Colors.white.withValues(
                                                alpha: 0.13,
                                              ),
                                        border: Border.all(
                                          color: isLight
                                              ? Colors.black.withValues(
                                                  alpha: 0.10,
                                                )
                                              : Colors.white.withValues(
                                                  alpha: 0.16,
                                                ),
                                          width: 0.75,
                                        ),
                                      ),
                                      child: Icon(
                                        HookIcons.more,
                                        color: text,
                                        size: 20,
                                      ),
                                    ),
                                    onSelected: (value) {
                                      if (value == 'artist' && track != null) {
                                        showArtistPickerOrOpen(
                                          context,
                                          widget.theme,
                                          track.artist,
                                          artistId: ytArtistIdOf(track),
                                        );
                                      }
                                      if (value == 'queue') _showQueueSheet();
                                      if (value == 'random') _playRandomPick();
                                    },
                                    itemBuilder: (menuContext) => [
                                      if (track != null)
                                        PopupMenuItem(
                                          value: 'artist',
                                          child: Row(
                                            children: [
                                              Icon(
                                                HookIcons.social,
                                                size: 18,
                                                color: colors.textSecondary,
                                              ),
                                              const SizedBox(width: HookSpace.md),
                                              Text(strings.goToArtist),
                                            ],
                                          ),
                                        ),
                                      PopupMenuItem(
                                        value: 'queue',
                                        child: Row(
                                          children: [
                                            Icon(
                                              HookIcons.queue,
                                              size: 18,
                                              color: colors.textSecondary,
                                            ),
                                            const SizedBox(width: HookSpace.md),
                                            Text(strings.queue),
                                          ],
                                        ),
                                      ),
                                      PopupMenuItem(
                                        value: 'random',
                                        enabled: !_randomBusy,
                                        child: Row(
                                          children: [
                                            Icon(
                                              HookIcons.dice,
                                              size: 18,
                                              color: colors.textSecondary,
                                            ),
                                            const SizedBox(width: HookSpace.md),
                                            Text(strings.randomPick),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                        final stage = AnimatedSwitcher(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          child: KeyedSubtree(
                            key: ValueKey(_showLyrics),
                            child: track == null
                                ? Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Text(
                                        strings.openSearchFirstTrack,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: HookType.heading,
                                        ),
                                      ),
                                    ),
                                  )
                                : _showLyrics
                                ? KaraokeLyricsView(theme: widget.theme)
                                : buildArtworkCard(),
                          ),
                        );
                        final details = Padding(
                          padding: const EdgeInsets.fromLTRB(24, 14, 16, 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        SizedBox(
                                          height:
                                              MediaQuery.textScalerOf(context)
                                                  .scale(
                                                    _showLyrics ? 18 : 22,
                                                  ) *
                                              1.2 *
                                              (_showLyrics ? 1 : 2),
                                          child: Text(
                                            track?.title ?? strings.queueEmpty,
                                            maxLines: _showLyrics ? 1 : 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: text,
                                              fontSize: _showLyrics ? 18 : 22,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.5,
                                              height: 1.2,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        if (track != null)
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Flexible(
                                                child: InteractiveArtistText(
                                                  artist: track.artist,
                                                  artistId: ytArtistIdOf(track),
                                                  theme: widget.theme,
                                                  style: TextStyle(
                                                    color: muted,
                                                    fontSize: HookType.body,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(
                                                HookIcons.forward,
                                                size: 14,
                                                color: muted.withValues(
                                                  alpha: 0.78,
                                                ),
                                              ),
                                            ],
                                          )
                                        else
                                          Text(
                                            strings.findMusicStart,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: muted,
                                              fontSize: HookType.body,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                  HookGlassCircleButton(
                                    tooltip: isFavorite
                                        ? strings.removeFavorite
                                        : strings.addFavorite,
                                    onPressed: track == null
                                        ? null
                                        : () {
                                            HookHaptics.tap();
                                            ref
                                                .read(
                                                  favoritesProvider.notifier,
                                                )
                                                .toggleFavorite(track);
                                          },
                                    icon: isFavorite
                                        ? HookIcons.heartFilled
                                        : HookIcons.heart,
                                    color: isFavorite ? colors.accent : text,
                                    isLightBackdrop: isLight,
                                    diameter: 40,
                                    iconSize: 20,
                                  ),
                                  HookGlassCircleButton(
                                    tooltip: strings.queue,
                                    onPressed: _showQueueSheet,
                                    icon: HookIcons.queue,
                                    color: text,
                                    isLightBackdrop: isLight,
                                    diameter: 40,
                                    iconSize: 20,
                                  ),
                                ],
                              ),
                              if (!wideStage &&
                                  !_showLyrics &&
                                  allLyrics != null &&
                                  !allLyrics.isEmpty)
                                _LiveLyricPreview(
                                  lyrics: allLyrics,
                                  track: track,
                                  textColor: text,
                                  mutedColor: muted,
                                  onTap: () {
                                    HookHaptics.tap();
                                    setState(() => _showLyrics = true);
                                  },
                                ),
                            ],
                          ),
                        );
                        final footer = Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                          child: HookGlassContainer(
                            theme: widget.theme,
                            borderRadius: HookRadius.pillAll,
                            blurSigma: 14,
                            fillColor: isLight
                                ? Colors.black.withValues(alpha: 0.06)
                                : Colors.white.withValues(alpha: 0.10),
                            borderColor: isLight
                                ? Colors.black.withValues(alpha: 0.09)
                                : Colors.white.withValues(alpha: 0.14),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                TextButton.icon(
                                  key: const ValueKey('player-lyrics-toggle'),
                                  onPressed: track == null
                                      ? null
                                      : () => setState(
                                          () => _showLyrics = !_showLyrics,
                                        ),
                                  style: TextButton.styleFrom(
                                    foregroundColor: _showLyrics ? text : muted,
                                    backgroundColor: _showLyrics
                                        ? (isLight
                                              ? Colors.black.withValues(
                                                  alpha: 0.08,
                                                )
                                              : Colors.white.withValues(
                                                  alpha: 0.14,
                                                ))
                                        : null,
                                    shape: const StadiumBorder(),
                                    minimumSize: const Size(48, 42),
                                  ),
                                  icon: Icon(
                                    _showLyrics
                                        ? HookIcons.disc
                                        : HookIcons.lyrics,
                                    size: 19,
                                  ),
                                  label: Text(
                                    _showLyrics
                                        ? strings.cover
                                        : strings.karaokeLyrics,
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: track == null || _isChangingTrack
                                      ? null
                                      : () async {
                                          setState(
                                            () => _isChangingTrack = true,
                                          );
                                          try {
                                            await ref
                                                .read(queueProvider.notifier)
                                                .startWave(track);
                                          } finally {
                                            if (mounted) {
                                              setState(
                                                () => _isChangingTrack = false,
                                              );
                                            }
                                          }
                                        },
                                  style: TextButton.styleFrom(
                                    foregroundColor: muted,
                                    shape: const StadiumBorder(),
                                    minimumSize: const Size(48, 42),
                                  ),
                                  icon: const Icon(
                                    HookIcons.waveform,
                                    size: 19,
                                  ),
                                  label: Text(strings.startWave),
                                ),
                              ],
                            ),
                          ),
                        );
                        final scrollLayout =
                            constraints.maxHeight < 560 ||
                            MediaQuery.textScalerOf(context).scale(16) > 24;
                        final trackStage = AnimatedPadding(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 320),
                          curve: Curves.easeInOutCubic,
                          padding: EdgeInsets.only(top: hidden ? 56 : 0),
                          child: stage,
                        );
                        final trackPanel = SwipeTrackTransition(
                          key: _trackTransitionKey,
                          trackKey: _trackKey(track),
                          queueIndex: player.currentIndex,
                          enabled: track != null,
                          onNext: player.next,
                          onPrevious: player.previousTrack,
                          child: Column(
                            mainAxisSize: scrollLayout
                                ? MainAxisSize.min
                                : MainAxisSize.max,
                            children: [
                              if (scrollLayout)
                                AnimatedContainer(
                                  duration: reduceMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 320),
                                  curve: Curves.easeInOutCubic,
                                  height: _showLyrics
                                      ? hidden
                                            ? constraints.maxHeight
                                            : 360
                                      : 260,
                                  child: trackStage,
                                )
                              else
                                Expanded(child: trackStage),
                              LyricsChrome(
                                key: const ValueKey('player-details-chrome'),
                                hidden: hidden,
                                slideUp: false,
                                child: details,
                              ),
                            ],
                          ),
                        );
                        final controls = Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: PlaybackControls(
                            theme: widget.theme,
                            onNext: () => _trackTransitionKey.currentState
                                ?.navigate(TrackSwipeDirection.next),
                            onPrevious: () =>
                                _trackTransitionKey.currentState?.navigate(
                                  TrackSwipeDirection.previous,
                                  action: player.previous,
                                ),
                          ),
                        );
                        final topChrome = LyricsChrome(
                          key: const ValueKey('player-top-chrome'),
                          hidden: hidden,
                          slideUp: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              header,
                              if (_showLyrics)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 6),
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 8,
                                    runSpacing: 4,
                                    children: [
                                      LyricsModeButton(theme: widget.theme),
                                      IconButton(
                                        key: const ValueKey(
                                          'player-lyrics-fullscreen-expand',
                                        ),
                                        tooltip: strings.fullscreenLyrics,
                                        icon: Icon(
                                          HookIcons.fullscreen,
                                          color: text,
                                          size: 20,
                                        ),
                                        onPressed: () => setState(
                                          () => _lyricsFullscreen = true,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        );
                        final bottomChrome = LyricsChrome(
                          key: const ValueKey('player-bottom-chrome'),
                          hidden: hidden,
                          slideUp: false,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [controls, footer],
                          ),
                        );
                        if (wideStage && !scrollLayout) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 42,
                                  child: Column(
                                    children: [
                                      LyricsChrome(
                                        key: const ValueKey('player-top-chrome'),
                                        hidden: hidden,
                                        slideUp: true,
                                        child: header,
                                      ),
                                      Expanded(
                                        child: SwipeTrackTransition(
                                          key: _trackTransitionKey,
                                          trackKey: _trackKey(track),
                                          queueIndex: player.currentIndex,
                                          enabled: true,
                                          onNext: player.next,
                                          onPrevious: player.previousTrack,
                                          child: Column(
                                            children: [
                                              Expanded(child: buildArtworkCard()),
                                              details,
                                            ],
                                          ),
                                        ),
                                      ),
                                      controls,
                                      footer,
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 24),
                                Expanded(
                                  flex: 58,
                                  child: Column(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          top: 10,
                                          bottom: 4,
                                        ),
                                        child: Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.end,
                                          children: [
                                            LyricsModeButton(
                                              theme: widget.theme,
                                            ),
                                            IconButton(
                                              key: const ValueKey(
                                                'player-lyrics-fullscreen-expand',
                                              ),
                                              tooltip: strings.fullscreenLyrics,
                                              icon: Icon(
                                                HookIcons.fullscreen,
                                                color: text,
                                                size: 20,
                                              ),
                                              onPressed: () => setState(
                                                () => _lyricsFullscreen = true,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Expanded(
                                        child: KaraokeLyricsView(
                                          theme: widget.theme,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }
                        if (scrollLayout) {
                          return SingleChildScrollView(
                            child: Column(
                              children: [topChrome, trackPanel, bottomChrome],
                            ),
                          );
                        }
                        return Column(
                          children: [
                            topChrome,
                            Expanded(child: trackPanel),
                            bottomChrome,
                          ],
                        );
                      },
                    ),
                      );
                    },
                  ),
                ),
                if (hidden)
                  Positioned(
                    top: 8,
                    right: 12,
                    child: Material(
                      color: colors.surface,
                      shape: const CircleBorder(),
                      child: IconButton(
                        key: const ValueKey('player-restore-controls'),
                        tooltip: strings.showPlayerControls,
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        color: colors.textPrimary,
                        icon: const Icon(HookIcons.collapse),
                        onPressed: restore,
                      ),
                    ),
                  ),
              ],
            ),
                          );
                        },
                      ),
        ),
      ),
    ),
  ),
);
    if (_sheetDrag > 0) {
      sheet = Transform.translate(
        offset: Offset(0, _sheetDrag * 0.18),
        child: Transform.scale(
          scale: 1 - 0.22 * sheetProgress,
          alignment: Alignment.topCenter,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24 * sheetProgress),
            child: sheet,
          ),
        ),
      );
    }
    return PopScope(
      canPop: !_lyricsFullscreen,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _lyricsFullscreen) {
          setState(() => _lyricsFullscreen = false);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragStart: _lyricsFullscreen ? null : _onSheetDragStart,
        onVerticalDragUpdate: _lyricsFullscreen ? null : _onSheetDragUpdate,
        onVerticalDragEnd: _lyricsFullscreen ? null : _onSheetDragEnd,
        child: sheet,
      ),
    );
  }
}

class _LiveLyricPreview extends ConsumerWidget {
  final LyricsResult lyrics;
  final MediaTrack? track;
  final Color textColor;
  final Color mutedColor;
  final VoidCallback onTap;

  const _LiveLyricPreview({
    required this.lyrics,
    required this.track,
    required this.textColor,
    required this.mutedColor,
    required this.onTap,
  });

  ({String text, String? performer, double progress, bool isPause}) _snapshot(
    Duration position,
    AppLocalizations strings,
  ) {
    if (lyrics.hasSynced && lyrics.isRealSync) {
      final lines = lyrics.lines;
      if (lines.isNotEmpty && position < lines.first.startTime) {
        return (
          text: strings.startsSoon,
          performer: null,
          progress: 0.0,
          isPause: true,
        );
      }
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        final end = line.groupEnd;
        if (position >= line.startTime && position < end) {
          final vocalEnd = line.vocalEnd;
          if (line.hasRealWordTimings &&
              position > vocalEnd + const Duration(milliseconds: 250)) {
            return (
              text: strings.musicContinues,
              performer: null,
              progress: 0.0,
              isPause: true,
            );
          }
          final totalUs = (vocalEnd - line.startTime).inMicroseconds;
          final p = totalUs <= 0
              ? 1.0
              : ((position - line.startTime).inMicroseconds / totalUs)
                    .clamp(0.0, 1.0);
          return (
            text: line.text.trim(),
            performer: line.performer?.trim(),
            progress: p,
            isPause: false,
          );
        }
        final next = i + 1 < lines.length ? lines[i + 1] : null;
        if (next != null && position >= end && position < next.startTime) {
          final gap = next.startTime - end;
          if (gap >= const Duration(milliseconds: 2200)) {
            return (
              text: strings.musicContinues,
              performer: null,
              progress: 0.0,
              isPause: true,
            );
          }
          return (
            text: line.text.trim(),
            performer: line.performer?.trim(),
            progress: 1.0,
            isPause: false,
          );
        }
      }
      if (lines.isNotEmpty) {
        return (
          text: lines.last.text.trim(),
          performer: lines.last.performer?.trim(),
          progress: 1.0,
          isPause: false,
        );
      }
    }
    final plain = lyrics.plainLyrics;
    if (plain != null && plain.isNotEmpty) {
      for (final raw in plain.split('\n')) {
        final trimmed = raw.trim();
        if (trimmed.isNotEmpty) {
          return (text: trimmed, performer: null, progress: 0.0, isPause: false);
        }
      }
    }
    return (text: '', performer: null, progress: 0.0, isPause: false);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawPosition =
        ref.watch(positionStreamProvider).asData?.value ?? Duration.zero;
    final resolvedDuration = ref.watch(resolvedTrackDurationProvider);
    final offsetKey = lyricsOffsetKeyOf(
      track,
      resolvedDuration: resolvedDuration,
    );
    final legacyKey = lyricsOffsetKeyOf(track);
    final savedOffset = offsetKey == null
        ? 0.0
        : ref.watch(
            lyricsOffsetsProvider.select(
              (offsets) =>
                  offsets[offsetKey] ??
                  (legacyKey != null ? offsets[legacyKey] : null) ??
                  0.0,
            ),
          );
    final position =
        rawPosition + Duration(milliseconds: (savedOffset * 1000).round());
    final isPlaying = ref.watch(isPlayingProvider);
    final showPerformers = ref.watch(lyricsShowPerformersProvider);
    final strings = AppLocalizations.of(context);
    final snap = _snapshot(position, strings);
    if (snap.text.isEmpty) return const SizedBox.shrink();
    final performerTag = showPerformers &&
            !snap.isPause &&
            (snap.performer?.isNotEmpty ?? false)
        ? snap.performer!
        : null;

    final isLight = AmbientThemeScope.of(context)?.isLight ?? false;
    final pillFill = isLight
        ? Colors.black.withValues(alpha: 0.06)
        : Colors.white.withValues(alpha: 0.09);
    final pillBorder = isLight
        ? Colors.black.withValues(alpha: 0.09)
        : Colors.white.withValues(alpha: 0.14);

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: HookRadius.pillAll,
          child: ClipRRect(
            borderRadius: HookRadius.pillAll,
            child: Container(
              decoration: BoxDecoration(
                color: pillFill,
                borderRadius: HookRadius.pillAll,
                border: Border.all(color: pillBorder, width: 0.7),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          snap.isPause ? HookIcons.waveform : HookIcons.lyrics,
                          size: 15,
                          color: snap.isPause
                              ? mutedColor.withValues(alpha: 0.75)
                              : mutedColor,
                        ),
                        const SizedBox(width: 8),
                        if (performerTag != null) ...[
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 112),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isLight
                                    ? Colors.black.withValues(alpha: 0.07)
                                    : Colors.white.withValues(alpha: 0.12),
                                borderRadius: HookRadius.pillAll,
                              ),
                              child: Text(
                                performerTag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mutedColor,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        Expanded(
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 220),
                            layoutBuilder: (currentChild, previousChildren) =>
                                Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ...previousChildren,
                                if (currentChild != null) currentChild,
                              ],
                            ),
                            child: Text(
                              snap.text,
                              key: ValueKey('${snap.isPause}:${snap.text}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: snap.isPause
                                    ? mutedColor
                                    : textColor.withValues(
                                        alpha: isPlaying ? 0.94 : 0.72,
                                      ),
                                fontSize: 13,
                                fontWeight: snap.isPause
                                    ? FontWeight.w500
                                    : FontWeight.w600,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(HookIcons.chevron, size: 14, color: mutedColor),
                      ],
                    ),
                  ),
                  if (lyrics.isRealSync && !snap.isPause)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: snap.progress.clamp(0.0, 1.0),
                        child: Container(
                          height: 1.5,
                          color: textColor.withValues(
                            alpha: isPlaying ? 0.45 : 0.2,
                          ),
                        ),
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
