import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../../recommendations/home_mixes_service.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../theme_engine/domain/hook_theme.dart';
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
    final currentTrack = ref.watch(currentTrackProvider);
    final seen = <String>{};
    final recent =
        [if (currentTrack != null) currentTrack, ...history, ...favorites]
            .where((track) => seen.add('${track.source.name}:${track.id}'))
            .take(8)
            .toList();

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
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: HookType.display,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -1,
                            ),
                          ),
                        ),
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
                    theme: theme,
                    seed: recent.firstOrNull,
                    onOpenSearch: onOpenSearch,
                  ),
                ),
                const SliverToBoxAdapter(child: _HomeMixesSection()),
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
                      child: ListView.separated(                        scrollDirection: Axis.horizontal,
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
  final HookTheme theme;
  final MediaTrack? seed;
  final VoidCallback onOpenSearch;

  const _WaveField({
    required this.theme,
    required this.seed,
    required this.onOpenSearch,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final active = ref.watch(waveActiveProvider);
    final playing = ref.watch(isPlayingProvider);
    final loading = ref.watch(isTrackLoadingProvider);
    // With nothing listened to yet, the personal mix proposes a starter track
    // so the wave works from the very first minute.
    final personalSeed = seed == null
        ? ref.watch(personalMixSeedProvider).valueOrNull
        : null;
    final effectiveSeed = seed ?? personalSeed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        HookSpace.xl,
        HookSpace.xxl,
        HookSpace.xl,
        0,
      ),
      child: HookGlassContainer(
        theme: theme,
        borderRadius: HookRadius.xlAll,
        blurSigma: 18,
        fillColor: colors.surface.withValues(alpha: 0.74),
        borderColor: colors.border.withValues(alpha: 0.6),
        padding: const EdgeInsets.all(HookSpace.xl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    strings.yourWaveLabel,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: HookType.body,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (effectiveSeed != null) ...[
                  const SizedBox(width: HookSpace.md),
                  TrackArtwork(
                    url: effectiveSeed.artworkUrl,
                    artist: effectiveSeed.artist,
                    title: effectiveSeed.title,
                    duration: effectiveSeed.duration,
                    size: 40,
                    borderRadius: HookRadius.smAll,
                    placeholderColor: colors.background,
                    iconColor: colors.textSecondary,
                  ),
                ],
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: HookSpace.xl),
              child: WaveRibbon(
                color: colors.accent,
                animate: active && playing && !loading,
              ),
            ),
            Text(
              effectiveSeed?.title ??
                  (effectiveSeed == null
                      ? 'Не знаете, что послушать?'
                      : strings.findFirstTrack),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.title + 4,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.7,
                height: 1.15,
              ),
            ),
            const SizedBox(height: HookSpace.sm),
            Text(
              effectiveSeed == null
                  ? 'Включите случайный микс — мы сразу запустим трек и подберём отличную волну продолжения.'
                  : strings.continuationAfter(effectiveSeed.artist),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.body,
                height: 1.4,
              ),
            ),
            const SizedBox(height: HookSpace.xl),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('home-wave-button'),
                    onPressed: loading
                        ? null
                        : effectiveSeed == null
                        ? () => ref.read(queueProvider.notifier).playRandom()
                        : () => ref
                              .read(queueProvider.notifier)
                              .startWave(effectiveSeed),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.textPrimary,
                      foregroundColor: colors.background,
                      padding: const EdgeInsets.symmetric(
                        horizontal: HookSpace.lg,
                        vertical: HookSpace.md,
                      ),
                    ),
                    icon: loading
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            effectiveSeed == null
                                ? HookIcons.shuffle
                                : HookIcons.play,
                            size: 20,
                          ),
                    label: Text(
                      effectiveSeed == null
                          ? strings.randomPick
                          : strings.continueWave,
                    ),
                  ),
                ),
                const SizedBox(width: HookSpace.sm),
                IconButton.filledTonal(
                  tooltip: effectiveSeed == null
                      ? strings.chooseTrack
                      : strings.randomPick,
                  onPressed: loading
                      ? null
                      : effectiveSeed == null
                      ? onOpenSearch
                      : () => ref.read(queueProvider.notifier).playRandom(),
                  style: IconButton.styleFrom(
                    backgroundColor: colors.textPrimary.withValues(alpha: 0.08),
                    foregroundColor: colors.textPrimary,
                    padding: const EdgeInsets.all(HookSpace.md),
                  ),
                  icon: Icon(
                    effectiveSeed == null
                        ? HookIcons.search
                        : HookIcons.shuffle,
                    size: 20,
                  ),
                ),
              ],
            ),
          ],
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
    for (var layer = 0; layer < 4; layer++) {
      final path = Path();
      final step = size.width >= 600 ? 3.0 : 5.0;
      for (var x = 0.0; x <= size.width; x += step) {
        final t = x / math.max(1, size.width);
        final envelope = math.pow(math.sin(t * math.pi), 1.4);
        final y =
            size.height / 2 +
            math.sin(t * math.pi * 3 + phase + layer * 0.5) *
                envelope *
                (30 - layer * 4);
        if (x == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = layer == 0 ? 2.5 : 1.5
          ..strokeCap = StrokeCap.round
          ..color = color.withValues(alpha: 1 - layer * 0.22),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WavePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.motion != motion;
}

/// Themed mixes section ("Supermix", "Mix of the week", ...). Cards are
/// procedural: a deterministic gradient + glyph per mix id, so they render
/// identically offline, in every theme, without a single network image.
class _HomeMixesSection extends ConsumerWidget {
  const _HomeMixesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final strings = AppLocalizations.of(context);
    final mixes = HomeMixesService.weeklyMixes();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeading(
          title: strings.mixes,
          detail: strings.mixesDetail,
          theme: theme,
        ),
        SizedBox(
          height: 168,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: HookSpace.xl),
            itemCount: mixes.length,
            separatorBuilder: (_, __) => const SizedBox(width: HookSpace.lg),
            itemBuilder: (context, index) {
              final mix = mixes[index];
              return _MixCard(
                mix: mix,
                title: _mixTitle(strings, mix.id),
                colors: theme.colors,
              );
            },
          ),
        ),
      ],
    );
  }

  String _mixTitle(AppLocalizations strings, String id) => switch (id) {
    'supermix' => strings.mixSupermix,
    'weekly' => strings.mixWeekly,
    'throwback' => strings.mixThrowback,
    'energy' => strings.mixEnergy,
    'night' => strings.mixNight,
    'chill' => strings.mixChill,
    _ => id,
  };
}

