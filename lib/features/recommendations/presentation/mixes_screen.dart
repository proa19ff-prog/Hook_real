import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../home_mixes_service.dart';

/// The mixes tab: every recommendation-powered mix lives here instead of on
/// the home screen. Building the tab costs nothing — a mix is only fetched
/// and started when its card is tapped.
class MixesScreen extends ConsumerStatefulWidget {
  final HookTheme theme;

  const MixesScreen({super.key, required this.theme});

  @override
  ConsumerState<MixesScreen> createState() => _MixesScreenState();
}

class _MixesScreenState extends ConsumerState<MixesScreen> {
  String? _loadingMixId;

  Future<void> _play(HomeMix mix, String title) async {
    if (_loadingMixId != null) return;
    HookHaptics.tap();
    final strings = AppLocalizations.of(context);
    setState(() => _loadingMixId = mix.id);
    List<MediaTrack> tracks;
    try {
      tracks = await ref.read(homeMixTracksProvider(mix).future);
    } catch (_) {
      tracks = const [];
    }
    if (!mounted) return;
    setState(() => _loadingMixId = null);
    if (tracks.isEmpty) {
      _showFailure(strings.mixFailed);
      return;
    }
    await ref
        .read(audioPlayerServiceProvider)
        .startMix(tracks, contextLabel: title);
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

  void _rebuildMixes() {
    HookHaptics.tap();
    ref.read(homeMixesServiceProvider).clearCache();
    ref.invalidate(homeMixTracksProvider);
    if (_loadingMixId != null) setState(() => _loadingMixId = null);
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
    final busy = _loadingMixId != null;
    final gutter = HookSpace.gutter(context);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: HookBreakpoints.readingMax,
            ),
            child: CustomScrollView(
              key: const ValueKey('mixes-scroll'),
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
                          onPressed: _rebuildMixes,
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
                      mix: supermix,
                      title: strings.mixSupermix,
                      palette: _paletteFor(supermix.id),
                      loading: _loadingMixId == supermix.id,
                      nowPlaying:
                          isPlaying && playbackContext == strings.mixSupermix,
                      enabled: !busy,
                      onTap: () => _play(supermix, strings.mixSupermix),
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
                        title: strings.mixWeekly,
                        detail: strings.mixWeeklyDetail,
                        icon: HookIcons.mixWeekly,
                        palette: _paletteFor(weekly.id),
                        featured: true,
                        loading: _loadingMixId == weekly.id,
                        nowPlaying:
                            isPlaying && playbackContext == strings.mixWeekly,
                        enabled: !busy,
                        onTap: () => _play(weekly, strings.mixWeekly),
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
                          bottom: index == themed.length - 1 ? 0 : HookSpace.md,
                        ),
                        child: _MixTile(
                          key: ValueKey('mix-card-${mix.id}'),
                          title: title,
                          detail: _detailFor(strings, mix.id),
                          icon: _iconFor(mix.id),
                          palette: _paletteFor(mix.id),
                          loading: _loadingMixId == mix.id,
                          nowPlaying: isPlaying && playbackContext == title,
                          enabled: !busy,
                          onTap: () => _play(mix, title),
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

class _SuperMixCard extends StatelessWidget {
  const _SuperMixCard({
    required this.mix,
    required this.title,
    required this.palette,
    required this.loading,
    required this.nowPlaying,
    required this.enabled,
    required this.onTap,
  });

  final HomeMix mix;
  final String title;
  final ({Color start, Color end}) palette;
  final bool loading;
  final bool nowPlaying;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final statusLabel = loading
        ? strings.mixLoading
        : nowPlaying
        ? strings.mixNowPlaying
        : strings.mixPlay;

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
                        Container(
                          width: 46,
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: HookRadius.mdAll,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.26),
                              width: 0.8,
                            ),
                          ),
                          child: const Icon(
                            HookIcons.mixSupermix,
                            size: 24,
                            color: Colors.white,
                          ),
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
                                  nowPlaying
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
    required this.title,
    required this.detail,
    required this.icon,
    required this.palette,
    required this.loading,
    required this.nowPlaying,
    required this.enabled,
    required this.onTap,
    this.featured = false,
  });

  final String title;
  final String detail;
  final IconData icon;
  final ({Color start, Color end}) palette;
  final bool loading;
  final bool nowPlaying;
  final bool enabled;
  final VoidCallback onTap;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final chipSize = featured ? 46.0 : 44.0;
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
                    padding: EdgeInsets.symmetric(
                      horizontal: HookSpace.lg,
                      vertical: featured ? HookSpace.lg + 2 : HookSpace.lg,
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: chipSize,
                          height: chipSize,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.26),
                              width: 0.8,
                            ),
                          ),
                          child: Icon(
                            icon,
                            size: featured ? 23 : 21,
                            color: Colors.white,
                          ),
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
                                loading ? strings.mixLoading : detail,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.82),
                                  fontSize: HookType.bodySmall,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: HookSpace.md),
                        Tooltip(
                          message: loading
                              ? strings.mixLoading
                              : nowPlaying
                              ? strings.mixNowPlaying
                              : strings.mixPlay,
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
                                      color: nowPlaying
                                          ? Colors.white.withValues(alpha: 0.94)
                                          : Colors.white.withValues(
                                              alpha: 0.18,
                                            ),
                                      shape: BoxShape.circle,
                                      border: nowPlaying
                                          ? null
                                          : Border.all(
                                              color: Colors.white.withValues(
                                                alpha: 0.3,
                                              ),
                                              width: 0.8,
                                            ),
                                    ),
                                    child: Icon(
                                      nowPlaying
                                          ? HookIcons.waveform
                                          : HookIcons.play,
                                      size: 18,
                                      color: nowPlaying
                                          ? _inkOnCard
                                          : Colors.white,
                                    ),
                                  ),
                          ),
                        ),
                      ],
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
