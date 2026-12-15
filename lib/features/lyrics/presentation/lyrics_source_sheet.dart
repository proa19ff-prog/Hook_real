import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/lyrics_client.dart';
import '../domain/lyric_line.dart';
import 'lyrics_preferences_provider.dart';

/// User-facing label for a [LyricsSourcePreference].
String lyricsSourceLabel(
  LyricsSourcePreference source,
  AppLocalizations strings,
) => switch (source) {
  LyricsSourcePreference.auto => strings.lyricsSourceAuto,
  LyricsSourcePreference.appleMusic => 'Apple Music',
  LyricsSourcePreference.musixmatch => 'Musixmatch',
  LyricsSourcePreference.spotify => 'Spotify',
  LyricsSourcePreference.netease => 'NetEase',
  LyricsSourcePreference.lrclib => 'LRCLIB',
  LyricsSourcePreference.qqMusic => 'QQ Music',
  LyricsSourcePreference.kugou => 'Kugou',
  LyricsSourcePreference.genius => 'Genius',
};

/// Concise sync precision label shared between the lyrics bar and source sheet.
String lyricsPrecisionLabel(LyricsResult result, AppLocalizations strings) {
  if (!result.isRealSync) return strings.unsyncedLyrics;
  return switch (result.effectivePrecision) {
    LyricsSyncPrecision.syllable => strings.syllableSyncUpper,
    LyricsSyncPrecision.word => strings.wordSyncUpper,
    LyricsSyncPrecision.line => strings.lineSyncUpper,
    LyricsSyncPrecision.unsynced => strings.unsyncedLyrics,
  };
}

String? _formatSourceDuration(int? ms) {
  if (ms == null || ms <= 0) return null;
  final totalSec = (ms / 1000).round();
  final min = totalSec ~/ 60;
  final sec = (totalSec % 60).toString().padLeft(2, '0');
  return '$min:$sec';
}

Future<void> showLyricsSourceSheet({
  required BuildContext context,
  required HookTheme theme,
  required LyricsSourcePreference current,
  required ValueChanged<LyricsSourcePreference> onSelect,
  MediaTrack? track,
  Duration? queryDuration,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: theme.colors.surface,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => _LyricsSourceSheet(
      theme: theme,
      current: current,
      onSelect: onSelect,
      track: track,
      queryDuration: queryDuration,
    ),
  );
}

typedef _ProbeState = ({bool loading, LyricsResult? result});

class _LyricsSourceSheet extends ConsumerStatefulWidget {
  const _LyricsSourceSheet({
    required this.theme,
    required this.current,
    required this.onSelect,
    this.track,
    this.queryDuration,
  });

  final HookTheme theme;
  final LyricsSourcePreference current;
  final ValueChanged<LyricsSourcePreference> onSelect;
  final MediaTrack? track;
  final Duration? queryDuration;

  @override
  ConsumerState<_LyricsSourceSheet> createState() => _LyricsSourceSheetState();
}

class _LyricsSourceSheetState extends ConsumerState<_LyricsSourceSheet> {
  final Map<LyricsSourcePreference, _ProbeState> _probes = {};

  @override
  void initState() {
    super.initState();
    final track = widget.track;
    if (track != null) {
      _probeProviders(track);
    }
  }

  void _probeProviders(MediaTrack track) {
    final client = ref.read(lyricsClientProvider);
    final trackId = lyricsTrackIdOf(track);
    for (final provider in LyricsSourcePreference.providers) {
      _probes[provider] = (loading: true, result: null);
      unawaited(() async {
        LyricsResult? hit;
        try {
          hit = await client.fetchLyrics(
            trackName: track.title,
            artistName: track.artist,
            duration: widget.queryDuration,
            trackKey: trackId,
            source: provider,
          );
        } catch (_) {
          hit = null;
        }
        if (!mounted) return;
        setState(() {
          _probes[provider] = (loading: false, result: hit);
        });
      }());
    }
  }

