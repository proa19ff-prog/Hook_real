import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/localization/localized_labels.dart';
import 'core/localization/locale_provider.dart';
import 'core/platform/system_volume.dart';
import 'core/ui/hook_glass.dart';
import 'core/ui/hook_haptics.dart';
import 'core/ui/hook_icons.dart';
import 'core/ui/hook_shortcuts.dart';
import 'core/ui/hook_tokens.dart';
import 'features/audio_player/data/audio_player_service.dart';
import 'features/audio_player/presentation/mini_player.dart';
import 'features/audio_player/presentation/player_state_provider.dart';
import 'features/audio_player/presentation/playlist_downloads_provider.dart';
import 'features/audio_player/presentation/track_downloads_provider.dart';
import 'features/audio_player/presentation/track_actions_sheet.dart';
import 'features/artwork/artwork_service.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/onboarding/onboarding_provider.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/extractor/models/media_track.dart';
import 'features/library/presentation/library_screen.dart';
import 'features/recommendations/presentation/mixes_screen.dart';
import 'features/search/presentation/search_screen.dart';
import 'features/settings/presentation/settings_provider.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'features/stats/stats_screen.dart';
import 'features/theme_engine/domain/hook_theme.dart';
import 'features/theme_engine/presentation/dynamic_shader_background.dart';
import 'features/theme_engine/presentation/theme_settings_screen.dart';
import 'l10n/generated/app_localizations.dart';

