import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import 'desktop_player_bar.dart';
import 'fullscreen_player.dart';
import 'player_state_provider.dart';

/// The floating mini player and navigation share one measured dock, including
/// the device's bottom safe area exactly once.
class PlaybackDock extends ConsumerWidget {
  const PlaybackDock({super.key, required this.theme, this.navigation});

  final HookTheme theme;
  final Widget? navigation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(currentTrackProvider) != null;
    final desktop = HookBreakpoints.isDesktop(context);
    if (!hasTrack && navigation == null) return const SizedBox.shrink();
    if (desktop) {
      return ColoredBox(
        color: theme.colors.background,
        child: DesktopPlayerBar(theme: theme),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.45, 1.0],
          colors: [
            theme.colors.background.withValues(alpha: 0.0),
            theme.colors.background.withValues(alpha: 0.36),
          ],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasTrack) MiniPlayer(theme: theme),
            if (navigation != null) navigation!,
          ],
        ),
      ),
    );
  }
}

/// BitChord-inspired floating liquid glass mini-player pill.
///
/// Gestures: swipe up to open the fullscreen player, swipe down to stop and
/// dismiss playback back to the home shell, swipe sideways for next/previous.
class MiniPlayer extends ConsumerStatefulWidget {
  final HookTheme theme;
  const MiniPlayer({super.key, required this.theme});

