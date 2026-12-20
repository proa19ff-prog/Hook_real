import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/dynamic_shader_background.dart';
import '../data/audio_player_service.dart';
import 'equalizer_sheet.dart';
import 'player_state_provider.dart';

/// Opens the playback speed & pitch adjustment bottom sheet.
void showSpeedPitchSheet(
  BuildContext context, {
  required HookTheme theme,
  required AudioPlayerService service,
}) {
  final strings = AppLocalizations.of(context);
  var speed = 1.0;
  var pitch = 1.0;

  showModalBottomSheet<void>(
    context: context,
    backgroundColor: theme.colors.surface,
    showDragHandle: false,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(theme.styling.borderRadius + 4),
      ),
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (context, setModalState) => Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.colors.textSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              strings.speedAndPitch,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: theme.colors.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  strings.speedValue(speed.toStringAsFixed(2)),
                  style: TextStyle(color: theme.colors.textSecondary),
                ),
                TextButton(
                  onPressed: () {
                    setModalState(() => speed = 1.0);
                    service.setSpeed(1.0);
                  },
                  child: Text(strings.reset),
                ),
              ],
            ),
            Slider(
              value: speed,
              min: 0.5,
              max: 2.0,
              divisions: 15,
              activeColor: theme.colors.primary,
              inactiveColor: theme.colors.border,
              onChanged: (val) {
                setModalState(() => speed = val);
                service.setSpeed(val);
              },
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  strings.pitchValue(pitch.toStringAsFixed(2)),
                  style: TextStyle(color: theme.colors.textSecondary),
                ),
                TextButton(
                  onPressed: () {
                    setModalState(() => pitch = 1.0);
                    service.setPitch(1.0);
                  },
                  child: Text(strings.reset),
                ),
              ],
            ),
            Slider(
              value: pitch,
              min: 0.5,
              max: 1.5,
              divisions: 10,
              activeColor: theme.colors.accent,
              inactiveColor: theme.colors.border,
              onChanged: (val) {
                setModalState(() => pitch = val);
                service.setPitch(val);
              },
            ),
          ],
        ),
      ),
    ),
  );
}

class PlaybackControls extends ConsumerWidget {
  final HookTheme theme;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  const PlaybackControls({
    super.key,
    required this.theme,
    this.onNext,
    this.onPrevious,
  });

  String _formatDuration(Duration? d) {
    if (d == null) return '0:00';
    final minutes = d.inMinutes;
    final seconds = d.inSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  bool _isShuffle(AudioPlayerService service) {
    try {
      return service.isShuffle;
    } on UnimplementedError {
      return false;
    }
  }

  PlayerLoopMode _loopMode(AudioPlayerService service) {
    try {
      return service.loopMode;
    } on UnimplementedError {
      return PlayerLoopMode.off;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playerService = ref.watch(audioPlayerServiceProvider);
    ref.watch(queueChangesProvider);
    final isPlaying = ref.watch(isPlayingProvider);
    final isLoading = ref.watch(isTrackLoadingProvider);
    final strings = AppLocalizations.of(context);

    final ambient = AmbientThemeScope.of(context);
    final textPrimary = ambient?.textPrimary ?? theme.colors.textPrimary;
    final textSecondary = ambient?.textSecondary ?? theme.colors.textSecondary;
    final shuffleOn = _isShuffle(playerService);
    final loopMode = _loopMode(playerService);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _SeekBar(theme: theme, formatDuration: _formatDuration),

        const SizedBox(height: HookSpace.md),

        // BitChord-style clean transport row with subtle audio effects menu
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _ControlButton(
              tooltip: strings.shuffle,
              icon: HookIcons.shuffle,
              size: 19,
              color: shuffleOn
                  ? theme.colors.accent
                  : textSecondary.withValues(alpha: 0.78),
              onTap: playerService.toggleShuffle,
            ),

            _ControlButton(
              tooltip: strings.previousTrack,
              icon: HookIcons.previous,
              size: 32,
              color: textPrimary,
              onTap: onPrevious ?? playerService.previous,
            ),

            // Large bare glyph with subtle tap scale (Apple Music / BitChord signature)
            HookTapScale(
              scaleDown: 0.88,
              child: SizedBox(
                width: 60,
                height: 60,
                child: isLoading
                    ? Center(
                        child: SizedBox(
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: textPrimary,
                          ),
                        ),
                      )
                    : IconButton(
                        tooltip: isPlaying ? strings.pause : strings.play,
                        iconSize: 44,
                        icon: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            isPlaying ? HookIcons.pause : HookIcons.play,
                            key: ValueKey(isPlaying),
                            color: textPrimary,
                            size: 44,
                          ),
                        ),
                        onPressed: () {
                          HookHaptics.impact();
                          playerService.togglePlayPause();
                        },
                      ),
              ),
            ),

            _ControlButton(
              tooltip: strings.next,
              icon: HookIcons.next,
              size: 32,
              color: textPrimary,
              onTap: onNext ?? playerService.next,
            ),