class HookApp extends ConsumerWidget {
  const HookApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final locale = ref.watch(localeProvider);
    final onboardingDone = ref.watch(onboardingProvider);
    // Watching these two here is what applies them: the providers mirror the
    // stored value into the statics the code below the widget tree reads.
    ref.watch(hapticsEnabledProvider);
    ref.watch(backgroundPrefetchProvider);
    ref.watch(compactListsProvider);
    ref.watch(recommendationQualityProvider);
    final reduceMotion = ref.watch(reduceMotionProvider);

    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      // Keyboard conveniences on desktop, carried above the navigator.
      //
      // `CallbackShortcuts` only sees keys no descendant consumed, and a
      // `TextField` consumes almost nothing — so a bare `M` while typing in
      // search both muted the machine and swallowed the letter. Every binding
      // is therefore gated on "no text field has focus".
      builder: (context, child) {
        final isDesktopPlatform =
            defaultTargetPlatform == TargetPlatform.windows ||
            defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.macOS ||
            HookBreakpoints.isDesktop(context);
        final tree = CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.space):
                HookShortcuts.whenNotTyping(
                  () => ref.read(audioPlayerServiceProvider).togglePlayPause(),
                ),
            const SingleActivator(LogicalKeyboardKey.arrowRight):
                HookShortcuts.whenNotTyping(() async {
                  final player = ref.read(audioPlayerServiceProvider);
                  await player.seek(
                    player.rawPlayer.position + const Duration(seconds: 10),
                  );
                }),
            const SingleActivator(LogicalKeyboardKey.arrowLeft):
                HookShortcuts.whenNotTyping(() async {
                  final player = ref.read(audioPlayerServiceProvider);
                  await player.seek(
                    player.rawPlayer.position - const Duration(seconds: 10),
                  );
                }),
            const SingleActivator(LogicalKeyboardKey.arrowRight, control: true):
                HookShortcuts.whenNotTyping(
                  () => ref.read(audioPlayerServiceProvider).skipToNext(),
                ),
            const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true):
                HookShortcuts.whenNotTyping(
                  () => ref.read(audioPlayerServiceProvider).skipToPrevious(),
                ),
            if (isDesktopPlatform) ...{
              const SingleActivator(LogicalKeyboardKey.arrowUp, control: true):
                  HookShortcuts.whenNotTyping(
                    () => ref.read(systemVolumeProvider.notifier).nudge(1),
                  ),
              const SingleActivator(
                LogicalKeyboardKey.arrowDown,
                control: true,
              ): HookShortcuts.whenNotTyping(
                () => ref.read(systemVolumeProvider.notifier).nudge(-1),
              ),
              const SingleActivator(LogicalKeyboardKey.keyM):
                  HookShortcuts.whenNotTyping(
                    () => ref.read(systemVolumeProvider.notifier).toggleMute(),
                  ),
            },
          },
          child: Focus(autofocus: true, child: child!),
        );
        if (!reduceMotion) return tree;
        // The settings toggle has to reach every implicit animation, and the
        // media query is the single place the whole tree reads it from.
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(disableAnimations: true),
          child: tree,
        );
      },
      debugShowCheckedModeBanner: false,
      theme: theme.toThemeData(),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: onboardingDone
          ? const MainNavigationShell()
          : const OnboardingScreen(),
    );
  }
}

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _currentIndex = 0;
  int _searchFocusRequest = 0;
  bool _youtubeWarningDismissed = false;
  final _tabScroll = List.generate(4, (_) => ScrollController());

  @override
  void dispose() {
    for (final controller in _tabScroll) {
      controller.dispose();
    }
    super.dispose();
  }

  void _selectTab(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (index != _currentIndex) {
      setState(() => _currentIndex = index);
      return;
    }
    if (index == 1) {
      _openSearch();
      return;
    }
    final controller = _tabScroll[index];
    if (controller.positions.length != 1) return;
    final top = controller.position.minScrollExtent;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(top);
    } else {
      controller.animateTo(top, duration: HookMotion.slow, curve: HookMotion.enter);
    }
  }

  void _openSearch() {
    setState(() {
      _currentIndex = 1;
      _searchFocusRequest++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final currentTrack = ref.watch(currentTrackProvider);
    ref.watch(lyricsPrefetchProvider);
    final strings = AppLocalizations.of(context);
    final youtubeAvailable = ref.watch(youtubeAvailabilityProvider);
    final youtubeLoaded =
        ref.watch(playbackSourceProvider) == TrackSource.youtubeMusic;

    ref.listen<AsyncValue<AudioPlaybackError?>>(playbackErrorProvider, (
      _,
      next,
    ) {
      final error = next.valueOrNull;
      if (error == null || !context.mounted) return;
      final message = switch (error.kind) {
        AudioPlaybackErrorKind.forbidden => strings.audioForbidden,
        AudioPlaybackErrorKind.catalogUnavailable =>
          strings.fullVersionUnavailable,
        AudioPlaybackErrorKind.sourceUnavailable =>
          strings.sourcePlaybackFailed(error.track.source.labelFor(strings)),
        AudioPlaybackErrorKind.ageRestricted => strings.ageRestrictedTrack,
      };

      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Row(
              children: [
                Icon(
                  HookIcons.warning,
                  color: theme.colors.onDanger,
                  size: 20,
                ),
                const SizedBox(width: HookSpace.sm),
                Expanded(
                  child: Text(
                    '$message: ${error.track.title}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            backgroundColor: theme.colors.danger,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(
              HookSpace.lg,
              0,
              HookSpace.lg,
              HookSpace.md,
            ),
            shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
            duration: const Duration(seconds: 5),
            // An action makes SnackBar persist by default; keep the timeout.
            persist: false,
            // Manual play failed: offer the other sources instead of leaving
            // the listener with no way to pick an alternative recording.
            action: SnackBarAction(
              label: strings.switchSource,
              textColor: theme.colors.onDanger,
              onPressed: () => showTrackActionsSheet(
                context,
                ref,
                theme,
                error.track,
                openSources: true,
              ),
            ),
          ),
        );
    });

    // Download feedback is announced once, from the shell, so every entry
    // point (row menu, player header, playlist button) gets the same visible
    // confirmation that saving started and how it ended. A playlist batch
    // reports its own summary instead of a burst of per-track notices.
    ref.listen<Map<String, TrackDownloadState>>(trackDownloadsProvider, (
      previous,
      next,
    ) {
      if (!context.mounted) return;
      final bulk = ref.read(playlistDownloadsProvider).running;
      final colors = theme.colors;
      for (final entry in next.entries) {
        final state = entry.value;
        final before =
            previous?[entry.key]?.status ?? TrackDownloadStatus.notDownloaded;
        final after = state.status;
        if (before == after) continue;
        final title = state.title ?? state.track?.title ?? '';
        if (after == TrackDownloadStatus.downloading) {
          if (bulk) continue;
          _showDownloadNotice(
            message: strings.downloadStarted(title),
            leading: SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.background,
              ),
            ),
            duration: const Duration(seconds: 3),
          );
        } else if (after == TrackDownloadStatus.downloaded) {
          if (bulk) continue;
          _showDownloadNotice(
            message: strings.downloadFinished(title),
            leading: Icon(
              HookIcons.downloadDone,
              color: colors.background,
              size: 18,
            ),
            duration: const Duration(seconds: 3),
          );
        } else if (after == TrackDownloadStatus.failed) {
          if (bulk) continue;
          final track = state.track;
          _showDownloadNotice(
            message: strings.downloadFailedTitle(title),
            leading: Icon(HookIcons.warning, color: colors.onDanger, size: 18),
            background: colors.danger,
            foreground: colors.onDanger,
            duration: const Duration(seconds: 6),
            action: track == null
                ? null
                : SnackBarAction(
                    label: strings.downloadRetry,
                    textColor: colors.onDanger,
                    onPressed: () => ref
                        .read(trackDownloadsProvider.notifier)
                        .download(track),
                  ),
          );
        }
      }
    });
    ref.listen<PlaylistDownloadState>(playlistDownloadsProvider, (
      previous,
      next,
    ) {
      if (previous?.running != true || next.running) return;
      if (!context.mounted) return;
      final colors = theme.colors;
      if (next.cancelled) {
        _showDownloadNotice(
          message: strings.downloadsBatchCancelled,
          leading: Icon(HookIcons.close, color: colors.background, size: 18),
        );
      } else if (next.total > 0) {
        _showDownloadNotice(
          message: strings.downloadsBatchDone(next.done, next.failed),
          leading: Icon(
            next.failed > 0 ? HookIcons.warning : HookIcons.downloadDone,
            color: next.failed > 0 ? colors.onDanger : colors.background,
            size: 18,
          ),
          background: next.failed > 0 ? colors.danger : null,
          foreground: next.failed > 0 ? colors.onDanger : null,
          duration: const Duration(seconds: 4),
        );
      }
    });

    final screens = [
      HomeScreen(theme: theme, onOpenSearch: _openSearch),
      SearchScreen(theme: theme, focusRequestId: _searchFocusRequest),
      MixesScreen(theme: theme),
      LibraryScreen(theme: theme),
    ];
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final desktop = HookBreakpoints.isDesktop(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    // A wide window gets a rail and a full width player bar; a phone keeps the
    // bottom navigation it already had. Only the frame changes — the screens
    // are the same widgets, so nothing can drift between the two layouts.
    final content = Stack(
      children: [
        Positioned.fill(
          child: Stack(
            key: const ValueKey('shell-tabs'),
            fit: StackFit.expand,
            children: [
              for (var index = 0; index < screens.length; index++)
                _TabStage(
                  key: ValueKey('tab-stage-$index'),
                  active: index == _currentIndex,
                  hiddenOffset: reduceMotion
                      ? 0
                      : (index < _currentIndex ? -0.035 : 0.035),
                  duration: reduceMotion ? Duration.zero : HookMotion.base,
                  child: PrimaryScrollController(
                    controller: _tabScroll[index],
                    child: screens[index],
                  ),
                ),
            ],
          ),
        ),
        if (!_youtubeWarningDismissed &&
            !youtubeLoaded &&
            youtubeAvailable.valueOrNull == false)
          Positioned(
            top: MediaQuery.paddingOf(context).top + 8,
            left: 12,
            right: 12,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620),
                child: _YouTubeVpnBanner(
                  theme: theme,
                  onRetry: () {
                    setState(() => _youtubeWarningDismissed = false);
                    ref.invalidate(youtubeAvailabilityProvider);
                  },
                  onDismiss: () => setState(() => _youtubeWarningDismissed = true),
                ),
              ),
            ),
          ),
      ],
    );

    return DynamicShaderBackground(
      theme: theme,
      artworkUrl: ArtworkService.instance.displayUrl(
        currentTrack?.artworkUrl ?? '',
        artist: currentTrack?.artist,
        title: currentTrack?.title,
      ),
      child: Scaffold(
        // Anchor text and controls to the chosen theme even with bright art.
        backgroundColor: theme.colors.background.withValues(
          alpha: theme.styling.shaderMeshEnabled ? 0.52 : 0.80,
        ),
        bottomNavigationBar: desktop || keyboardOpen
            ? null
            : PlaybackDock(theme: theme, navigation: _buildNavigationBar(theme)),
        body: desktop
            ? Row(
                children: [
                  _DesktopRail(
                    theme: theme,
                    index: _currentIndex,
                    onSelect: _selectTab,
                    onOpenSettings: () => _push(
                      SettingsScreen(),
                    ),
                    onOpenTheme: () => _push(
                      ThemeSettingsScreen(theme: ref.read(themeProvider)),
                    ),
                    onOpenStats: () => _push(StatsScreen(theme: theme)),
                  ),
                  VerticalDivider(
                    width: 1,
                    thickness: 1,
                    color: theme.colors.border,
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Expanded(child: content),
                        PlaybackDock(theme: theme),
                      ],
                    ),
                  ),
                ],
              )
            : content,
      ),
    );
  }

  void _push(Widget screen) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) => screen,
        transitionDuration: HookMotion.base,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: HookMotion.enter,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.02),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _showDownloadNotice({
    required String message,
    Widget? leading,
    Color? background,
    Color? foreground,
    SnackBarAction? action,
    Duration duration = const Duration(seconds: 3),
  }) {
    if (!mounted) return;
    final colors = ref.read(themeProvider).colors;
    final textColor = foreground ?? colors.background;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              if (leading != null) ...[
                leading,
                const SizedBox(width: HookSpace.sm),
              ],
              Expanded(
                child: Text(
                  message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: textColor),
                ),
              ),
            ],
          ),
          backgroundColor: background,
          behavior: SnackBarBehavior.floating,
          duration: duration,
          persist: false,
          action: action,
        ),
      );
  }


  Widget _buildNavigationBar(HookTheme theme) {
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final isLight = !theme.isDark;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HookSpace.md + 2),
      child: HookGlassContainer(
        theme: theme,
        borderRadius: BorderRadius.circular(22),
        // The dock reserves its own space. Only the background is behind it.
        blurSigma: 0,
        tintOpacity: isLight ? 0.80 : 0.72,
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            indicatorColor: colors.accent,
            indicatorShape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            labelTextStyle: WidgetStateProperty.resolveWith(
              (states) => TextStyle(
                color: states.contains(WidgetState.selected)
                    ? colors.textPrimary
                    : colors.textSecondary,
                fontSize: HookType.caption,
                fontWeight: states.contains(WidgetState.selected)
                    ? FontWeight.w600
                    : FontWeight.w500,
              ),
            ),
            iconTheme: WidgetStateProperty.resolveWith(
              (states) => IconThemeData(
                color: states.contains(WidgetState.selected)
                    ? colors.onAccent
                    : colors.textSecondary,
                size: 22,
              ),
            ),
          ),
          child: NavigationBar(
            height: 62,
            selectedIndex: _currentIndex,
            backgroundColor: Colors.transparent,
            onDestinationSelected: (index) {
              HookHaptics.tap();
              _selectTab(index);
            },
            destinations: [
              NavigationDestination(
                icon: const Icon(HookIcons.home),
                label: strings.home,
              ),
              NavigationDestination(
                icon: const Icon(HookIcons.search),
                label: strings.search,
              ),
              NavigationDestination(
                icon: const Icon(HookIcons.mixes),
                label: strings.mixes,
              ),
              NavigationDestination(
                icon: const Icon(HookIcons.library),
                label: strings.library,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps every tab mounted (scroll positions, search text and playback state
/// survive switches) while the incoming tab fades in from the side it lives on
/// in the navigation bar and the outgoing one drifts away. Inactive stages are
/// pointer-transparent and, once faded out, offstage so finders and
/// accessibility only see the tab that is actually on screen.
class _TabStage extends StatefulWidget {
  const _TabStage({
    super.key,
    required this.active,
    required this.hiddenOffset,
    required this.duration,
    required this.child,
  });

  final bool active;
  final double hiddenOffset;
  final Duration duration;
  final Widget child;

  @override
  State<_TabStage> createState() => _TabStageState();
}

class _TabStageState extends State<_TabStage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curved;
  late Animation<Offset> _slide;
  late bool _visible;

  @override
  void initState() {
    super.initState();
    _visible = widget.active;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: widget.active ? 1 : 0,
    )..addStatusListener(_handleStatus);
    _curved = CurvedAnimation(
      parent: _controller,
      curve: HookMotion.enter,
      reverseCurve: HookMotion.exit,
    );
    _slide = Tween<Offset>(
      begin: Offset(widget.hiddenOffset, 0),
      end: Offset.zero,
    ).animate(_curved);
  }

  @override
  void didUpdateWidget(covariant _TabStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.hiddenOffset != oldWidget.hiddenOffset) {
      _slide = Tween<Offset>(
        begin: Offset(widget.hiddenOffset, 0),
        end: Offset.zero,
      ).animate(_curved);
    }
    if (widget.active == oldWidget.active) return;
    if (widget.active) {
      _visible = true;
      _controller.forward();
    } else if (widget.duration == Duration.zero) {
      _visible = false;
      _controller.value = 0;
    } else {
      _controller.reverse();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && _visible && mounted) {
      setState(() => _visible = false);
    }
  }

  @override
  void dispose() {
    _curved.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Offstage(
      offstage: !_visible,
      child: IgnorePointer(
        ignoring: !widget.active,
        child: ExcludeSemantics(
          excluding: !widget.active,
          child: FadeTransition(
            opacity: _curved,
            child: SlideTransition(
              position: _slide,
              child: TickerMode(
                enabled: widget.active,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The desktop sidebar. Wide windows have the vertical room that phones do
/// not, so settings, the theme editor and listening stats stop being hidden
/// behind an icon on the home header.
class _DesktopRail extends StatelessWidget {
  const _DesktopRail({
    required this.theme,
    required this.index,
    required this.onSelect,
    required this.onOpenSettings,
    required this.onOpenTheme,
    required this.onOpenStats,
  });

  final HookTheme theme;
  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenTheme;
  final VoidCallback onOpenStats;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;

    Widget destination({
      required int value,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      final selected = index == value;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: HookSpace.sm),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected
                ? colors.textPrimary.withValues(alpha: 0.09)
                : Colors.transparent,
            borderRadius: HookRadius.pillAll,
            border: selected
                ? Border.all(
                    color: colors.border.withValues(alpha: 0.55),
                    width: 0.7,
                  )
                : null,
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: HookRadius.pillAll,
            child: InkWell(
              onTap: onTap,
              borderRadius: HookRadius.pillAll,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: HookSpace.md,
                  vertical: HookSpace.md,
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 21,
                      color: selected ? colors.textPrimary : colors.textSecondary,
                    ),
                    const SizedBox(width: HookSpace.md),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: selected
                              ? colors.textPrimary
                              : colors.textSecondary,
                          fontSize: HookType.bodySmall,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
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

    return Container(
      width: 232,
      color: colors.background,
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HookSpace.lg,
                HookSpace.lg,
                HookSpace.lg,
                HookSpace.md,
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: HookRadius.smAll,
                    ),
                    child: Icon(
                      HookIcons.music,
                      size: 17,
                      color: colors.onPrimary,
                    ),
                  ),
                  const SizedBox(width: HookSpace.md),
                  Text(
                    strings.appTitle,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: HookType.heading,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: HookSpace.xs),
            destination(
              value: 0,
              icon: HookIcons.home,
              label: strings.home,
              onTap: () => onSelect(0),
            ),
            const SizedBox(height: 2),
            destination(
              value: 1,
              icon: HookIcons.search,
              label: strings.search,
              onTap: () => onSelect(1),
            ),
            const SizedBox(height: 2),
            destination(
              value: 2,
              icon: HookIcons.mixes,
              label: strings.mixes,
              onTap: () => onSelect(2),
            ),
            const SizedBox(height: 2),
            destination(
              value: 3,
              icon: HookIcons.library,
              label: strings.library,
              onTap: () => onSelect(3),
            ),
            const Spacer(),
            Divider(color: colors.border, height: 1),
            const SizedBox(height: HookSpace.sm),
            _RailAction(
              theme: theme,
              icon: HookIcons.stats,
              label: strings.statsTitle,
              onTap: onOpenStats,
            ),
            _RailAction(
              theme: theme,
              icon: HookIcons.palette,
              label: strings.themeSettings,
              onTap: onOpenTheme,
            ),
            _RailAction(
              theme: theme,
              icon: HookIcons.settings,
              label: strings.settings,
              onTap: onOpenSettings,
            ),
            const SizedBox(height: HookSpace.sm),
          ],
        ),
      ),
    );
  }
}

class _RailAction extends StatelessWidget {
  const _RailAction({
    required this.theme,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final HookTheme theme;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: HookSpace.sm),
      child: TextButton.icon(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: colors.textSecondary,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(
            horizontal: HookSpace.md,
            vertical: HookSpace.sm,
          ),
          minimumSize: const Size(0, 36),
        ),
        icon: Icon(icon, size: 19),
        label: Text(
          label,
          style: const TextStyle(fontSize: HookType.bodySmall),
        ),
      ),
    );
  }
}


class _YouTubeVpnBanner extends StatelessWidget {
  const _YouTubeVpnBanner({
    required this.theme,
    required this.onRetry,
    required this.onDismiss,
  });

  final HookTheme theme;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    return Material(
      color: colors.surface,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.38),
      borderRadius: HookRadius.mdAll,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          HookSpace.lg,
          HookSpace.md,
          HookSpace.sm,
          HookSpace.md,
        ),
        decoration: BoxDecoration(
          borderRadius: HookRadius.mdAll,
          border: Border.all(color: colors.accent.withValues(alpha: 0.48)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.accent.withValues(alpha: 0.14),
                shape: BoxShape.circle,
              ),
              child: Icon(HookIcons.shield, color: colors.accent, size: 19),
            ),
            const SizedBox(width: HookSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.youtubeUnavailableTitle,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: HookType.bodySmall,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: HookSpace.xs),
                  Text(
                    strings.youtubeUnavailableBody,
                    style: TextStyle(
                      color: colors.textSecondary,
                      height: 1.35,
                      fontSize: HookType.label,
                    ),
                  ),
                  const SizedBox(height: HookSpace.sm),
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 34),
                      padding: const EdgeInsets.symmetric(
                        horizontal: HookSpace.md,
                      ),
                      foregroundColor: colors.accent,
                    ),
                    child: Text(strings.checkAgain),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: strings.dismiss,
              onPressed: onDismiss,
              icon: const Icon(HookIcons.close, size: 19),
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
