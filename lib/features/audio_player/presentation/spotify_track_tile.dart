import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localized_labels.dart';
import '../../../core/ui/hook_chrome.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../../search/presentation/artist_screen.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import 'beat_bars.dart';
import 'player_state_provider.dart';
import 'sleep_timer_provider.dart';
import 'track_downloads_provider.dart';

/// Spotify-inspired, reusable track row used by discovery, collections and the
/// play queue. One visual language also means a long press exposes the same
/// actions everywhere a track appears.
class SpotifyTrackTile extends ConsumerWidget {
  final HookTheme theme;
  final MediaTrack track;
  final VoidCallback? onTap;
  final VoidCallback? onFindArtist;
  final bool showDuration;
  final bool showArtwork;
  final bool showSource;
  final bool isCurrent;
  final bool artistTappable;
  final bool selectionMode;
  final bool selected;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;

  const SpotifyTrackTile({
    super.key,
    required this.theme,
    required this.track,
    this.onTap,
    this.onFindArtist,
    this.showDuration = true,
    this.showArtwork = true,
    this.showSource = false,
    this.isCurrent = false,
    this.artistTappable = false,
    this.selectionMode = false,
    this.selected = false,
    this.onLongPress,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
  });

  static String formatDuration(Duration duration) {
    if (duration == Duration.zero) return '';
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder<bool>(
      valueListenable: HookDensity.compactListenable,
      builder: (context, compact, _) => _buildTile(context, ref, compact),
    );
  }

