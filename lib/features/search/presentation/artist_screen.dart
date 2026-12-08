import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_tokens.dart';

import '../../artwork/artwork_service.dart';
import '../../audio_player/presentation/mini_player.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../extractor/models/media_track.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../core/ui/hook_icons.dart';

/// Pushes the artist page from any track tile or sheet.
void openArtistScreen(BuildContext context, HookTheme theme, String artistName) {
  final name = artistName.trim();
  if (name.isEmpty) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ArtistScreen(theme: theme, artistName: name),
    ),
  );
}

/// Opens the artist screen for [artistName]. If [artistName] contains
/// multiple collaborators (e.g. "MadK1d и Villian"), presents a bottom sheet
/// to pick the intended performer instead of combining them into one page.
Future<void> showArtistPickerOrOpen(
  BuildContext context,
  HookTheme theme,
  String artistName,
) async {
  final artists = ArtworkService.splitArtists(artistName);
  if (artists.isEmpty) return;
  if (artists.length == 1) {
    openArtistScreen(context, theme, artists.first);
    return;
  }

  final colors = theme.colors;
  final strings = AppLocalizations.of(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetContext) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 34,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                strings.goToArtist,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: HookType.heading,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 8),
            for (final name in artists)
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                leading: TrackArtwork(
                  url: '',
                  artist: name,
                  title: '',
                  size: 40,
                  borderRadius: BorderRadius.circular(20),
                  placeholderColor: colors.background,
                  iconColor: colors.textSecondary,
                ),
                title: Text(
                  name,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: HookType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: Icon(
                  HookIcons.forward,
                  size: 18,
                  color: colors.textSecondary,
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  openArtistScreen(context, theme, name);
                },
              ),
          ],
        ),
      ),
    ),
  );
}

/// Renders an artist credit line where each collaborator's name can be
/// tapped individually to navigate to that artist's discography page.
///
/// If there are multiple artists (e.g. "MadK1d и Villian"), each performer
/// gets their own tap gesture instead of merging them into one destination.
class InteractiveArtistText extends StatefulWidget {
  final String artist;
  final String? rest;
  final HookTheme theme;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final void Function(String artistName)? onArtistTap;
  final VoidCallback? onLongPress;

  const InteractiveArtistText({
    super.key,
    required this.artist,
    required this.theme,
    required this.style,
    this.rest,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.onArtistTap,
    this.onLongPress,
  });

  @override
  State<InteractiveArtistText> createState() => _InteractiveArtistTextState();
}

class _InteractiveArtistTextState extends State<InteractiveArtistText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  void _clearRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final text = widget.artist.trim();
    if (text.isEmpty) {
      return Text(
        widget.rest ?? '',
        maxLines: widget.maxLines,
        overflow: widget.overflow,
        style: widget.style,
      );
    }

    final delimiterPattern = RegExp(
      r'(\s*(?:[,;&/]|(?:\s+(?:feat\.?|ft\.?|and|with|vs\.?|versus|x|и)(?=\s|$)))\s*)',
      caseSensitive: false,
    );

    final spans = <InlineSpan>[];
    final matches = delimiterPattern.allMatches(text).toList();
    var lastIndex = 0;

    void addArtistSpan(String name) {
      final cleanName = name
          .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), '')
          .replaceAll(RegExp(r'\s*-\s*topic$', caseSensitive: false), '')
          .replaceAll(RegExp(r'vevo$', caseSensitive: false), '')
          .trim();
      if (cleanName.isEmpty) {
        spans.add(TextSpan(text: name));
        return;
      }
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          HookHaptics.tap();
          if (widget.onArtistTap != null) {
            widget.onArtistTap!(cleanName);
          } else {
            openArtistScreen(context, widget.theme, cleanName);
          }
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: name,
          recognizer: recognizer,
        ),
      );
    }

    for (final match in matches) {
      if (match.start > lastIndex) {
        addArtistSpan(text.substring(lastIndex, match.start));
      }
      spans.add(TextSpan(text: match.group(0)));
      lastIndex = match.end;
    }

    if (lastIndex < text.length) {
      addArtistSpan(text.substring(lastIndex));
    }

    final rest = widget.rest?.trim();
    if (rest != null && rest.isNotEmpty) {
      spans.add(TextSpan(text: ' • $rest'));
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: widget.onLongPress ??
          () {
            final list = ArtworkService.splitArtists(widget.artist);
            if (list.length > 1) {
              showArtistPickerOrOpen(context, widget.theme, widget.artist);
            }
          },
      child: Text.rich(
        TextSpan(children: spans),
        maxLines: widget.maxLines,
        overflow: widget.overflow,
        style: widget.style,
      ),
    );
  }
}

/// Minimalist, unmistakable tappable artist card used in search discovery
/// ([compact] = false) and horizontal artist strips in search results
/// ([compact] = true).
class HookArtistCard extends StatelessWidget {
  const HookArtistCard({
    super.key,
    required this.theme,
    required this.name,
    this.artworkUrl = '',
    this.sampleTrackTitle,
    this.sampleTrackDuration,
    this.compact = false,
    required this.onTap,
  });