            _ControlButton(
              tooltip: strings.repeatPlayback,
              icon: loopMode == PlayerLoopMode.one
                  ? HookIcons.repeatOne
                  : HookIcons.repeat,
              size: 19,
              color: loopMode != PlayerLoopMode.off
                  ? theme.colors.accent
                  : textSecondary.withValues(alpha: 0.78),
              onTap: playerService.toggleLoopMode,
            ),

            PopupMenuButton<String>(
              tooltip: strings.audioControls,
              padding: EdgeInsets.zero,
              icon: Icon(
                HookIcons.mixer,
                color: textSecondary.withValues(alpha: 0.78),
                size: 19,
              ),
              color: theme.colors.surface,
              onSelected: (value) {
                if (value == 'equalizer') {
                  showEqualizerSheet(
                    context,
                    theme: theme,
                    controller: playerService.equalizer,
                  );
                } else if (value == 'speed') {
                  showSpeedPitchSheet(
                    context,
                    theme: theme,
                    service: playerService,
                  );
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'equalizer',
                  child: Row(
                    children: [
                      Icon(
                        HookIcons.mixer,
                        size: 18,
                        color: theme.colors.textSecondary,
                      ),
                      const SizedBox(width: HookSpace.md),
                      Text(strings.equalizer),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'speed',
                  child: Row(
                    children: [
                      Icon(
                        HookIcons.time,
                        size: 18,
                        color: theme.colors.textSecondary,
                      ),
                      const SizedBox(width: HookSpace.md),
                      Text(strings.speedAndPitch),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

/// Reusable circular control button with splash and optional tooltip.
class _ControlButton extends StatelessWidget {
  final IconData icon;
  final double size;
  final Color color;
  final String? tooltip;
  final VoidCallback? onTap;

  const _ControlButton({
    required this.icon,
    required this.size,
    required this.color,
    this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final button = HookTapScale(
      scaleDown: 0.88,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap == null
              ? null
              : () {
                  HookHaptics.tap();
                  onTap!();
                },
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Icon(icon, color: color, size: size),
          ),
        ),
      ),
    );
    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// BitChord-inspired slim scrubber: thin rounded bar at rest, thickens while
/// scrubbing with minimal thumb clutter and elapsed / remaining timecodes.
class _SeekBar extends ConsumerStatefulWidget {
  final HookTheme theme;
  final String Function(Duration?) formatDuration;

  const _SeekBar({required this.theme, required this.formatDuration});

  @override
  ConsumerState<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends ConsumerState<_SeekBar> {
  double? _dragValue;
  bool _showRemaining = true;

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final position =
        ref.watch(positionStreamProvider).valueOrNull ?? Duration.zero;
    final duration =
        ref.watch(durationStreamProvider).valueOrNull ?? Duration.zero;

    final totalMs = duration.inMilliseconds.toDouble();
    final sliderVal =
        _dragValue ??
        (totalMs > 0
            ? position.inMilliseconds.toDouble().clamp(0.0, totalMs)
            : 0.0);
    final shownPosition = Duration(milliseconds: sliderVal.toInt());
    final remaining = (duration - shownPosition).isNegative
        ? Duration.zero
        : duration - shownPosition;

    final ambient = AmbientThemeScope.of(context);
    final isLight = ambient?.isLight ?? !theme.isDark;
    final textPrimary = ambient?.textPrimary ?? theme.colors.textPrimary;
    final textSecondary = ambient?.textSecondary ?? theme.colors.textSecondary;
    final activeTrack = isLight
        ? const Color(0xFF141419).withValues(alpha: 0.9)
        : Colors.white.withValues(alpha: 0.92);
    final inactiveTrack = isLight
        ? Colors.black.withValues(alpha: 0.16)
        : Colors.white.withValues(alpha: 0.24);
    final dragging = _dragValue != null;

    final timeStyle = TextStyle(
      color: textSecondary.withValues(alpha: 0.85),
      fontSize: HookType.caption,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 5,
            trackShape: HookThinTrackShape(activeBoost: dragging ? 3.5 : 0),
            thumbShape: RoundSliderThumbShape(
              enabledThumbRadius: dragging ? 6.5 : 0,
              disabledThumbRadius: 0,
              elevation: dragging ? 3 : 0,
            ),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
            activeTrackColor: activeTrack,
            inactiveTrackColor: inactiveTrack,
            thumbColor: textPrimary,
            overlayColor: textPrimary.withValues(alpha: 0.12),
          ),
          child: Slider(
            value: sliderVal,
            min: 0.0,
            max: totalMs > 0 ? totalMs : 1.0,
            onChanged: totalMs > 0
                ? (val) => setState(() => _dragValue = val)
                : null,
            onChangeEnd: (val) {
              HookHaptics.tap();
              ref
                  .read(audioPlayerServiceProvider)
                  .seek(Duration(milliseconds: val.toInt()));
              setState(() => _dragValue = null);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: HookSpace.md),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    setState(() => _showRemaining = !_showRemaining),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    widget.formatDuration(shownPosition),
                    style: timeStyle,
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () =>
                    setState(() => _showRemaining = !_showRemaining),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    _showRemaining && totalMs > 0
                        ? '-${widget.formatDuration(remaining)}'
                        : widget.formatDuration(duration),
                    style: timeStyle,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
