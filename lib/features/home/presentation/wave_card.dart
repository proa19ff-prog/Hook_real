import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../artwork/artwork_service.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';

Color _waveSurfaceAccent(Color source) {
  final hsl = HSLColor.fromColor(source);
  return hsl.withLightness(hsl.lightness.clamp(0.10, 0.20)).toColor();
}

/// One playback target, with the seed's cover as the label of the record.
class WaveCard extends ConsumerStatefulWidget {
  const WaveCard({
    super.key,
    required this.theme,
    required this.seed,
    required this.onOpenSearch,
  });

  final HookTheme theme;
  final MediaTrack? seed;
  final VoidCallback onOpenSearch;

  @override
  ConsumerState<WaveCard> createState() => _WaveCardState();
}

class _WaveCardState extends ConsumerState<WaveCard> {
  bool _picking = false;

  Future<void> _toggle(bool active) async {
    HookHaptics.tap();
    final seed = widget.seed;
    if (active) {
      await ref.read(audioPlayerServiceProvider).togglePlayPause();
    } else if (seed != null) {
      await ref.read(queueProvider.notifier).startWave(seed);
    } else {
      setState(() => _picking = true);
      try {
        await ref.read(queueProvider.notifier).playRandom();
        if (mounted &&
            ref.read(currentTrackProvider) == null &&
            ref.read(playbackErrorProvider).valueOrNull == null) {
          final strings = AppLocalizations.of(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(strings.mixFailed),
              action: SnackBarAction(
                label: strings.search,
                onPressed: widget.onOpenSearch,
              ),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _picking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final track = widget.seed;
    final active = ref.watch(waveActiveProvider) && track != null;
    final loading = _picking || (active && ref.watch(isTrackLoadingProvider));
    final playing = active && ref.watch(isPlayingProvider);
    final action = loading
        ? strings.loading
        : playing
        ? strings.pause
        : strings.listen;
    final subtitle = track == null
        ? strings.homeWaveEmptyTitle
        : active
        ? '${track.artist} · ${track.title}'
        : strings.continuationAfter(
            ArtworkService.splitArtists(track.artist).firstOrNull ??
                track.artist,
          );
    final colors = widget.theme.colors;
    // Keep the label legible on both light and dark custom accents.
    final accent = Color.lerp(colors.accent, Colors.white, 0.18)!;
    // Keep white card copy legible when a custom theme uses a pale accent.
    final surfaceAccent = _waveSurfaceAccent(colors.accent);
    final ink = HookColors.inkOn(accent);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final compact = width / scale < 280;
          final disc = math.min(width * 0.54, 248.0);
          final inset = compact ? 20.0 : disc * 0.81;
          return ClipRRect(
            borderRadius: HookRadius.xlAll,
            child: DecoratedBox(
              key: const ValueKey('wave-card-background'),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: rtl ? Alignment.topRight : Alignment.topLeft,
                  end: rtl ? Alignment.bottomLeft : Alignment.bottomRight,
                  colors: [
                    Color.lerp(const Color(0xFF101012), accent, 0.08)!,
                  Color.lerp(const Color(0xFF101012), surfaceAccent, 0.22)!,
                  surfaceAccent,
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
              child: Stack(
                alignment: AlignmentDirectional.centerStart,
                children: [
                  if (!compact)
                    PositionedDirectional(
                      end: -disc * 0.20,
                      child: _Record(
                        diameter: disc,
                        track: track,
                        accent: accent,
                        playing: playing && !loading,
                      ),
                    ),
                  ExcludeSemantics(
                    child: Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        20,
                        20,
                        inset,
                        18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            strings.waveName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              height: 1.12,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.8,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            subtitle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xE6FFFFFF),
                              fontSize: HookType.bodySmall,
                              height: 1.3,
                            ),
                          ),
                          const SizedBox(height: 22),
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: accent,
                              shape: const StadiumBorder(),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 11,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (loading)
                                    SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: ink,
                                      ),
                                    )
                                  else
                                    Icon(
                                      playing
                                          ? HookIcons.pause
                                          : HookIcons.play,
                                      color: ink,
                                      size: 18,
                                    ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      action,
                                      style: TextStyle(
                                        color: ink,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: const ValueKey('home-wave-button'),
                        onTap: loading ? null : () => _toggle(active),
                        child: Semantics(
                          button: true,
                          enabled: !loading,
                          label:
                              '${strings.waveName}. $subtitle. ${track == null && !loading ? strings.randomPick : action}',
                          liveRegion: loading,
                        ),
                      ),
                    ),
                  ),
                  if (track == null)
                    PositionedDirectional(
                      bottom: 14,
                      end: 14,
                      child: IconButton.filled(
                        tooltip: strings.chooseTrack,
                        onPressed: widget.onOpenSearch,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black87,
                        ),
                        icon: const Icon(
                          HookIcons.search,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Record extends StatelessWidget {
  const _Record({
    required this.diameter,
    required this.track,
    required this.accent,
    required this.playing,
  });

  final double diameter;
  final MediaTrack? track;
  final Color accent;
  final bool playing;

  @override
  Widget build(BuildContext context) {
    final track = this.track;
    final label = diameter * 0.47;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: diameter,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _VinylPainter(accent)),
              ),
            ),
            AnimatedRotation(
              turns: playing ? 0.045 : 0,
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : HookMotion.slower,
              curve: HookMotion.enter,
              child: RepaintBoundary(
                child: ClipOval(
                  child: track == null
                      ? Container(
                          width: label,
                          height: label,
                          color: accent,
                          padding: EdgeInsets.all(label * 0.2),
                          child: Image.asset(
                            'assets/icons/app_mark.png',
                            color: Colors.black87,
                          ),
                        )
                      : TrackArtwork(
                          url: track.artworkUrl,
                          title: track.title,
                          artist: track.artist,
                          duration: track.duration,
                          size: label,
                          placeholderColor: accent,
                          iconColor: Colors.black,
                        ),
                ),
              ),
            ),
            if (track != null)
              const DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black,
                  shape: BoxShape.circle,
                  border: Border.fromBorderSide(
                    BorderSide(color: Colors.white54),
                  ),
                ),
                child: SizedBox.square(dimension: 7),
              ),
          ],
        ),
      ),
    );
  }
}

/// The reflection stays fixed under the light as the label turns.
class _VinylPainter extends CustomPainter {
  const _VinylPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final shine = Color.lerp(const Color(0xFF44444B), accent, 0.18)!;
    const dark = Color(0xFF09090B);
    final face = Paint()
      ..shader = SweepGradient(
        transform: const GradientRotation(-0.3),
        colors: [dark, shine, dark, dark, shine, dark, dark],
        stops: const [0, 0.18, 0.29, 0.54, 0.68, 0.8, 1],
      ).createShader(Offset.zero & size);
    canvas.drawCircle(center, radius, face);
    final groove = Paint()..style = PaintingStyle.stroke;
    for (var i = 0; i < 32; i++) {
      groove
        ..strokeWidth = i % 8 == 0 ? 1.2 : 0.5
        ..color = i % 8 == 0
            ? Colors.black54
            : Colors.white.withValues(alpha: 0.13);
      canvas.drawCircle(center, radius * (0.50 + i * 0.015), groove);
    }
    groove
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: 0.65);
    canvas.drawCircle(center, radius - 1, groove);
    canvas.drawCircle(center, radius * 0.47, groove);
  }

  @override
  bool shouldRepaint(_VinylPainter oldDelegate) => oldDelegate.accent != accent;
}