  void _pick(LyricsSourcePreference choice) {
    HookHaptics.tap();
    widget.onSelect(choice);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final perTrack = widget.track != null;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.78,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.lyricsSource,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.title,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: HookSpace.xs),
            Text(
              perTrack
                  ? strings.lyricsSourceTrackHint
                  : strings.lyricsSourceSubtitle,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.bodySmall,
              ),
            ),
            const SizedBox(height: HookSpace.lg),
            _SourceTile(
              title: strings.lyricsSourceAuto,
              subtitle: strings.lyricsSourceAutoSubtitle,
              selected: widget.current == LyricsSourcePreference.auto,
              colors: colors,
              leading: Icon(HookIcons.sparkle, color: colors.accent),
              onTap: () => _pick(LyricsSourcePreference.auto),
            ),
            Divider(color: colors.border.withValues(alpha: 0.35), height: 16),
            for (final source in LyricsSourcePreference.providers)
              _buildProviderTile(source, colors, strings, perTrack),
          ],
        ),
      ),
    );
  }

  Widget _buildProviderTile(
    LyricsSourcePreference source,
    HookColors colors,
    AppLocalizations strings,
    bool perTrack,
  ) {
    final probe = _probes[source];
    final result = probe?.result;
    final loading = perTrack && (probe?.loading ?? true);
    String subtitle;
    var dimmed = false;
    if (!perTrack) {
      subtitle = switch (source) {
        LyricsSourcePreference.appleMusic => 'BetterLyrics · Lyrics+',
        LyricsSourcePreference.musixmatch => 'Lyrics+ (word & line)',
        LyricsSourcePreference.spotify => 'Lyrics+ (line sync)',
        LyricsSourcePreference.netease => 'NetEase YRC · LRC',
        LyricsSourcePreference.lrclib => 'LRCLIB Community LRC',
        LyricsSourcePreference.qqMusic => 'QQ Music LRC',
        LyricsSourcePreference.kugou => 'Kugou LRC',
        LyricsSourcePreference.genius => 'Genius (plain text)',
        LyricsSourcePreference.auto => '',
      };
    } else if (loading) {
      subtitle = strings.lyricsSourceSearching;
    } else if (result == null || result.isEmpty) {
      subtitle = strings.lyricsSourceNotFound;
      dimmed = true;
    } else {
      final dur = _formatSourceDuration(result.sourceDurationMs);
      final precision = lyricsPrecisionLabel(result, strings);
      subtitle = dur == null ? precision : '$precision · $dur';
    }

    return _SourceTile(
      key: ValueKey('lyrics-source-option-${source.name}'),
      title: lyricsSourceLabel(source, strings),
      subtitle: subtitle,
      selected: widget.current == source,
      colors: colors,
      dimmed: dimmed,
      trailingBusy: loading,
      leading: Icon(
        HookIcons.lyrics,
        color: dimmed ? colors.textSecondary.withValues(alpha: 0.45) : colors.textPrimary,
      ),
      onTap: () => _pick(source),
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.colors,
    required this.leading,
    required this.onTap,
    this.dimmed = false,
    this.trailingBusy = false,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final HookColors colors;
  final Widget leading;
  final VoidCallback onTap;
  final bool dimmed;
  final bool trailingBusy;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      dense: true,
      visualDensity: VisualDensity.compact,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 0),
      shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
      selected: selected,
      selectedTileColor: colors.accent.withValues(alpha: 0.1),
      leading: leading,
      title: Text(
        title,
        style: TextStyle(
          color: dimmed
              ? colors.textSecondary.withValues(alpha: 0.7)
              : colors.textPrimary,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: Text(
        subtitle,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: dimmed
              ? colors.textSecondary.withValues(alpha: 0.55)
              : colors.textSecondary,
          fontSize: HookType.label,
        ),
      ),
      trailing: trailingBusy
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colors.textSecondary,
              ),
            )
          : selected
          ? Icon(HookIcons.check, color: colors.accent)
          : null,
      onTap: onTap,
    );
  }
}
