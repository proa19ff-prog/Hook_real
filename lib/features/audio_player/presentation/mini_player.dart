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
class MiniPlayer extends ConsumerWidget {
  final HookTheme theme;
  const MiniPlayer({super.key, required this.theme});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(currentTrackProvider);
    if (track == null) return const SizedBox.shrink();
    final service = ref.watch(audioPlayerServiceProvider);
    final playing = ref.watch(isPlayingProvider);
    final loading = ref.watch(isTrackLoadingProvider);
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final isLight = !theme.isDark;

    void openFullscreen() {
      Navigator.of(context).push(
        PageRouteBuilder<void>(
          pageBuilder: (_, __, ___) => FullscreenPlayer(theme: theme),
          transitionDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : HookMotion.slow,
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
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.md + 2,
        0,
        HookSpace.md + 2,
        HookSpace.sm,
      ),
      child: GestureDetector(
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
        child: HookTapScale(
          scaleDown: 0.985,
          onTap: openFullscreen,
          child: HookGlassContainer(
            theme: theme,
            borderRadius: HookRadius.lgAll,
            blurSigma: 24,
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
                                fontSize: HookType.bodySmall,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              loading ? strings.loading : track.artist,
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
                                child: IconButton(
                                  padding: EdgeInsets.zero,
                                  tooltip:
                                      playing ? strings.pause : strings.play,
                                  icon: Icon(
                                    playing ? HookIcons.pause : HookIcons.play,
                                    color: colors.textPrimary,
                                    size: 26,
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
                  child: _MiniProgressBar(theme: theme),
                ),
              ],
            ),
          ),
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
        minHeight: 2,
        color: theme.colors.textPrimary.withValues(alpha: 0.85),
        backgroundColor: theme.colors.textPrimary.withValues(alpha: 0.12),
      ),
    );
  }
}
