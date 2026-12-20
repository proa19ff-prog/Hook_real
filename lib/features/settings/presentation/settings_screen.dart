import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/ui/hook_tokens.dart';
import 'updates_section.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/localization/supported_languages.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../extractor/recording_authenticity.dart';
import '../../lyrics/presentation/lyrics_preferences_provider.dart';
import '../../lyrics/presentation/lyrics_source_sheet.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/theme_settings_screen.dart';
import '../../youtube_account/presentation/youtube_account_screen.dart';
import 'account_section.dart';
import '../../library/presentation/library_provider.dart';
import 'settings_provider.dart';
import '../../../core/ui/hook_icons.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider);
    final autoHide = ref.watch(lyricsAutoHideProvider);

    return Theme(
      data: theme.toThemeData(),
      child: Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          title: Text(
            strings.settings,
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          backgroundColor: colors.background,
          foregroundColor: colors.textPrimary,
          surfaceTintColor: Colors.transparent,
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: HookBreakpoints.readingMax,
              ),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(
                  HookSpace.xl,
                  HookSpace.sm,
                  HookSpace.xl,
                  HookSpace.xxxl,
                ),
                children: [
                  _heading(strings.settingsLyrics, colors, HookIcons.lyrics),
                  const SizedBox(height: HookSpace.sm),
                  Material(
                    color: colors.surface,
                    borderRadius: HookRadius.lgAll,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _toggle(
                          key: 'lyrics-auto-hide-setting',
                          title: strings.lyricsAutoHide,
                          description: strings.lyricsAutoHideDescription,
                          value: autoHide,
                          colors: colors,
                          onChanged: (value) => ref
                              .read(lyricsAutoHideProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        _toggle(
                          key: 'lyrics-show-performers-setting',
                          title: strings.lyricsShowPerformers,
                          description: strings.lyricsShowPerformersDescription,
                          value: ref.watch(lyricsShowPerformersProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(lyricsShowPerformersProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        _toggle(
                          key: 'lyrics-show-sections-setting',
                          title: strings.lyricsShowSections,
                          description: strings.lyricsShowSectionsDescription,
                          value: ref.watch(lyricsShowSectionsProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(lyricsShowSectionsProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        _toggle(
                          key: 'lyrics-auto-intro-setting',
                          title: strings.lyricsAutoIntro,
                          description: strings.lyricsAutoIntroDescription,
                          value: ref.watch(lyricsAutoIntroOffsetProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(lyricsAutoIntroOffsetProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        ListTile(
                          key: const ValueKey('lyrics-default-source-setting'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: HookSpace.lg,
                            vertical: HookSpace.xs,
                          ),
                          leading: Icon(
                            HookIcons.lyrics,
                            color: colors.textPrimary,
                          ),
                          title: Text(strings.lyricsSource),
                          subtitle: Text(
                            lyricsSourceLabel(
                              ref.watch(lyricsDefaultSourceProvider),
                              strings,
                            ),
                          ),
                          trailing: const Icon(HookIcons.chevron),
                          onTap: () => showLyricsSourceSheet(
                            context: context,
                            theme: theme,
                            current: ref.read(lyricsDefaultSourceProvider),
                            onSelect: (choice) => ref
                                .read(lyricsDefaultSourceProvider.notifier)
                                .select(choice),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: HookSpace.xxl),
                  _heading(
                    strings.playbackSettings,
                    colors,
                    HookIcons.waveform,
                  ),
                  const SizedBox(height: HookSpace.sm),
                  Material(
                    color: colors.surface,
                    borderRadius: HookRadius.lgAll,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _toggle(
                          key: 'haptics-setting',
                          title: strings.haptics,
                          description: strings.hapticsDescription,
                          value: ref.watch(hapticsEnabledProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(hapticsEnabledProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        _toggle(
                          key: 'background-prefetch-setting',
                          title: strings.backgroundPrefetch,
                          description: strings.backgroundPrefetchDescription,
                          value: ref.watch(backgroundPrefetchProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(backgroundPrefetchProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        ListTile(
                          key: const ValueKey('recommendation-quality-setting'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: HookSpace.lg,
                            vertical: HookSpace.xs,
                          ),
                          leading: Icon(
                            HookIcons.checkCircle,
                            color: colors.textPrimary,
                          ),
                          title: Text(strings.recommendationQuality),
                          subtitle: Text(
                            _qualityLabel(
                              ref.watch(recommendationQualityProvider),
                              strings,
                            ),
                          ),
                          trailing: const Icon(HookIcons.chevron),
                          onTap: () async {
                            final current = ref.read(
                              recommendationQualityProvider,
                            );
                            final choice = await showModalBottomSheet<
                              RecommendationQuality
                            >(
                              context: context,
                              useSafeArea: true,
                              isScrollControlled: true,
                              showDragHandle: true,
                              builder: (context) => SafeArea(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight:
                                        MediaQuery.sizeOf(context).height * 0.7,
                                  ),
                                  child: ListView(
                                    shrinkWrap: true,
                                    children: [
                                      for (final option in const [
                                        RecommendationQuality.originalsOnly,
                                        RecommendationQuality.preferOriginals,
                                        RecommendationQuality.allVersions,
                                      ])
                                        ListTile(
                                          key: ValueKey(
                                            'recommendation-quality-${option.name}',
                                          ),
                                          title: Text(
                                            _qualityLabel(option, strings),
                                          ),
                                          subtitle: Text(
                                            _qualityHint(option, strings),
                                          ),
                                          trailing: option == current
                                              ? const Icon(HookIcons.check)
                                              : null,
                                          onTap: () =>
                                              Navigator.pop(context, option),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            if (choice != null && context.mounted) {
                              await ref
                                  .read(recommendationQualityProvider.notifier)
                                  .setQuality(choice);
                              if (!context.mounted) return;
                              ref.read(homeMixesServiceProvider).clearCache();
                              ref.invalidate(homeMixTracksProvider);
                            }
                          },
                        ),
                        _divider(colors),
                        _toggle(
                          key: 'reduce-motion-setting',
                          title: strings.reduceMotion,
                          description: strings.reduceMotionDescription,
                          value: ref.watch(reduceMotionProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(reduceMotionProvider.notifier)
                              .setEnabled(value),
                        ),
                        if (!kIsWeb &&
                            defaultTargetPlatform ==
                                TargetPlatform.windows) ...[
                          _divider(colors),
                          SwitchListTile.adaptive(
                            secondary: Icon(
                              HookIcons.pip,
                              color: colors.textPrimary,
                            ),
                            title: Text(
                              strings.alwaysOnTop,
                              style: TextStyle(color: colors.textPrimary),
                            ),
                            activeTrackColor: colors.textPrimary,
                            value: ref
                                .watch(localStorageServiceProvider)
                                .getWindowOnTop(),
                            onChanged: (value) async {
                              await ref
                                  .read(localStorageServiceProvider)
                                  .saveWindowOnTop(value);
                              await windowManager.setAlwaysOnTop(value);
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: HookSpace.xxl),
                  _heading(
                    strings.settingsGroupAppearance,
                    colors,
                    HookIcons.palette,
                  ),
                  const SizedBox(height: HookSpace.sm),
                  Material(
                    color: colors.surface,
                    borderRadius: HookRadius.lgAll,
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _toggle(
                          key: 'compact-lists-setting',
                          title: strings.compactLists,
                          description: strings.compactListsDescription,
                          value: ref.watch(compactListsProvider),
                          colors: colors,
                          onChanged: (value) => ref
                              .read(compactListsProvider.notifier)
                              .setEnabled(value),
                        ),
                        _divider(colors),
                        ListTile(
                          key: const ValueKey('appearance-settings-link'),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: HookSpace.lg,
                            vertical: HookSpace.xs,
                          ),
                          leading: Icon(
                            HookIcons.palette,
                            color: colors.textPrimary,
                          ),
                          title: Text(strings.themeSettings),
                          subtitle: Text(strings.themesSubtitle),
                          trailing: const Icon(HookIcons.chevron),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ThemeSettingsScreen(theme: theme),
                            ),
                          ),
                        ),
                        _divider(colors),
                        ListTile(
                          key: const ValueKey('language-setting'),
                          leading: const Icon(HookIcons.language),
                          title: Text(strings.language),
                          subtitle: Text(
                            supportedLanguages
                                    .where(
                                      (item) => item.$1 == locale?.languageCode,
                                    )
                                    .firstOrNull
                                    ?.$2 ??
                                strings.systemLanguage,
                          ),
                          trailing: const Icon(HookIcons.chevron),
                          onTap: () async {
                            final choice = await showModalBottomSheet<String>(
                              context: context,
                              useSafeArea: true,
                              isScrollControlled: true,
                              showDragHandle: true,
                              builder: (context) => SafeArea(
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight:
                                        MediaQuery.sizeOf(context).height * 0.7,
                                  ),
                                  child: ListView(
                                    shrinkWrap: true,
                                    children: [
                                      for (final (code, name) in [
                                        ('system', strings.systemLanguage),
                                        ...supportedLanguages,
                                      ])
                                        ListTile(
                                          title: Text(name),
                                          trailing:
                                              code ==
                                                  (locale?.languageCode ??
                                                      'system')
                                              ? const Icon(HookIcons.check)
                                              : null,
                                          onTap: () =>
                                              Navigator.pop(context, code),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                            if (choice != null && context.mounted) {
                              ref.read(localeProvider.notifier).select(choice);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: HookSpace.xxl),
                  _heading(
                    strings.settingsGroupConnections,
                    colors,
                    HookIcons.link,
                  ),
                  const SizedBox(height: HookSpace.sm),
                  Material(
                    color: colors.surface,
                    borderRadius: HookRadius.lgAll,
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const ValueKey('youtube-account-general-settings'),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: HookSpace.lg,
                        vertical: HookSpace.xs,
                      ),
                      leading: Icon(
                        HookIcons.accountCircle,
                        color: colors.textPrimary,
                      ),
                      title: Text(strings.youtubeAccount),
                      subtitle: Text(strings.youtubeAccountSubtitle),
                      trailing: const Icon(HookIcons.chevron),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => YouTubeAccountScreen(theme: theme),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: HookSpace.xxl),
                  _heading(strings.keyboardShortcuts, colors, HookIcons.window),
                  const SizedBox(height: HookSpace.sm),
                  Text(
                    strings.shortcutsCaption,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: HookType.bodySmall,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: HookSpace.md),
                  _ShortcutList(theme: theme),
                  const SizedBox(height: HookSpace.xxl),
                  const AccountSection(),
                  const SizedBox(height: HookSpace.md),
                  const UpdatesSection(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(String title, HookColors colors, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: HookSpace.xs),
    child: Row(
      children: [
        Icon(icon, size: 20, color: colors.textSecondary),
        const SizedBox(width: HookSpace.sm),
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: HookType.heading,
              letterSpacing: -0.3,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _divider(HookColors colors) => Divider(
    height: 1,
    thickness: 0.7,
    indent: HookSpace.lg,
    endIndent: HookSpace.lg,
    color: colors.border.withValues(alpha: 0.65),
  );

  Widget _toggle({
    required String key,
    required String title,
    required String description,
    required bool value,
    required HookColors colors,
    required ValueChanged<bool> onChanged,
  }) => SwitchListTile.adaptive(
    key: ValueKey(key),
    contentPadding: const EdgeInsets.symmetric(
      horizontal: HookSpace.lg,
      vertical: HookSpace.xs,
    ),
    title: Text(
      title,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: HookType.body,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: HookSpace.xs),
      child: Text(
        description,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: HookType.bodySmall,
          height: 1.32,
        ),
      ),
    ),
    activeTrackColor: colors.primary,
    activeThumbColor: colors.onPrimary,
    value: value,
    onChanged: onChanged,
  );
}

String _qualityLabel(RecommendationQuality quality, AppLocalizations strings) =>
    switch (quality) {
      RecommendationQuality.originalsOnly =>
        strings.recommendationQualityOriginalsOnly,
      RecommendationQuality.preferOriginals =>
        strings.recommendationQualityPreferOriginals,
      RecommendationQuality.allVersions =>
        strings.recommendationQualityAllVersions,
    };

String _qualityHint(RecommendationQuality quality, AppLocalizations strings) =>
    switch (quality) {
      RecommendationQuality.originalsOnly =>
        strings.recommendationQualityOriginalsOnlyHint,
      RecommendationQuality.preferOriginals =>
        strings.recommendationQualityPreferOriginalsHint,
      RecommendationQuality.allVersions =>
        strings.recommendationQualityAllVersionsHint,
    };

/// Reference sheet for the global shortcuts bound in `app.dart`.
///
/// The bindings live above the navigator, so a user cannot discover them from
/// the UI alone; this list is the only place they are documented in the app.
class _ShortcutList extends StatelessWidget {
  const _ShortcutList({required this.theme});

  final HookTheme theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final rows = <(String, String)>[
      ('Space', strings.playPauseShortcut),
      ('←  →', strings.shortcutsSeek),
      ('Ctrl + ←  →', '${strings.previousTrack} / ${strings.next}'),
      ('Ctrl + ↑  ↓', strings.volume),
      ('M', strings.mute),
    ];

    // A key cap is as wide as the shortcut printed on it, so at accessibility
    // text sizes the row runs out of room for the label. Above ~1.3x the keys
    // move onto their own line instead of squeezing the description to nothing.
    final stacked =
        MediaQuery.textScalerOf(context).scale(HookType.label) >
        HookType.label * 1.3;

    return Material(
      color: colors.surface,
      borderRadius: HookRadius.smAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HookSpace.lg,
          vertical: HookSpace.sm,
        ),
        child: Column(
          children: [
            for (final (keys, label) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: HookSpace.sm),
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _KeyCaps(theme: theme, text: keys),
                          const SizedBox(height: HookSpace.xs),
                          Text(
                            label,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: HookType.bodySmall,
                            ),
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          _KeyCaps(theme: theme, text: keys),
                          const SizedBox(width: HookSpace.md),
                          Expanded(
                            child: Text(
                              label,
                              style: TextStyle(
                                color: colors.textSecondary,
                                fontSize: HookType.bodySmall,
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
          ],
        ),
      ),
    );
  }
}

class _KeyCaps extends StatelessWidget {
  const _KeyCaps({required this.theme, required this.text});

  final HookTheme theme;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 92),
      padding: const EdgeInsets.symmetric(
        horizontal: HookSpace.sm,
        vertical: HookSpace.xs,
      ),
      decoration: BoxDecoration(
        color: colors.raised,
        borderRadius: HookRadius.xsAll,
        border: Border.all(color: colors.border),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: HookType.label,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}
