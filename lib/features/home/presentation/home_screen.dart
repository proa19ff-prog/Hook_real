import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../artwork/artwork_service.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../extractor/artist_identity.dart';
import '../../extractor/models/media_track.dart';
import '../../import/presentation/import_bottom_sheet.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/playlist_detail_screen.dart';
import '../../search/presentation/artist_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../recognition/recognition_screen.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/playlist_artwork.dart';
import '../../theme_engine/presentation/track_artwork.dart';

class HomeScreen extends ConsumerWidget {
  final HookTheme theme;
  final VoidCallback onOpenSearch;

  const HomeScreen({
    super.key,
    required this.theme,
    required this.onOpenSearch,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final favorites = ref.watch(favoritesProvider);
    final history = ref.watch(historyProvider);
    final playlists = ref.watch(playlistsProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    final seen = <String>{};
    final recent =
        [if (currentTrack != null) currentTrack, ...history, ...favorites]
            .where((track) => seen.add('${track.source.name}:${track.id}'))
            .take(8)
            .toList();
    final totalPlaylistTracks = playlists.values.fold<int>(
      0,
      (sum, tracks) => sum + tracks.length,
    );
    final isNewcomer =
        favorites.isEmpty &&
        history.isEmpty &&
        playlists.isEmpty &&
        currentTrack == null;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            // Reading width on a phone; a wide window gets more room without
            // stretching a single column of track rows to 1400px.
            constraints: const BoxConstraints(
              maxWidth: HookBreakpoints.readingMax,
            ),
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HookSpace.xl,
                      HookSpace.lg,
                      HookSpace.md,
                      HookSpace.lg,
                    ),
                    child: Row(
                      children: [
                        Image.asset(
                          'assets/icons/app_mark.png',
                          width: 28,
                          height: 36,
                          color: colors.textPrimary,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(width: HookSpace.sm),
                        Expanded(
                          child: Text(
                            'Hook',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: HookType.display,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
                        if (defaultTargetPlatform == TargetPlatform.android)
                          HookGlassCircleButton(
                            key: const ValueKey('home-recognition-button'),
                            tooltip: strings.recognizeMusic,
                            icon: HookIcons.mic,
                            color: colors.textPrimary,
                            fillColor: colors.surface.withValues(alpha: 0.72),
                            borderColor: colors.border.withValues(alpha: 0.6),
                            diameter: 44,
                            iconSize: 21,
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const RecognitionScreen(),
                              ),
                            ),
                          ),
                        const SizedBox(width: HookSpace.sm),
                        // One way into settings. The theme editor used to sit
                        // beside it as a second identical-looking gear, which
                        // nobody could tell apart; it now lives inside
                        // settings, where the rest of the appearance options
                        // already are.
                        HookGlassCircleButton(
                          key: const ValueKey('home-settings-button'),
                          tooltip: strings.settings,
                          icon: HookIcons.settings,
                          color: colors.textPrimary,
                          fillColor: colors.surface.withValues(alpha: 0.72),
                          borderColor: colors.border.withValues(alpha: 0.6),
                          diameter: 44,
                          iconSize: 20,
                          onPressed: () => Navigator.of(context).push(
                            PageRouteBuilder<void>(
                              pageBuilder: (_, __, ___) =>
                                  const SettingsScreen(),
                              transitionDuration:
                                  MediaQuery.disableAnimationsOf(context)
                                  ? Duration.zero
                                  : HookMotion.base,
                              transitionsBuilder: (_, animation, __, child) =>
                                  FadeTransition(
                                    opacity: CurvedAnimation(
                                      parent: animation,
                                      curve: HookMotion.enter,
                                    ),
                                    child: child,
                                  ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: _ContinueListeningCard(theme: theme)),
                const SliverToBoxAdapter(child: _ResumeCard()),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: HookSpace.xl,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: HookTapScale(
                            scaleDown: 0.98,
                            child: HookGlassContainer(
                              theme: theme,
                              borderRadius: HookRadius.pillAll,
                              blurSigma: 0,
                              fillColor: colors.surface.withValues(alpha: 0.72),
                              borderColor: colors.border.withValues(
                                alpha: 0.55,
                              ),
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: HookRadius.pillAll,
                                  onTap: onOpenSearch,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: HookSpace.lg,
                                      vertical: 14,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          HookIcons.search,
                                          color: colors.textSecondary,
                                          size: 20,
                                        ),
                                        const SizedBox(width: HookSpace.md),
                                        Expanded(
                                          child: Text(
                                            strings.homeSearchHint,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: colors.textSecondary,
                                              fontSize: HookType.body,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: HookSpace.sm),
                        _HomeRandomButton(theme: theme),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: _WaveField(
                    seed: recent.firstOrNull,
                    onOpenSearch: onOpenSearch,
                  ),
                ),
                if (recent.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _SectionHeading(
                      title: strings.onYourAir,
                      detail: strings.recentSignals(recent.length),
                      theme: theme,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height:
                          144 +
                          MediaQuery.textScalerOf(context).scale(14) * 3.6,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: HookSpace.xl,
                        ),
                        itemCount: recent.length,
                        separatorBuilder: (_, __) =>
                            const SizedBox(width: HookSpace.lg),
                        itemBuilder: (context, index) {
                          final track = recent[index];
                          return SizedBox(
                            width: 144,
                            child: HookTapScale(
                              scaleDown: 0.96,
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  borderRadius: HookRadius.mdAll,
                                  onTap: () => ref
                                      .read(queueProvider.notifier)
                                      .playQueue(recent, startIndex: index),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        decoration: BoxDecoration(
                                          borderRadius: HookRadius.mdAll,
                                          border: Border.all(
                                            color: colors.border.withValues(
                                              alpha: 0.55,
                                            ),
                                            width: 0.65,
                                          ),
                                        ),
                                        child: TrackArtwork(
                                          url: track.artworkUrl,
                                          artist: track.artist,
                                          title: track.title,
                                          duration: track.duration,
                                          size: 144,
                                          borderRadius: HookRadius.mdAll,
                                          placeholderColor: colors.surface,
                                          iconColor: colors.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: HookSpace.sm),
                                      Text(
                                        track.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: colors.textPrimary,
                                          fontSize: HookType.body,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: HookSpace.hair),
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
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
                SliverToBoxAdapter(child: _YourArtistsStrip(theme: theme)),
                if (playlists.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: _SectionHeading(
                      title: strings.playlists,
                      detail: strings.tracksCount(totalPlaylistTracks),
                      theme: theme,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _HomePlaylistsStrip(
                      theme: theme,
                      playlists: playlists,
                    ),
                  ),
                ],
                if (isNewcomer)
                  SliverToBoxAdapter(
                    child: _GettingStartedSection(
                      theme: theme,
                      onOpenSearch: onOpenSearch,
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: _SectionHeading(
                      title: favorites.isEmpty
                          ? strings.collectionWaiting
                          : strings.saved,
                      detail: favorites.isEmpty
                          ? strings.collectionEmptyDetail
                          : strings.tracksCount(favorites.length),
                      theme: theme,
                    ),
                  ),
                  if (favorites.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HookSpace.xl,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              strings.favoriteWaveHint,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: HookType.body,
                                height: 1.5,
                              ),
                            ),
                            const SizedBox(height: HookSpace.lg),
                            OutlinedButton.icon(
                              onPressed: onOpenSearch,
                              icon: const Icon(HookIcons.search, size: 20),
                              label: Text(strings.openSearch),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: math.min(favorites.length, 6),
                      itemBuilder: (context, index) => SpotifyTrackTile(
                        theme: theme,
                        track: favorites[index],
                        padding: const EdgeInsets.symmetric(
                          horizontal: HookSpace.xl,
                          vertical: HookSpace.sm,
                        ),
                        onTap: () => ref
                            .read(queueProvider.notifier)
                            .playQueue(favorites, startIndex: index),
                      ),
                    ),
                ],
                const SliverToBoxAdapter(
                  child: SizedBox(height: HookSpace.xxl),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WaveField extends ConsumerWidget {
  final MediaTrack? seed;
  final VoidCallback onOpenSearch;

  const _WaveField({required this.seed, required this.onOpenSearch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final active =
        ref.watch(waveActiveProvider) &&
        ref.watch(currentTrackProvider) != null;
    final playing = active && ref.watch(isPlayingProvider);
    final loading = ref.watch(isTrackLoadingProvider);
    final track = seed;
    final label = loading
        ? strings.loading
        : playing
        ? strings.pause
        : track == null
        ? strings.randomPick
        : active
        ? strings.continueWave
        : strings.startWave;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.xl,
        HookSpace.lg,
        HookSpace.xl,
        0,
      ),
      child: Material(
        color: const Color(0xFF101A3B),
        borderRadius: HookRadius.xlAll,
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF362E89), Color(0xFF142450), Color(0xFF0A4357)],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HookSpace.xl,
                  HookSpace.xl,
                  HookSpace.xl,
                  HookSpace.xs,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.waveName,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        fontSize: 26,
                        height: 1.12,
                        letterSpacing: -0.75,
                      ),
                    ),
                    const SizedBox(height: HookSpace.xs),
                    Text(
                      track == null
                          ? strings.homeWaveEmptyTitle
                          : active
                          ? '${track.artist} · ${track.title}'
                          : strings.continuationAfter(track.artist),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFDCDEFA),
                        fontSize: HookType.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              WaveRibbon(
                color: const Color(0xFF73F9E2),
                animate: playing && !loading,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  HookSpace.xl,
                  HookSpace.xs,
                  HookSpace.xl,
                  HookSpace.xl,
                ),
                child: Row(
                  children: [
                    Flexible(
                      child: FilledButton.icon(
                        key: const ValueKey('home-wave-button'),
                        onPressed: loading
                            ? null
                            : () {
                                HookHaptics.tap();
                                if (active) {
                                  ref
                                      .read(audioPlayerServiceProvider)
                                      .togglePlayPause();
                                } else if (track != null) {
                                  ref
                                      .read(queueProvider.notifier)
                                      .startWave(track);
                                } else {
                                  ref.read(queueProvider.notifier).playRandom();
                                }
                              },
                        icon: loading
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                playing ? HookIcons.pause : HookIcons.play,
                                size: 20,
                              ),
                        label: Text(label),
                        style: FilledButton.styleFrom(
                          foregroundColor: const Color(0xFF121939),
                          backgroundColor: Colors.white,
                          disabledForegroundColor: Colors.white,
                          disabledBackgroundColor: Colors.white24,
                          minimumSize: const Size(48, 48),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                    if (track == null) ...[
                      const SizedBox(width: HookSpace.sm),
                      IconButton(
                        tooltip: strings.chooseTrack,
                        onPressed: onOpenSearch,
                        icon: const Icon(HookIcons.search, color: Colors.white),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class WaveRibbon extends StatefulWidget {
  const WaveRibbon({super.key, required this.color, required this.animate});
  final Color color;
  final bool animate;

  @override
  State<WaveRibbon> createState() => _WaveRibbonState();
}

class _WaveRibbonState extends State<WaveRibbon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  void _updateMotion() {
    final enabled =
        widget.animate &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (enabled && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!enabled) {
      _motion.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updateMotion();
  }

  @override
  void didUpdateWidget(covariant WaveRibbon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateMotion();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: SizedBox(
        height: 84,
        width: double.infinity,
        child: CustomPaint(painter: _WavePainter(_motion, widget.color)),
      ),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.motion, this.color) : super(repaint: motion);
  final Animation<double> motion;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final phase = motion.value * math.pi * 2;
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..shader = LinearGradient(
        colors: [const Color(0xFFA48AFF), const Color(0xFF70AEFF), color],
      ).createShader(Offset.zero & size);
    for (var i = 0; i < 26; i++) {
      final t = i / 25;
      final lift = math.sin(phase + t * 2.5) * 0.14;
      final path = Path()
        ..moveTo(-2, h * (0.25 + 0.65 * t))
        ..cubicTo(
          w * 0.24,
          h * (1.3 - t + lift),
          w * 0.29,
          h * (-0.62 + 1.45 * t + lift),
          w * 0.51,
          h * (0.49 + 0.19 * t),
        )
        ..cubicTo(
          w * 0.73,
          h * (1.6 - 1.07 * t - lift),
          w * 0.80,
          h * (-0.64 + t - lift),
          w + 2,
          h * (0.54 + 0.4 * t),
        );
      paint.color = Colors.white.withValues(alpha: 0.27 + t * 0.68);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.motion != motion;
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    required this.detail,
    required this.theme,
  });
  final String title;
  final String? detail;
  final HookTheme theme;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      HookSpace.xl,
      HookSpace.xxl + HookSpace.xs,
      HookSpace.xl,
      HookSpace.lg,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            color: theme.colors.textPrimary,
            fontSize: HookType.title,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
        if (detail != null && detail!.isNotEmpty) ...[
          const SizedBox(height: HookSpace.xs),
          Text(
            detail!,
            style: TextStyle(
              color: theme.colors.textSecondary,
              fontSize: HookType.bodySmall,
            ),
          ),
        ],
      ],
    ),
  );
}

String _clockLabel(Duration duration) {
  final total = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = (total % 60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

/// One-tap way back into whatever was playing on this device before the app
/// was closed. Unlike [_ResumeCard] (which mirrors another device), it reads
/// the local snapshot written while a track plays.
class _ContinueListeningCard extends ConsumerWidget {
  final HookTheme theme;
  const _ContinueListeningCard({required this.theme});

  static const _maxAge = Duration(days: 30);
  static const _minPosition = Duration(seconds: 3);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(currentTrackProvider) != null) {
      return const SizedBox.shrink();
    }
    final state = ref.watch(resumeStateProvider).valueOrNull;
    if (state == null) return const SizedBox.shrink();
    final device = state['device'];
    final at = state['at'];
    final positionMs = state['positionMs'];
    final trackJson = state['track'];
    if (device is! String ||
        at is! num ||
        positionMs is! num ||
        trackJson is! Map) {
      return const SizedBox.shrink();
    }
    if (device != Platform.localHostname) return const SizedBox.shrink();
    final age = DateTime.now().millisecondsSinceEpoch - at;
    if (age < 0 || age > _maxAge.inMilliseconds) {
      return const SizedBox.shrink();
    }
    if (positionMs < _minPosition.inMilliseconds) {
      return const SizedBox.shrink();
    }
    final MediaTrack track;
    try {
      track = MediaTrack.fromJson(Map<String, dynamic>.from(trackJson));
    } catch (_) {
      return const SizedBox.shrink();
    }
    final durationMs = track.duration.inMilliseconds;
    if (durationMs <= 0 || positionMs >= durationMs * 0.95) {
      return const SizedBox.shrink();
    }

    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final position = Duration(milliseconds: positionMs.round());
    final remaining = Duration(milliseconds: (durationMs - positionMs).round());
    final progress = (positionMs / durationMs).clamp(0.0, 1.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.xl,
        0,
        HookSpace.xl,
        HookSpace.lg,
      ),
      child: HookTapScale(
        scaleDown: 0.985,
        child: Material(
          color: colors.raised,
          borderRadius: HookRadius.lgAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('home-continue-card'),
            onTap: () async {
              HookHaptics.tap();
              await ref.read(queueProvider.notifier).playTrack(track);
              await ref.read(audioPlayerServiceProvider).seek(position);
            },
            child: Padding(
              padding: const EdgeInsets.all(HookSpace.md),
              child: Row(
                children: [
                  TrackArtwork(
                    url: track.artworkUrl,
                    artist: track.artist,
                    title: track.title,
                    duration: track.duration,
                    size: 56,
                    borderRadius: HookRadius.smAll,
                    placeholderColor: colors.surface,
                    iconColor: colors.textSecondary,
                  ),
                  const SizedBox(width: HookSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.continueListening,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.primary,
                            fontSize: HookType.label,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: HookType.body,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          track.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: HookType.label,
                          ),
                        ),
                        const SizedBox(height: HookSpace.sm),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 3,
                            color: colors.accent,
                            backgroundColor: colors.border.withValues(
                              alpha: 0.35,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Text(
                              _clockLabel(position),
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: HookType.caption,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '-${_clockLabel(remaining)}',
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: HookType.caption,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: HookSpace.md),
                  Container(
                    width: 42,
                    height: 42,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.textPrimary.withValues(alpha: 0.08),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      HookIcons.play,
                      size: 22,
                      color: colors.textPrimary,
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

class _ArtistEntry {
  _ArtistEntry(this.name, this.track);
  final String name;
  final MediaTrack track;
  int count = 0;
  String artworkUrl = '';
}

/// Horizontal row of the performers the listener actually plays, built from
/// favorites and history (no network call on build). Tapping opens the artist
/// page, or the collaborator picker when a credit line lists several people.
class _YourArtistsStrip extends ConsumerWidget {
  final HookTheme theme;
  const _YourArtistsStrip({required this.theme});

  List<_ArtistEntry> _collect(
    List<MediaTrack> favorites,
    List<MediaTrack> history,
  ) {
    final entries = <String, _ArtistEntry>{};
    void addTracks(List<MediaTrack> tracks, int weight) {
      for (final track in tracks) {
        final credits = ArtistIdentity.credits(track.artist);
        final names = credits.isEmpty ? [track.artist.trim()] : credits;
        final art =
            ArtworkService.instance.displayUrl(
              track.artworkUrl,
              artist: track.artist,
              title: track.title,
            ) ??
            track.artworkUrl;
        for (final name in names) {
          final clean = name.trim();
          if (clean.isEmpty) continue;
          final key = ArtistIdentity.artistKey(clean);
          if (key.isEmpty) continue;
          final entry = entries.putIfAbsent(
            key,
            () => _ArtistEntry(clean, track),
          );
          entry.count += weight;
          if (entry.artworkUrl.isEmpty && art.isNotEmpty) {
            entry.artworkUrl = art;
          }
        }
      }
    }

    addTracks(favorites, 2);
    addTracks(history, 1);
    final list = entries.values.toList()
      ..sort((a, b) {
        final byCount = b.count.compareTo(a.count);
        if (byCount != 0) return byCount;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list.take(10).toList();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorites = ref.watch(favoritesProvider);
    final history = ref.watch(historyProvider);
    if (favorites.isEmpty && history.isEmpty) {
      return const SizedBox.shrink();
    }
    final artists = _collect(favorites, history);
    if (artists.isEmpty) return const SizedBox.shrink();
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          title: strings.homeYourArtists,
          detail: null,
          theme: theme,
        ),
        SizedBox(
          height: 98 + MediaQuery.textScalerOf(context).scale(14),
          child: ListView.separated(
            key: const ValueKey('home-artists-strip'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: HookSpace.xl),
            itemCount: artists.length,
            separatorBuilder: (_, __) => const SizedBox(width: HookSpace.md),
            itemBuilder: (context, index) {
              final artist = artists[index];
              return SizedBox(
                width: 82,
                child: HookTapScale(
                  scaleDown: 0.95,
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        HookHaptics.tap();
                        if (ArtworkService.splitArtists(artist.name).length >
                            1) {
                          showArtistPickerOrOpen(
                            context,
                            theme,
                            artist.name,
                            artistId: ytArtistIdOf(artist.track),
                          );
                        } else {
                          openArtistScreen(
                            context,
                            theme,
                            artist.name,
                            browseId: ytPrimaryArtistIdFor(
                              artist.track,
                              artist.name,
                            ),
                            initialArtworkUrl: artist.artworkUrl,
                          );
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(2),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.border.withValues(alpha: 0.55),
                                  width: 0.8,
                                ),
                              ),
                              child: TrackArtwork(
                                url: artist.artworkUrl,
                                artist: artist.name,
                                title: artist.name,
                                duration: Duration.zero,
                                size: 68,
                                borderRadius: BorderRadius.circular(34),
                                placeholderColor: colors.surface,
                                iconColor: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: HookSpace.xs + 2),
                            Text(
                              artist.name,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: HookType.label,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HomePlaylistsStrip extends StatelessWidget {
  final HookTheme theme;
  final Map<String, List<MediaTrack>> playlists;
  const _HomePlaylistsStrip({required this.theme, required this.playlists});

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final entries = playlists.entries.take(8).toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 158 + MediaQuery.textScalerOf(context).scale(28),
      child: ListView.separated(
        key: const ValueKey('home-playlists-strip'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: HookSpace.xl),
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(width: HookSpace.lg),
        itemBuilder: (context, index) {
          final name = entries[index].key;
          final tracks = entries[index].value;
          return SizedBox(
            width: 128,
            child: HookTapScale(
              scaleDown: 0.96,
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: HookRadius.mdAll,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlaylistDetailScreen(
                        theme: theme,
                        name: name,
                        tracks: tracks,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PlaylistArtwork(
                        urls: tracks.map((track) => track.artworkUrl),
                        tracks: tracks,
                        size: 128,
                        borderRadius: HookRadius.mdAll,
                        placeholderColor: colors.surface,
                        iconColor: colors.textSecondary,
                      ),
                      const SizedBox(height: HookSpace.sm),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: HookType.body,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: HookSpace.hair),
                      Text(
                        strings.tracksCount(tracks.length),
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
              ),
            ),
          );
        },
      ),
    );
  }
}

/// First-run home state: instead of an empty shelf, three concrete ways to
/// get music into Hook — search, import, or a single random wave.
class _GettingStartedSection extends ConsumerWidget {
  final HookTheme theme;
  final VoidCallback onOpenSearch;
  const _GettingStartedSection({
    required this.theme,
    required this.onOpenSearch,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          title: strings.getStartedTitle,
          detail: strings.getStartedSubtitle,
          theme: theme,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: HookSpace.xl),
          child: Material(
            key: const ValueKey('home-getting-started'),
            color: colors.raised,
            borderRadius: HookRadius.lgAll,
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                _StartAction(
                  key: const ValueKey('home-start-search'),
                  icon: HookIcons.search,
                  title: strings.getStartedSearch,
                  subtitle: strings.getStartedSearchDetail,
                  theme: theme,
                  onTap: onOpenSearch,
                ),
                Divider(
                  height: 1,
                  color: colors.border.withValues(alpha: 0.25),
                ),
                _StartAction(
                  key: const ValueKey('home-start-import'),
                  icon: HookIcons.importFile,
                  title: strings.getStartedImport,
                  subtitle: strings.getStartedImportDetail,
                  theme: theme,
                  onTap: () => ImportBottomSheet.show(context, theme),
                ),
                Divider(
                  height: 1,
                  color: colors.border.withValues(alpha: 0.25),
                ),
                _StartAction(
                  key: const ValueKey('home-start-random'),
                  icon: HookIcons.shuffle,
                  title: strings.getStartedRandom,
                  subtitle: strings.getStartedRandomDetail,
                  theme: theme,
                  onTap: () {
                    HookHaptics.tap();
                    ref.read(queueProvider.notifier).playRandom();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StartAction extends StatelessWidget {
  const _StartAction({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.theme,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final HookTheme theme;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HookSpace.lg,
          vertical: HookSpace.md,
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 20, color: colors.accent),
            ),
            const SizedBox(width: HookSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: HookType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: HookType.label,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: HookSpace.sm),
            Icon(HookIcons.forward, size: 16, color: colors.textSecondary),
          ],
        ),
      ),
    );
  }
}

/// "Continue listening" hint from another device: the account sync delivers
/// the latest now-playing snapshot, and one tap picks it up at the saved
/// position. Hidden when this very device produced the snapshot.
class _ResumeCard extends ConsumerWidget {
  const _ResumeCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(resumeStateProvider).valueOrNull;
    if (state == null) return const SizedBox.shrink();
    final device = state['device'];
    final at = state['at'];
    if (device is! String || device == Platform.localHostname || at is! num) {
      return const SizedBox.shrink();
    }
    if (DateTime.now().millisecondsSinceEpoch - at > 48 * 3600 * 1000) {
      return const SizedBox.shrink();
    }
    final trackJson = state['track'];
    final positionMs = state['positionMs'];
    if (trackJson is! Map || positionMs is! num) return const SizedBox.shrink();
    final MediaTrack track;
    try {
      track = MediaTrack.fromJson(Map<String, dynamic>.from(trackJson));
    } catch (_) {
      return const SizedBox.shrink();
    }
    if (track.duration.inMilliseconds > 0 &&
        positionMs >= track.duration.inMilliseconds * 0.95) {
      return const SizedBox.shrink();
    }

    final strings = AppLocalizations.of(context);
    final theme = ref.watch(themeProvider);
    final colors = theme.colors;
    final minutes = (positionMs ~/ 60000);
    final position = '$minutes min';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.xl,
        0,
        HookSpace.xl,
        HookSpace.lg,
      ),
      child: Material(
        color: colors.raised,
        borderRadius: HookRadius.mdAll,
        child: InkWell(
          borderRadius: HookRadius.mdAll,
          onTap: () async {
            final notifier = ref.read(queueProvider.notifier);
            await notifier.playTrack(track);
            await ref
                .read(audioPlayerServiceProvider)
                .seek(Duration(milliseconds: positionMs.round()));
          },
          child: Padding(
            padding: const EdgeInsets.all(HookSpace.md),
            child: Row(
              children: [
                Icon(HookIcons.output, size: 22, color: colors.textSecondary),
                const SizedBox(width: HookSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        strings.resumeTitle(device),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: HookSpace.hair),
                      Text(
                        '${track.artist} — ${track.title} · $position',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: HookType.label,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(HookIcons.play, size: 26, color: colors.textPrimary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HomeRandomButton extends ConsumerStatefulWidget {
  final HookTheme theme;
  const _HomeRandomButton({required this.theme});

  @override
  ConsumerState<_HomeRandomButton> createState() => _HomeRandomButtonState();
}

class _HomeRandomButtonState extends ConsumerState<_HomeRandomButton> {
  bool _isLoading = false;

  Future<void> _playRandom() async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      await ref.read(queueProvider.notifier).playRandom();
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    return HookTapScale(
      scaleDown: 0.90,
      enableHaptic: true,
      child: Material(
        color: colors.surface,
        borderRadius: HookRadius.lgAll,
        child: InkWell(
          borderRadius: HookRadius.lgAll,
          onTap: _isLoading ? null : _playRandom,
          child: Tooltip(
            message: strings.randomPick,
            child: Padding(
              padding: const EdgeInsets.all(HookSpace.lg),
              child: _isLoading
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colors.accent,
                      ),
                    )
                  : Icon(HookIcons.shuffle, color: colors.accent, size: 22),
            ),
          ),
        ),
      ),
    );
  }
}