  @override
  ConsumerState<MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends ConsumerState<MiniPlayer>
    with SingleTickerProviderStateMixin {
  static const double _maxUp = 140;
  static const double _maxDown = 220;

  double _dragY = 0;
  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 190),
  );
  Animation<double>? _settleAnimation;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() {
      final animation = _settleAnimation;
      if (animation == null || !mounted) return;
      setState(() => _dragY = animation.value);
    });
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void _settleTo(double target, {required bool animate, VoidCallback? onDone}) {
    _settle.stop();
    if (!animate || _dragY == target) {
      if (_dragY != target) setState(() => _dragY = target);
      onDone?.call();
      return;
    }
    final animation = Tween<double>(begin: _dragY, end: target).animate(
      CurvedAnimation(
        parent: _settle,
        curve: target == 0 ? Curves.easeOutCubic : Curves.easeInCubic,
      ),
    );
    _settleAnimation = animation;
    _settle.reset();
    _settle.forward().then((_) {
      if (!mounted) return;
      if (identical(_settleAnimation, animation)) {
        setState(() => _dragY = target);
      }
      onDone?.call();
    });
  }

  Future<void> _openFullscreen() async {
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_dragY != 0) _settleTo(0, animate: !disableAnimations);
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: false,
        barrierColor: Colors.transparent,
        barrierDismissible: false,
        pageBuilder: (_, __, ___) => FullscreenPlayer(theme: widget.theme),
        transitionDuration: disableAnimations ? Duration.zero : HookMotion.slow,
        reverseTransitionDuration:
            disableAnimations ? Duration.zero : HookMotion.slow,
        transitionsBuilder: (_, animation, __, child) => SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 1),
            end: Offset.zero,
          ).animate(
            CurvedAnimation(
              parent: animation,
              curve: HookMotion.enter,
            ),
          ),
          child: child,
        ),
      ),
    );
    if (!mounted) return;
    if (_dragY != 0) setState(() => _dragY = 0);
  }

  void _dismiss() {
    HookHaptics.tap();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      ref.read(queueProvider.notifier).dismiss();
      return;
    }
    _settleTo(_maxDown, animate: true, onDone: () {
      if (!mounted) return;
      ref.read(queueProvider.notifier).dismiss();
    });
  }

  void _onVerticalDragStart(DragStartDetails _) {
    _settle.stop();
  }

  void _onVerticalDragUpdate(DragUpdateDetails details) {
    setState(() {
      _dragY = (_dragY + details.delta.dy).clamp(-_maxUp, _maxDown);
    });
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (_dragY < -36 || velocity < -400) {
      HookHaptics.tap();
      _openFullscreen();
      return;
    }
    if (_dragY > 44 || velocity > 500) {
      _dismiss();
      return;
    }
    if (_dragY != 0) _settleTo(0, animate: !disableAnimations);
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final track = ref.watch(currentTrackProvider);
    if (track == null) return const SizedBox.shrink();
    final service = ref.watch(audioPlayerServiceProvider);
    final playing = ref.watch(isPlayingProvider);
    final loading = ref.watch(isTrackLoadingProvider);
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final isLight = !theme.isDark;

    final pill = Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.md + 2,
        0,
        HookSpace.md + 2,
        HookSpace.sm,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (details) {
          final velocity = details.primaryVelocity;
          if (velocity == null) return;
          if (velocity < -200) {
            HookHaptics.tap();
            service.next();
          } else if (velocity > 200) {
            HookHaptics.tap();
            service.previous();
          }
        },
        onVerticalDragStart: _onVerticalDragStart,
        onVerticalDragUpdate: _onVerticalDragUpdate,
        onVerticalDragEnd: _onVerticalDragEnd,
        child: HookTapScale(
          scaleDown: 0.985,
          onTap: _openFullscreen,
          child: HookGlassContainer(
            theme: theme,
            borderRadius: HookRadius.lgAll,
            blurSigma: 0,
            tintOpacity: isLight ? 0.80 : 0.72,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    12,
                    8,
                    8,
                    8,
                  ),
                  child: Row(
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isLight
                                ? Colors.black.withValues(alpha: 0.08)
                                : Colors.white.withValues(alpha: 0.14),
                            width: 0.6,
                          ),
                        ),
                        child: Hero(
                          tag: playerArtworkHeroTag(track),
                          child: TrackArtwork(
                            url: track.artworkUrl,
                            artist: track.artist,
                            title: track.title,
                            duration: track.duration,
                            size: 40,
                            borderRadius: BorderRadius.circular(10),
                            placeholderColor: colors.surface,
                            iconColor: colors.textSecondary,
                          ),
                        ),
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
                                color: colors.textPrimary,
                                  fontSize: 14,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              track.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: HookType.label,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: HookSpace.xs),
                      HookTapScale(
                        scaleDown: 0.88,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 44,
                          ),
                          tooltip: strings.previousTrack,
                          onPressed: service.previous,
                          icon: Icon(
                            HookIcons.previous,
                            color: colors.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: loading
                            ? Padding(
                                padding: const EdgeInsets.all(11),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: colors.accent,
                                  semanticsLabel: strings.loading,
                                ),
                              )
                            : HookTapScale(
                                scaleDown: 0.88,
                                child: IconButton.filled(
                                  style: IconButton.styleFrom(
                                    backgroundColor: colors.accent,
                                    foregroundColor: colors.onAccent,
                                    shape: const CircleBorder(),
                                  ),
                                  padding: EdgeInsets.zero,
                                  tooltip:
                                      playing ? strings.pause : strings.play,
                                  icon: Icon(
                                    playing ? HookIcons.pause : HookIcons.play,
                                    size: 22,
                                  ),
                                  onPressed: service.togglePlayPause,
                                ),
                              ),
                      ),
                      HookTapScale(
                        scaleDown: 0.88,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 44,
                          ),
                          tooltip: strings.next,
                          onPressed: service.next,
                          icon: Icon(
                            HookIcons.next,
                            color: colors.textPrimary,
                            size: 20,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: RepaintBoundary(child: _MiniProgressBar(theme: theme)),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (_dragY == 0) return pill;
    final liftProgress = (-_dragY / _maxUp).clamp(0.0, 1.0);
    final dismissProgress = (_dragY / _maxDown).clamp(0.0, 1.0);
    return Opacity(
      opacity: 1 - dismissProgress * 0.55,
      child: Transform.translate(
        offset: Offset(0, _dragY),
        child: Transform.scale(
          scale: 1 + liftProgress * 0.035,
          alignment: Alignment.bottomCenter,
          child: pill,
        ),
      ),
    );
  }
}

class _MiniProgressBar extends ConsumerWidget {
  final HookTheme theme;
  const _MiniProgressBar({required this.theme});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final position = ref.watch(positionStreamProvider).valueOrNull;
    final duration = ref.watch(durationStreamProvider).valueOrNull;
    final total = duration?.inMilliseconds ?? 0;
    final value = total > 0 && position != null
        ? (position.inMilliseconds / total).clamp(0.0, 1.0)
        : 0.0;
    return ClipRRect(
      borderRadius: HookRadius.pillAll,
      child: LinearProgressIndicator(
        value: value,
        minHeight: 3,
        color: theme.colors.accent,
        backgroundColor: theme.colors.textPrimary.withValues(alpha: 0.12),
      ),
    );
  }
}