  final HookTheme theme;
  final String name;
  final String artworkUrl;
  final String? sampleTrackTitle;
  final Duration? sampleTrackDuration;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    final radius = compact ? BorderRadius.circular(14) : HookRadius.mdAll;
    final avatarSize = compact ? 36.0 : 62.0;

    final avatar = Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: colors.border.withValues(alpha: 0.5),
          width: 0.65,
        ),
      ),
      child: TrackArtwork(
        url: artworkUrl,
        artist: name,
        title: sampleTrackTitle,
        duration: sampleTrackDuration,
        size: avatarSize,
        borderRadius: BorderRadius.circular(avatarSize / 2),
        placeholderColor: colors.background,
        iconColor: colors.textSecondary,
      ),
    );

    return Material(
      color: colors.surface.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: colors.border.withValues(alpha: 0.55),
          width: 0.65,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          HookHaptics.tap();
          onTap();
        },
        borderRadius: radius,
        child: compact
            ? Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    avatar,
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      HookIcons.forward,
                      size: 14,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              )
            : SizedBox(
                width: 106,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 12, 10, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      avatar,
                      const SizedBox(height: 8),
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: HookType.caption + 1,
                          fontWeight: FontWeight.w600,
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

/// All findable recordings by one artist: structured catalog discography
/// merged with a multi-source search, playable as a list or as a wave seed.
class ArtistScreen extends ConsumerStatefulWidget {
  final HookTheme theme;
  final String artistName;

  const ArtistScreen({
    super.key,
    required this.theme,
    required this.artistName,
  });

  @override
  ConsumerState<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends ConsumerState<ArtistScreen> {
  List<MediaTrack>? _tracks;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final tracks = await ref
          .read(streamResolverProvider)
          .artistTracks(widget.artistName);
      if (!mounted) return;
      setState(() => _tracks = tracks);
      final first = tracks.firstOrNull;
      if (first != null) {
        // Warm the leading result like the search screen does after a query.
        ref.read(audioPlayerServiceProvider).prefetch([first]);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _tracks = const [];
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final tracks = _tracks;
    final leadTrack = tracks == null || tracks.isEmpty
        ? null
        : tracks.firstWhere(
            (t) => ArtworkService.isUsable(t.artworkUrl),
            orElse: () => tracks.first,
          );
    final artwork = leadTrack?.artworkUrl ?? '';

    return Scaffold(
      backgroundColor: colors.background,
      bottomNavigationBar: PlaybackDock(theme: widget.theme),
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: [
                    HookGlassCircleButton(
                      tooltip: strings.back,
                      icon: HookIcons.back,
                      color: colors.textPrimary,
                      fillColor: colors.surface.withValues(alpha: 0.78),
                      borderColor: colors.border.withValues(alpha: 0.55),
                      diameter: 40,
                      iconSize: 19,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 10, 24, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.border.withValues(alpha: 0.6),
                          width: 0.8,
                        ),
                      ),
                      child: TrackArtwork(
                        url: artwork,
                        artist: leadTrack?.artist ?? widget.artistName,
                        title: leadTrack?.title,
                        duration: leadTrack?.duration,
                        size: 104,
                        borderRadius: BorderRadius.circular(52),
                        placeholderColor: colors.surface,
                        iconColor: colors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.artistName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 25,
                        height: 1.15,
                        letterSpacing: -0.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tracks == null
                          ? strings.searchingSources
                          : strings.artistTracksCount(tracks.length),
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: HookType.bodySmall,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (tracks != null && tracks.isNotEmpty) ...[
                          FilledButton.icon(
                            onPressed: () {
                              HookHaptics.tap();
                              ref
                                  .read(queueProvider.notifier)
                                  .playQueue(tracks, startIndex: 0);
                            },
                            style: FilledButton.styleFrom(
                              backgroundColor: colors.textPrimary,
                              foregroundColor: colors.background,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(HookIcons.play, size: 18),
                            label: Text(
                              strings.play,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        FilledButton.tonalIcon(
                          onPressed: tracks == null || tracks.isEmpty
                              ? null
                              : () {
                                  HookHaptics.tap();
                                  ref
                                      .read(queueProvider.notifier)
                                      .startWave(tracks.first);
                                },
                          style: FilledButton.styleFrom(
                            backgroundColor: colors.primary.withValues(
                              alpha: 0.14,
                            ),
                            foregroundColor: colors.primary,
                            disabledBackgroundColor: colors.surface,
                            disabledForegroundColor: colors.textSecondary,
                            shape: StadiumBorder(
                              side: BorderSide(
                                color: colors.primary.withValues(alpha: 0.32),
                                width: 0.75,
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 18,
                              vertical: 12,
                            ),
                          ),
                          icon: const Icon(HookIcons.waveform, size: 19),
                          label: Text(
                            strings.waveFromArtist,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (tracks != null && tracks.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
                  child: Text(
                    strings.popularTracksUpper,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: HookType.label,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
              ),
            if (tracks == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else if (tracks.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    _failed ? strings.searchUnavailable : strings.playlistEmpty,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (context, index) => SpotifyTrackTile(
                  theme: widget.theme,
                  track: tracks[index],
                  onTap: () => ref
                      .read(queueProvider.notifier)
                      .playQueue(tracks, startIndex: index),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 60)),
          ],
        ),
      ),
    );
  }
}