  Widget _buildTile(BuildContext context, WidgetRef ref, bool compact) {
    final colors = theme.colors;
    final strings = AppLocalizations.of(context);
    final isPlayingTrack =
        isCurrent ||
        ref.watch(
          currentTrackProvider.select(
            (playing) => playing?.id == track.id && playing?.source == track.source,
          ),
        );
    final isFavorite = ref.watch(
      favoritesProvider.select(
        (tracks) => tracks.any(
          (item) => item.id == track.id && item.source == track.source,
        ),
      ),
    );
    // Live offline state: saving progress and failures are as visible as the
    // finished badge, so a download tap never looks like it did nothing.
    final downloadState = ref.watch(
      trackDownloadsProvider.select(
        (downloads) => downloads[TrackDownloadsNotifier.keyOf(track)],
      ),
    );
    final downloadStatus =
        downloadState?.status ?? TrackDownloadStatus.notDownloaded;
    final duration = formatDuration(track.duration);
    final subtitleRest = [
      if (showSource)
        track.source.labelFor(strings)
      else if (track.album?.isNotEmpty == true)
        track.album!,
    ].where((part) => part.isNotEmpty).join(' • ');
    final subtitleText = [
      track.artist.trim(),
      if (subtitleRest.isNotEmpty) subtitleRest,
    ].where((part) => part.isNotEmpty).join(' • ');
    final subtitleStyle = TextStyle(
      color: colors.textSecondary,
      fontSize: compact ? HookType.label : HookType.bodySmall,
      height: compact ? 1.15 : 1.2,
    );
    final basePadding = padding.resolve(Directionality.of(context));
    final verticalPadding = compact
        ? (basePadding.top * 0.4).clamp(2.0, 6.0)
        : basePadding.top;
    final effectivePadding = EdgeInsets.fromLTRB(
      basePadding.left,
      verticalPadding,
      basePadding.right,
      compact ? (basePadding.bottom * 0.4).clamp(2.0, 6.0) : basePadding.bottom,
    );
    final artworkSize = compact ? 40.0 : 48.0;
    final artworkRadius = compact ? 8.0 : 9.5;

    return Semantics(
      button: true,
      selected: selected,
      label: strings.trackSemantics(track.title, track.artist),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          onLongPress:
              onLongPress ??
              () => showSpotifyTrackActions(
                context,
                ref,
                theme: theme,
                track: track,
                onFindArtist: onFindArtist,
              ),
          child: Container(
            padding: effectivePadding,
            decoration: BoxDecoration(
              color: isPlayingTrack
                  ? colors.accent.withValues(alpha: 0.10)
                  : selected
                  ? colors.primary.withValues(alpha: 0.14)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              border: selected
                  ? Border.all(
                      color: colors.primary.withValues(alpha: 0.55),
                      width: 1,
                    )
                  : null,
            ),
            child: Row(
              children: [
                if (showArtwork) ...[
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.45),
                        width: 0.6,
                      ),
                    ),
                    child: Stack(
                      children: [
                        TrackArtwork(
                          url: track.artworkUrl,
                          artist: track.artist,
                          title: track.title,
                          duration: track.duration,
                          size: artworkSize,
                          borderRadius: BorderRadius.circular(artworkRadius),
                          placeholderColor: colors.surface,
                          iconColor: colors.textSecondary,
                        ),
                        if (isPlayingTrack)
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.58),
                                borderRadius: BorderRadius.circular(
                                  artworkRadius,
                                ),
                              ),
                              child: Center(
                                child: ref.watch(isTrackLoadingProvider)
                                    ? SizedBox.square(
                                        dimension: compact ? 16 : 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                          semanticsLabel: strings.loading,
                                        ),
                                      )
                                    : MediaQuery.disableAnimationsOf(context)
                                    ? Icon(
                                        HookIcons.waveform,
                                        size: compact ? 17 : 20,
                                        color: Colors.white.withValues(
                                          alpha: ref.watch(isPlayingProvider)
                                              ? 1.0
                                              : BeatBars.pausedOpacity,
                                        ),
                                      )
                                    : BeatBars(
                                        playing: ref.watch(isPlayingProvider),
                                        color: Colors.white,
                                        height: compact ? 28 : 34,
                                      ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  SizedBox(width: compact ? 10 : 12),
                ],
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: compact ? HookType.body - 1 : HookType.body,
                          height: 1.2,
                          fontWeight: isPlayingTrack
                              ? FontWeight.w700
                              : FontWeight.w600,
                        ),
                      ),
                      SizedBox(height: compact ? 1 : 3),
                      if (artistTappable)
                        InteractiveArtistText(
                          artist: track.artist,
                          artistId: ytArtistIdOf(track),
                          theme: theme,
                          rest: subtitleRest,
                          style: subtitleStyle,
                          onArtistTap: onFindArtist != null
                              ? (_) => onFindArtist!()
                              : null,
                        )
                      else
                        Text(
                          subtitleText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: subtitleStyle,
                        ),
                    ],
                  ),
                ),
                if (downloadStatus == TrackDownloadStatus.downloading)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            value: (downloadState?.progress ?? 0) > 0
                                ? downloadState!.progress
                                : null,
                            strokeWidth: 2,
                            color: colors.primary,
                            backgroundColor: colors.border,
                          ),
                        ),
                        if ((downloadState?.progress ?? 0) > 0)
                          Padding(
                            padding: const EdgeInsets.only(left: 4),
                            child: Text(
                              '${(downloadState!.progress * 100).round()}%',
                              style: TextStyle(
                                color: colors.primary,
                                fontSize: HookType.caption,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  )
                else if (downloadStatus == TrackDownloadStatus.downloaded)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      HookIcons.downloadDone,
                      color: colors.primary,
                      size: 15,
                    ),
                  )
                else if (downloadStatus == TrackDownloadStatus.failed)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      HookIcons.warning,
                      color: colors.danger,
                      size: 15,
                    ),
                  ),
                if (isFavorite)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Icon(
                      HookIcons.heartFilled,
                      color: colors.primary,
                      size: 15,
                    ),
                  ),
                if (showDuration && duration.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      duration,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: HookType.label,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                const SizedBox(width: 2),
                if (selectionMode)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: AnimatedContainer(
                      duration: HookMotion.fast,
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? colors.primary : Colors.transparent,
                        border: Border.all(
                          color: selected
                              ? colors.primary
                              : colors.textSecondary.withValues(alpha: 0.7),
                          width: 1.4,
                        ),
                      ),
                      child: selected
                          ? Icon(
                              HookIcons.check,
                              size: 14,
                              color: colors.onPrimary,
                            )
                          : null,
                    ),
                  )
                else
                  IconButton(
                    tooltip: strings.trackActions,
                    padding: EdgeInsets.zero,
                    constraints: BoxConstraints(
                      minWidth: 44,
                      minHeight: compact ? 34 : 44,
                    ),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      HookIcons.more,
                      color: colors.textSecondary,
                      size: 19,
                    ),
                    onPressed: () => showSpotifyTrackActions(
                      context,
                      ref,
                      theme: theme,
                      track: track,
                      onFindArtist: onFindArtist,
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

Future<void> showSpotifyTrackActions(
  BuildContext context,
  WidgetRef ref, {
  required HookTheme theme,
  required MediaTrack track,
  VoidCallback? onFindArtist,
}) async {
  final colors = theme.colors;
  final strings = AppLocalizations.of(context);
  final isFavorite = ref
      .read(favoritesProvider)
      .any((item) => item.id == track.id && item.source == track.source);
  final isDisliked =
      ref.read(localStorageServiceProvider).isDislikedArtist(track.artist);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(HookRadius.lg)),
    ),
    builder: (_) => Consumer(
      builder: (sheetContext, sheetRef, _) {
        final downloads = sheetRef.watch(trackDownloadsProvider);
        final dlState =
            downloads[TrackDownloadsNotifier.keyOf(track)] ??
            const TrackDownloadState();
        if (dlState.status == TrackDownloadStatus.notDownloaded &&
            !downloads.containsKey(TrackDownloadsNotifier.keyOf(track))) {
          Future.microtask(
            () => sheetRef.read(trackDownloadsProvider.notifier).refresh(track),
          );
        }
        final isDownloading = dlState.status == TrackDownloadStatus.downloading;
        final isDownloaded = dlState.status == TrackDownloadStatus.downloaded;
        final isFailed = dlState.status == TrackDownloadStatus.failed;
        final String? dlSubtitle = isDownloading
            ? '${(dlState.progress * 100).round()}%'
            : (isDownloaded && dlState.bitrateKbps != null
                  ? '${dlState.bitrateKbps} kbps'
                  : null);

        return HookActionSheetBody(
          colors: colors,
          header: Row(
            children: [
              TrackArtwork(
                url: track.artworkUrl,
                artist: track.artist,
                title: track.title,
                duration: track.duration,
                size: 52,
                borderRadius: HookRadius.smAll,
                placeholderColor: colors.background,
                iconColor: colors.textSecondary,
              ),
              const SizedBox(width: HookSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: HookType.heading,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    InkWell(
                      borderRadius: HookRadius.xsAll,
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        (onFindArtist ??
                                () => showArtistPickerOrOpen(
                                      context,
                                      theme,
                                      track.artist,
                                      artistId: ytArtistIdOf(track),
                                    ))
                            .call();
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                track.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: HookType.bodySmall,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              HookIcons.forward,
                              size: 13,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          groups: [
            HookActionGroup(
              title: strings.playbackGroupTitle,
              items: [
                HookActionItem(
                  icon: HookIcons.waveform,
                  label: strings.startWaveFromTrack,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    ref.read(queueProvider.notifier).startWave(track);
                  },
                ),
                HookActionItem(
                  icon: HookIcons.playlist,
                  label: strings.addToQueue,
                  onTap: () {
                    ref.read(queueProvider.notifier).addToQueue(track);
                    Navigator.of(sheetContext).pop();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(strings.addedToQueue(track.title)),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                ),
              ],
            ),
            HookActionGroup(
              title: strings.saveGroupTitle,
              items: [
                HookActionItem(
                  icon: isFavorite ? HookIcons.heartFilled : HookIcons.heart,
                  label: isFavorite ? strings.removeFavorite : strings.addFavorite,
                  color: isFavorite ? colors.primary : null,
                  onTap: () {
                    HookHaptics.tap();
                    ref.read(favoritesProvider.notifier).toggleFavorite(track);
                    Navigator.of(sheetContext).pop();
                  },
                ),
                HookActionItem(
                  icon: HookIcons.queue,
                  label: strings.addToPlaylist,
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    await chooseTrackPlaylist(context, ref, theme, track);
                  },
                ),
                HookActionItem(
                  icon: isDownloaded
                      ? HookIcons.downloadDone
                      : HookIcons.download,
                  label: isDownloading
                      ? strings.downloading
                      : isDownloaded
                      ? strings.downloaded
                      : isFailed
                      ? strings.downloadFailed
                      : strings.download,
                  subtitle: dlSubtitle,
                  color: isDownloaded
                      ? colors.primary
                      : isFailed
                      ? colors.danger
                      : null,
                  busy: isDownloading,
                  onTap: () {
                    final notifier = sheetRef.read(
                      trackDownloadsProvider.notifier,
                    );
                    if (isDownloading) return;
                    if (isDownloaded) {
                      notifier.remove(track);
                      Navigator.of(sheetContext).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(strings.trackRemovedFromCache),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } else {
                      notifier.download(track);
                    }
                  },
                ),
              ],
            ),
            HookActionGroup(
              title: strings.moreGroupTitle,
              items: [
                HookActionItem(
                  icon: HookIcons.social,
                  label: strings.goToArtist,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    (onFindArtist ??
                            () => showArtistPickerOrOpen(
                                  context,
                                  theme,
                                  track.artist,
                                  artistId: ytArtistIdOf(track),
                                ))
                        .call();
                  },
                ),
                HookActionItem(
                  icon: HookIcons.dice,
                  label: strings.sleepTimer,
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    showSleepTimerSheet(context, strings);
                  },
                ),
                HookActionItem(
                  icon: HookIcons.thumbDown,
                  label: isDisliked ? strings.dislikeRemove : strings.dislike,
                  color: isDisliked ? colors.danger : colors.textSecondary,
                  onTap: () {
                    ref
                        .read(localStorageServiceProvider)
                        .toggleDislikedArtist(track.artist);
                    Navigator.of(sheetContext).pop();
                    if (!isDisliked) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(strings.dislikeSaved(track.artist)),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

/// Sleep timer options in a compact modal: presets plus "until the track
/// ends", with the running countdown shown as the sheet's subtitle.
void showSleepTimerSheet(
  BuildContext context,
  AppLocalizations strings,
) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) => Consumer(
      builder: (context, ref, _) {
        final timer = ref.watch(sleepTimerProvider);
        final remaining = timer.remaining;
        final options = <Duration>[
          const Duration(minutes: 15),
          const Duration(minutes: 30),
          const Duration(minutes: 45),
          const Duration(hours: 1),
        ];
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  timer.untilEnd
                      ? strings.sleepUntilTrackEnd
                      : remaining == null
                      ? strings.sleepTimer
                      : '${strings.sleepTimer} · '
                          '${remaining.inMinutes}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final option in options)
                      ActionChip(
                        label: Text(strings.sleepMinutes(
                          option.inMinutes >= 60
                              ? '${option.inHours} h'
                              : '${option.inMinutes} min',
                        )),
                        onPressed: () {
                          ref.read(sleepTimerProvider.notifier).start(option);
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                    ActionChip(
                      label: Text(strings.sleepUntilTrackEnd),
                      onPressed: () {
                        ref
                            .read(sleepTimerProvider.notifier)
                            .startUntilTrackEnd();
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                    if (timer.active)
                      ActionChip(
                        label: Text(strings.sleepCancel),
                        onPressed: () {
                          ref.read(sleepTimerProvider.notifier).cancel();
                          Navigator.of(sheetContext).pop();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

Future<void> chooseTrackPlaylist(
  BuildContext context,
  WidgetRef ref,
  HookTheme theme,
  MediaTrack track,
) async {
  final playlists = ref.read(playlistsProvider);
  final colors = theme.colors;
  final strings = AppLocalizations.of(context);
  if (playlists.isEmpty) {
    final nameController = TextEditingController(text: strings.myPlaylist);
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: colors.surface,
        title: Text(
          strings.newPlaylist,
          style: TextStyle(color: colors.textPrimary),
        ),
        content: TextField(
          controller: nameController,
          autofocus: true,
          style: TextStyle(color: colors.textPrimary),
          decoration: InputDecoration(hintText: strings.name),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(nameController.text),
            child: Text(strings.create),
          ),
        ],
      ),
    );
    nameController.dispose();
    if (name == null || name.trim().isEmpty) return;
    await ref.read(playlistsProvider.notifier).savePlaylist(name.trim(), [
      track,
    ]);
    return;
  }

  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            child: Text(
              strings.addToPlaylist,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final entry in playlists.entries)
            ListTile(
              leading: Icon(
                HookIcons.playlist,
                color: colors.primary,
              ),
              title: Text(
                entry.key,
                style: TextStyle(color: colors.textPrimary),
              ),
              subtitle: Text(
                strings.tracksCount(entry.value.length),
                style: TextStyle(color: colors.textSecondary),
              ),
              onTap: () async {
                final alreadyAdded = entry.value.any(
                  (item) => item.id == track.id && item.source == track.source,
                );
                if (!alreadyAdded) {
                  await ref.read(playlistsProvider.notifier).savePlaylist(
                    entry.key,
                    [...entry.value, track],
                  );
                }
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              },
            ),
        ],
      ),
    ),
  );
}