class _MixCard extends ConsumerWidget {
  const _MixCard({
    required this.mix,
    required this.title,
    required this.colors,
  });

  final HomeMix mix;
  final String title;
  final HookColors colors;

  /// Deterministic per-mix gradient + glyph. The palette is derived from the
  /// theme so custom themes tint the cards instead of clashing with them.
  (Color, Color, IconData) _identity() {
    final hash = mix.id.codeUnits.fold<int>(0, (acc, c) => acc * 31 + c);
    final hue = (hash % 360).abs().toDouble();
    final first = HSLColor.fromColor(colors.primary)
        .withHue((HSLColor.fromColor(colors.primary).hue + hue) % 360)
        .toColor();
    final second = HSLColor.fromColor(colors.accent)
        .withHue((HSLColor.fromColor(colors.accent).hue + hue * 2) % 360)
        .toColor();
    final icon = switch (mix.id) {
      'supermix' => HookIcons.sparkle,
      'weekly' => HookIcons.history,
      'throwback' => HookIcons.history,
      'energy' => HookIcons.sparkle,
      'night' => HookIcons.sparkle,
      'chill' => HookIcons.sparkle,
      _ => HookIcons.sparkle,
    };
    return (first, second, icon);
  }

  Future<void> _play(WidgetRef ref) async {
    final service = ref.read(audioPlayerServiceProvider);
    final tracks = await ref.read(homeMixTracksProvider(mix).future);
    if (tracks.isEmpty) return;
    await service.startMix(tracks, contextLabel: title);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (first, second, icon) = _identity();
    final tracksAsync = ref.watch(homeMixTracksProvider(mix));
    final count = tracksAsync.valueOrNull?.length;
    return HookTapScale(
      scaleDown: 0.96,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: HookRadius.mdAll,
          onTap: tracksAsync.isLoading ? null : () => _play(ref),
          child: Container(
            width: 144,
            decoration: BoxDecoration(
              borderRadius: HookRadius.mdAll,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [first, second],
              ),
              border: Border.all(
                color: colors.border.withValues(alpha: 0.35),
                width: 0.65,
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -14,
                  top: -14,
                  child: Icon(
                    icon,
                    size: 96,
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                Positioned(
                  left: HookSpace.md,
                  right: HookSpace.md,
                  bottom: HookSpace.md,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: HookType.body,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: HookSpace.hair),
                      Text(
                        count == null ? '…' : '$count',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: HookType.label,
                        ),
                      ),
                    ],
                  ),
                ),
                if (tracksAsync.isLoading)
                  const Positioned(
                    right: HookSpace.md,
                    bottom: HookSpace.md,
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {  const _SectionHeading({
    required this.title,
    required this.detail,
    required this.theme,
  });
  final String title;
  final String detail;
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
        const SizedBox(height: HookSpace.xs),
        Text(
          detail,
          style: TextStyle(
            color: theme.colors.textSecondary,
            fontSize: HookType.bodySmall,
          ),
        ),
      ],
    ),
  );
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
