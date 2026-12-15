import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../../core/ui/hook_glass.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../artwork/artwork_service.dart';
import '../../audio_player/presentation/mini_player.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../extractor/artist_identity.dart';
import '../../extractor/models/media_track.dart';
import '../../extractor/sources/youtube_innertube.dart';
import '../../extractor/stream_resolver.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';

/// Only YouTube Music channel ids are valid artist browse ids; catalog ids
/// (iTunes artistId) must never be sent to the YouTube profile loader.
String? _ytBrowseId(String? raw) {
  final id = (raw ?? '').trim();
  return id.startsWith('UC') && id.length > 2 ? id : null;
}

/// YouTube Music channel id of the track's primary artist, when the track
/// came from YouTube Music. Other sources carry different id namespaces, so
/// their artist ids are never forwarded to the artist screen.
String? ytArtistIdOf(MediaTrack? track) {
  if (track == null || track.source != TrackSource.youtubeMusic) return null;
  return _ytBrowseId(track.artistId);
}

/// Channel id for [artistName] taken from [track], but only when that name is
/// the track's primary credit — YouTube artist runs carry the primary
/// performer's channel id, not a guest's.
String? ytPrimaryArtistIdFor(MediaTrack? track, String artistName) {
  final id = ytArtistIdOf(track);
  if (id == null) return null;
  final credits = ArtistIdentity.credits(track!.artist);
  if (credits.isEmpty) return null;
  return ArtistIdentity.artistKey(credits.first) ==
          ArtistIdentity.artistKey(artistName)
      ? id
      : null;
}

/// Pushes the artist page from any track tile, artist card, or sheet.
void openArtistScreen(
  BuildContext context,
  HookTheme theme,
  String artistName, {
  String? browseId,
  String? initialArtworkUrl,
}) {
  final name = artistName.trim();
  if (name.isEmpty) return;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ArtistScreen(
        theme: theme,
        artistName: name,
        browseId: _ytBrowseId(browseId),
        initialArtworkUrl: initialArtworkUrl,
      ),
    ),
  );
}

/// Opens the artist screen for [artistName]. If [artistName] contains
/// multiple collaborators (e.g. "MadK1d и Villian"), presents a bottom sheet
/// to pick the intended performer instead of combining them into one page.
///
/// [artistId] is the YouTube Music channel id of the primary credit, when
/// known; it is forwarded only to that primary performer and ignored for the
/// other collaborators.
Future<void> showArtistPickerOrOpen(
  BuildContext context,
  HookTheme theme,
  String artistName, {
  String? artistId,
}) async {
  final artists = ArtworkService.splitArtists(artistName);
  if (artists.isEmpty) return;
  final primaryKey = ArtistIdentity.artistKey(artists.first);
  final primaryBrowseId = _ytBrowseId(artistId);
  if (artists.length == 1) {
    openArtistScreen(context, theme, artists.first, browseId: primaryBrowseId);
    return;
  }

  final colors = theme.colors;
  final strings = AppLocalizations.of(context);
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    showDragHandle: false,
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
                  borderRadius: BorderRadius.circular(10),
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
                  openArtistScreen(
                    context,
                    theme,
                    name,
                    browseId: ArtistIdentity.artistKey(name) == primaryKey
                        ? primaryBrowseId
                        : null,
                  );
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

  /// YouTube Music channel id of the primary credited performer, when known.
  final String? artistId;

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
    this.artistId,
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
    var primarySpanPending = true;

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
      final isPrimary = primarySpanPending;
      primarySpanPending = false;
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          HookHaptics.tap();
          if (widget.onArtistTap != null) {
            widget.onArtistTap!(cleanName);
          } else {
            openArtistScreen(
              context,
              widget.theme,
              cleanName,
              browseId: isPrimary ? widget.artistId : null,
            );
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
              showArtistPickerOrOpen(
                context,
                widget.theme,
                widget.artist,
                artistId: widget.artistId,
              );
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
    if (compact) {
      final radius = BorderRadius.circular(13);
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
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TrackArtwork(
                  url: artworkUrl,
                  artist: name,
                  title: sampleTrackTitle,
                  duration: sampleTrackDuration,
                  size: 34,
                  borderRadius: BorderRadius.circular(9),
                  placeholderColor: colors.background,
                  iconColor: colors.textSecondary,
                ),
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
          ),
        ),
      );
    }

    // BitChord editorial card: clean rounded-square full-width photo + title.
    return SizedBox(
      width: 112,
      child: InkWell(
        onTap: () {
          HookHaptics.tap();
          onTap();
        },
        borderRadius: BorderRadius.circular(14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: colors.border.withValues(alpha: 0.45),
                  width: 0.65,
                ),
              ),
              child: TrackArtwork(
                url: artworkUrl,
                artist: name,
                title: sampleTrackTitle,
                duration: sampleTrackDuration,
                size: 112,
                borderRadius: BorderRadius.circular(14),
                placeholderColor: colors.surface,
                iconColor: colors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.bodySmall - 0.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Adaptive color scheme extracted from an artist's hero photo or cover art.
class _ArtistAdaptivePalette {
  const _ArtistAdaptivePalette({
    required this.background,
    required this.cardSurface,
    required this.pillSurface,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.border,
    required this.fromArtwork,
  });

  final Color background;
  final Color cardSurface;
  final Color pillSurface;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final Color border;
  final bool fromArtwork;

  static final Map<String, _ArtistAdaptivePalette> _cache = {};

  factory _ArtistAdaptivePalette.fromTheme(HookTheme theme) {
    final c = theme.colors;
    return _ArtistAdaptivePalette(
      background: c.background,
      cardSurface: c.surface,
      pillSurface: c.textPrimary.withValues(alpha: 0.09),
      accent: c.primary,
      textPrimary: c.textPrimary,
      textSecondary: c.textSecondary,
      border: c.border.withValues(alpha: 0.55),
      fromArtwork: false,
    );
  }

  static Future<_ArtistAdaptivePalette?> extract(String rawUrl) async {
    final url = TrackArtwork.getHighResUrl(rawUrl);
    if (url.isEmpty) return null;
    final hit = _cache[url];
    if (hit != null) return hit;

    try {
      final palette = await PaletteGenerator.fromImageProvider(
        ResizeImage(NetworkImage(url), width: 64, height: 64),
        maximumColorCount: 8,
      );
      final derived = fromGenerator(palette);
      if (_cache.length >= 60) _cache.remove(_cache.keys.first);
      _cache[url] = derived;
      return derived;
    } catch (_) {
      return null;
    }
  }

  /// Derives rich BitChord-style dark moody background + tinted surface + warm
  /// light accent directly from [palette].
  static _ArtistAdaptivePalette fromGenerator(PaletteGenerator palette) {
    final bgAnchor = palette.darkVibrantColor?.color ??
        palette.dominantColor?.color ??
        palette.vibrantColor?.color ??
        palette.mutedColor?.color ??
        const Color(0xFF1A1416);

    final accentAnchor = palette.lightVibrantColor?.color ??
        palette.vibrantColor?.color ??
        palette.lightMutedColor?.color ??
        palette.dominantColor?.color ??
        const Color(0xFFE8A89A);

    final bgHsl = HSLColor.fromColor(bgAnchor);
    final background = bgHsl
        .withSaturation(bgHsl.saturation.clamp(0.18, 0.44))
        .withLightness(bgHsl.lightness.clamp(0.085, 0.14))
        .toColor();

    final accHsl = HSLColor.fromColor(accentAnchor);
    final accent = accHsl
        .withSaturation(accHsl.saturation.clamp(0.38, 0.72))
        .withLightness(accHsl.lightness.clamp(0.64, 0.78))
        .toColor();

    final cardBase = bgHsl
        .withSaturation(bgHsl.saturation.clamp(0.16, 0.40))
        .withLightness((bgHsl.lightness.clamp(0.085, 0.14) + 0.055))
        .toColor();
    final cardSurface = Color.alphaBlend(
      accent.withValues(alpha: 0.06),
      cardBase,
    );

    const textPrimary = Color(0xFFF8F8FB);
    final textSecondary = Color.lerp(
      const Color(0xFFB3B3BD),
      accent,
      0.16,
    )!;

    return _ArtistAdaptivePalette(
      background: background,
      cardSurface: cardSurface,
      pillSurface: Colors.white.withValues(alpha: 0.11),
      accent: accent,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      border: Colors.white.withValues(alpha: 0.09),
      fromArtwork: true,
    );
  }

  HookTheme applyTo(HookTheme base) {
    if (!fromArtwork) return base;
    return base.copyWith(
      isDark: true,
      colors: base.colors.copyWith(
        background: background,
        surface: cardSurface,
        surfaceGlass: cardSurface.withValues(alpha: 0.78),
        primary: accent,
        secondary: accent,
        accent: accent,
        textPrimary: textPrimary,
        textSecondary: textSecondary,
        border: border,
      ),
    );
  }
}

/// All findable recordings by one artist: YouTube Music artist profile
/// (full-bleed portrait, discography, similar artists, bio) merged with the
/// multi-source resolver catalog, dynamically adapting the page's color
/// palette to match the artist's visual imagery.
class ArtistScreen extends ConsumerStatefulWidget {
  final HookTheme theme;
  final String artistName;
  final String? browseId;
  final String? initialArtworkUrl;
  final Future<InnertubeArtistProfile?> Function(
    String name, {
    String? browseId,
  })? profileLoader;

  const ArtistScreen({
    super.key,
    required this.theme,
    required this.artistName,
    this.browseId,
    this.initialArtworkUrl,
    this.profileLoader,
  });

  @override
  ConsumerState<ArtistScreen> createState() => _ArtistScreenState();
}

class _ArtistScreenState extends ConsumerState<ArtistScreen> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _pinnedTitle = ValueNotifier<bool>(false);

  List<MediaTrack>? _tracks;
  InnertubeArtistProfile? _profile;
  bool _failed = false;
  bool _tracksExpanded = false;
  bool _bioExpanded = false;

  _ArtistAdaptivePalette? _adaptivePalette;
  String? _paletteSourceUrl;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    final cachedAvatar = YouTubeInnertube.cachedArtistAvatar(widget.artistName);
    final seedUrl = (widget.initialArtworkUrl ?? '').isNotEmpty
        ? widget.initialArtworkUrl!
        : (cachedAvatar ?? '');
    if (seedUrl.isNotEmpty) {
      _refreshPalette(seedUrl);
    }
    _load();
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _pinnedTitle.dispose();
    super.dispose();
  }

  void _onScroll() {
    final pinned = _scrollController.hasClients && _scrollController.offset > 170;
    if (pinned != _pinnedTitle.value) {
      _pinnedTitle.value = pinned;
    }
  }

  Future<void> _load() async {
    final browseId = _ytBrowseId(widget.browseId);
    final resolverFuture = ref
        .read(streamResolverProvider)
        .artistTracks(widget.artistName, browseId: browseId)
        .catchError((_) {
          _failed = true;
          return <MediaTrack>[];
        });

    final profileFuture = (widget.profileLoader != null
            ? widget.profileLoader!(widget.artistName, browseId: browseId)
            : YouTubeInnertube.fetchArtistProfile(
                widget.artistName,
                browseId: browseId,
              ))
        .catchError((_) => null);

    // Apply profile hero + metadata as soon as it lands without waiting for
    // slow fallback sources, then merge final track lists together.
    unawaited(
      profileFuture.then((profile) {
        if (!mounted || profile == null) return;
        setState(() => _profile = profile);
        if (profile.bestArtworkUrl.isNotEmpty) {
          _refreshPalette(profile.bestArtworkUrl);
        }
      }),
    );

    final results = await Future.wait([resolverFuture, profileFuture]);
    if (!mounted) return;

    final resolvedTracks = results[0] as List<MediaTrack>;
    final profile = results[1] as InnertubeArtistProfile?;

    final merged = _mergeArtistTracks(
      profile?.topSongs ?? const [],
      resolvedTracks,
    );

    setState(() {
      _profile = profile ?? _profile;
      _tracks = merged;
    });

    final bestHero = _resolveHeroArtworkUrl(
      profile: profile ?? _profile,
      tracks: merged,
    );
    if (bestHero.isNotEmpty) {
      _refreshPalette(bestHero);
    }

    final first = merged.firstOrNull;
    if (first != null) {
      ref.read(audioPlayerServiceProvider).prefetch([first]);
    }
  }

  List<MediaTrack> _mergeArtistTracks(
    List<MediaTrack> primary,
    List<MediaTrack> secondary,
  ) {
    if (primary.isEmpty) return secondary;
    if (secondary.isEmpty) return primary;
    // Same recording can arrive from the channel profile and the catalog with
    // different casing, brackets or credits; compare clean titles plus
    // alternate-version tags, and only treat equal lengths (within metadata
    // rounding) as the same recording so genuinely different cuts survive.
    final seen = <({String base, int seconds})>[];
    String baseOf(MediaTrack track) {
      final tags = StreamResolver.variantTags(track.title).toList()..sort();
      return '${ArtistIdentity.titleKey(track.title)}|${tags.join(',')}';
    }

    bool isDuplicate(MediaTrack track, String base) {
      if (ArtistIdentity.titleKey(track.title).isEmpty) return false;
      final seconds = track.duration.inSeconds;
      for (final entry in seen) {
        if (entry.base != base) continue;
        if (entry.seconds <= 0 || seconds <= 0) return true;
        if ((entry.seconds - seconds).abs() <= 8) return true;
      }
      return false;
    }

    final out = <MediaTrack>[];
    for (final track in [...primary, ...secondary]) {
      final base = baseOf(track);
      if (isDuplicate(track, base)) continue;
      seen.add((base: base, seconds: track.duration.inSeconds));
      out.add(track);
    }
    return List.unmodifiable(out);
  }

  String _resolveHeroArtworkUrl({
    InnertubeArtistProfile? profile,
    List<MediaTrack>? tracks,
  }) {
    final profileUrl = profile?.bestArtworkUrl ?? '';
    if (profileUrl.isNotEmpty) return profileUrl;

    final initial = widget.initialArtworkUrl ?? '';
    if (initial.isNotEmpty) return initial;

    final cached = YouTubeInnertube.cachedArtistAvatar(widget.artistName) ?? '';
    if (cached.isNotEmpty) return cached;

    if (tracks != null && tracks.isNotEmpty) {
      final usable = tracks.firstWhere(
        (t) => ArtworkService.isUsable(t.artworkUrl),
        orElse: () => tracks.first,
      );
      if (usable.artworkUrl.isNotEmpty) return usable.artworkUrl;
    }
    return '';
  }

  Future<void> _refreshPalette(String rawUrl) async {
    final highRes = TrackArtwork.getHighResUrl(rawUrl);
    if (highRes.isEmpty || highRes == _paletteSourceUrl) return;
    _paletteSourceUrl = highRes;
    final extracted = await _ArtistAdaptivePalette.extract(highRes);
    if (!mounted || extracted == null || _paletteSourceUrl != highRes) return;
    setState(() => _adaptivePalette = extracted);
  }

  List<InnertubeArtistRelease> _fallbackAlbumsFromTracks(
    List<MediaTrack> tracks,
  ) {
    final seen = <String>{};
    final out = <InnertubeArtistRelease>[];
    for (final track in tracks) {
      final album = track.album?.trim() ?? '';
      if (album.isEmpty ||
          album.toLowerCase() == track.title.trim().toLowerCase()) {
        continue;
      }
      if (seen.add(album.toLowerCase())) {
        out.add(
          InnertubeArtistRelease(
            title: album,
            browseId: '',
            artworkUrl: track.artworkUrl,
            subtitle: track.artist,
          ),
        );
      }
    }
    return out;
  }

  Future<void> _openReleaseSheet(
    InnertubeArtistRelease release,
    _ArtistAdaptivePalette palette,
    HookTheme adaptedTheme,
    List<MediaTrack> allArtistTracks,
  ) async {
    HookHaptics.tap();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      showDragHandle: false,
      builder: (sheetCtx) => _ReleaseTracksSheet(
        release: release,
        artistName: _profile?.name ?? widget.artistName,
        palette: palette,
        theme: adaptedTheme,
        fallbackTracks: allArtistTracks
            .where(
              (t) =>
                  (t.album?.trim().toLowerCase() ?? '') ==
                  release.title.trim().toLowerCase(),
            )
            .toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final tracks = _tracks;
    final profile = _profile;
    final palette =
        _adaptivePalette ?? _ArtistAdaptivePalette.fromTheme(widget.theme);
    final adaptedTheme = palette.applyTo(widget.theme);
    final heroUrl = _resolveHeroArtworkUrl(profile: profile, tracks: tracks);
    final miniArtUrl = (profile?.avatarUrl ?? '').isNotEmpty
        ? profile!.avatarUrl
        : heroUrl;

    final albums = (profile?.albums.isNotEmpty ?? false)
        ? profile!.albums
        : (tracks != null && (profile?.singles.isEmpty ?? true)
            ? _fallbackAlbumsFromTracks(tracks)
            : const <InnertubeArtistRelease>[]);
    final singles = profile?.singles ?? const <InnertubeArtistRelease>[];
    final featuredRelease =
        profile?.featuredRelease ?? albums.firstOrNull ?? singles.firstOrNull;
    final similarArtists =
        profile?.similarArtists ?? const <InnertubeRelatedArtist>[];
    final visibleTracks = tracks == null
        ? const <MediaTrack>[]
        : (_tracksExpanded || tracks.length <= 5
            ? tracks
            : tracks.take(5).toList());

    final topPad = MediaQuery.paddingOf(context).top;
    final displayTitle = profile?.name.isNotEmpty == true
        ? profile!.name
        : widget.artistName;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 360),
      curve: Curves.easeOutCubic,
      color: palette.background,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        bottomNavigationBar: PlaybackDock(theme: adaptedTheme),
        body: Stack(
          children: [
            CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _ArtistHeroHeader(
                    artistName: displayTitle,
                    heroUrl: heroUrl,
                    topPadding: topPad,
                    palette: palette,
                    subscriberText: profile?.subscriberText ?? '',
                    tracksCountText: tracks == null
                        ? strings.searchingSources
                        : strings.artistTracksCount(tracks.length),
                    hasTracks: tracks != null && tracks.isNotEmpty,
                    waveLabel: strings.waveFromArtist,
                    playTooltip: strings.play,
                    shuffleTooltip: strings.shuffle,
                    queueTooltip: strings.addToQueue,
                    onPlay: () {
                      if (tracks == null || tracks.isEmpty) return;
                      HookHaptics.tap();
                      ref
                          .read(queueProvider.notifier)
                          .playQueue(tracks, startIndex: 0);
                    },
                    onShuffle: () {
                      if (tracks == null || tracks.isEmpty) return;
                      HookHaptics.tap();
                      final shuffled = [...tracks]..shuffle();
                      ref
                          .read(queueProvider.notifier)
                          .playQueue(shuffled, startIndex: 0);
                    },
                    onAddToQueue: () {
                      if (tracks == null || tracks.isEmpty) return;
                      HookHaptics.tap();
                      final queueNotifier = ref.read(queueProvider.notifier);
                      for (final t in tracks.take(15)) {
                        queueNotifier.addToQueue(t);
                      }
                      ScaffoldMessenger.of(context)
                        ..clearSnackBars()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(strings.addedToQueue(displayTitle)),
                            duration: const Duration(seconds: 2),
                          ),
                        );
                    },
                    onWave: () {
                      if (tracks == null || tracks.isEmpty) return;
                      HookHaptics.tap();
                      ref.read(queueProvider.notifier).startWave(tracks.first);
                    },
                  ),
                ),

                if (featuredRelease != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                      child: _LatestReleaseCard(
                        release: featuredRelease,
                        artistName: displayTitle,
                        palette: palette,
                        typeLabel: featuredRelease.isSingle
                            ? strings.artistLatestSingle
                            : strings.artistLatestRelease,
                        onTap: () => _openReleaseSheet(
                          featuredRelease,
                          palette,
                          adaptedTheme,
                          tracks ?? const [],
                        ),
                      ),
                    ),
                  ),

                if (tracks != null && tracks.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _SectionHeader(
                      title: strings.popularTracksUpper,
                      actionLabel: tracks.length > 5 && !_tracksExpanded
                          ? strings.artistShowAll
                          : (_tracksExpanded && tracks.length > 5
                              ? strings.artistShowLess
                              : null),
                      palette: palette,
                      onAction: tracks.length > 5
                          ? () => setState(
                                () => _tracksExpanded = !_tracksExpanded,
                              )
                          : null,
                    ),
                  ),

                if (tracks == null)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                else if (tracks.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 40,
                      ),
                      child: Center(
                        child: Text(
                          _failed
                              ? strings.searchUnavailable
                              : strings.playlistEmpty,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: palette.textSecondary),
                        ),
                      ),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: visibleTracks.length,
                    itemBuilder: (context, index) => SpotifyTrackTile(
                      theme: adaptedTheme,
                      track: visibleTracks[index],
                      onTap: () => ref
                          .read(queueProvider.notifier)
                          .playQueue(tracks, startIndex: index),
                    ),
                  ),

                if (albums.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _ReleaseCarousel(
                      title: strings.artistAlbums,
                      releases: albums,
                      artistName: displayTitle,
                      palette: palette,
                      onTapRelease: (rel) => _openReleaseSheet(
                        rel,
                        palette,
                        adaptedTheme,
                        tracks ?? const [],
                      ),
                    ),
                  ),

                if (singles.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _ReleaseCarousel(
                      title: strings.artistSingles,
                      releases: singles,
                      artistName: displayTitle,
                      palette: palette,
                      onTapRelease: (rel) => _openReleaseSheet(
                        rel,
                        palette,
                        adaptedTheme,
                        tracks ?? const [],
                      ),
                    ),
                  ),

                if (similarArtists.isNotEmpty)
                  SliverToBoxAdapter(
                    child: _SimilarArtistsCarousel(
                      title: strings.artistSimilar,
                      artists: similarArtists,
                      palette: palette,
                      onTapArtist: (rel) => openArtistScreen(
                        context,
                        widget.theme,
                        rel.name,
                        browseId: rel.browseId,
                        initialArtworkUrl: rel.avatarUrl,
                      ),
                    ),
                  ),

                if (profile != null &&
                    (profile.description.isNotEmpty ||
                        profile.subscriberText.isNotEmpty))
                  SliverToBoxAdapter(
                    child: _ArtistBioSection(
                      title: strings.artistAbout,
                      description: profile.description,
                      subscriberText: profile.subscriberText,
                      expanded: _bioExpanded,
                      moreLabel: strings.artistMore,
                      lessLabel: strings.artistLess,
                      palette: palette,
                      onToggle: () =>
                          setState(() => _bioExpanded = !_bioExpanded),
                    ),
                  ),

                const SliverToBoxAdapter(child: SizedBox(height: 52)),
              ],
            ),

            // Pinned adaptive compact bar when scrolled past the hero portrait.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: _pinnedTitle,
                builder: (context, visible, _) => IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    opacity: visible ? 1.0 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Container(
                      padding: EdgeInsets.fromLTRB(64, topPad + 10, 16, 12),
                      decoration: BoxDecoration(
                        color: palette.background.withValues(alpha: 0.96),
                        border: Border(
                          bottom: BorderSide(color: palette.border, width: 0.6),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (miniArtUrl.isNotEmpty) ...[
                            TrackArtwork(
                              url: miniArtUrl,
                              artist: displayTitle,
                              size: 30,
                              borderRadius: BorderRadius.circular(8),
                              placeholderColor: palette.cardSurface,
                              iconColor: palette.textSecondary,
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: Text(
                              displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: palette.textPrimary,
                                fontSize: HookType.body,
                                fontWeight: FontWeight.w700,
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

            // Always-accessible floating circular back button.
            Positioned(
              top: topPad + 8,
              left: 16,
              child: HookGlassCircleButton(
                tooltip: strings.back,
                icon: HookIcons.back,
                color: palette.textPrimary,
                fillColor: Colors.black.withValues(alpha: 0.36),
                borderColor: Colors.white.withValues(alpha: 0.14),
                diameter: 40,
                iconSize: 19,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArtistHeroHeader extends StatelessWidget {
  const _ArtistHeroHeader({
    required this.artistName,
    required this.heroUrl,
    required this.topPadding,
    required this.palette,
    required this.subscriberText,
    required this.tracksCountText,
    required this.hasTracks,
    required this.waveLabel,
    required this.playTooltip,
    required this.shuffleTooltip,
    required this.queueTooltip,
    required this.onPlay,
    required this.onShuffle,
    required this.onAddToQueue,
    required this.onWave,
  });

  final String artistName;
  final String heroUrl;
  final double topPadding;
  final _ArtistAdaptivePalette palette;
  final String subscriberText;
  final String tracksCountText;
  final bool hasTracks;
  final String waveLabel;
  final String playTooltip;
  final String shuffleTooltip;
  final String queueTooltip;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;
  final VoidCallback onAddToQueue;
  final VoidCallback onWave;

  @override
  Widget build(BuildContext context) {
    final screenH = MediaQuery.sizeOf(context).height;
    final hasImage = heroUrl.isNotEmpty;
    final imageStageH = hasImage
        ? (screenH * 0.42).clamp(285.0, 385.0) + topPadding
        : 92.0 + topPadding;

    final metaParts = <String>[
      if (subscriberText.isNotEmpty) subscriberText,
      if (tracksCountText.isNotEmpty) tracksCountText,
    ];

    return Column(
      children: [
        Stack(
          alignment: Alignment.bottomCenter,
          children: [
            SizedBox(
              height: imageStageH,
              width: double.infinity,
              child: hasImage
                  ? Image.network(
                      TrackArtwork.getHighResUrl(heroUrl),
                      fit: BoxFit.cover,
                      cacheWidth: 1080,
                      alignment: const Alignment(0, -0.2),
                      errorBuilder: (_, __, ___) => _FallbackGlow(
                        palette: palette,
                      ),
                    )
                  : _FallbackGlow(palette: palette),
            ),
            // Keep the artist portrait crisp across the center and dissolve
            // smoothly at the bottom directly into the adaptive background.
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: hasImage
                        ? const [0.0, 0.16, 0.62, 0.88, 1.0]
                        : const [0.0, 0.4, 1.0],
                    colors: hasImage
                        ? [
                            Colors.black.withValues(alpha: 0.24),
                            Colors.transparent,
                            Colors.transparent,
                            palette.background.withValues(alpha: 0.84),
                            palette.background,
                          ]
                        : [
                            palette.accent.withValues(alpha: 0.14),
                            palette.background.withValues(alpha: 0.6),
                            palette.background,
                          ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 6),
              child: Text(
                artistName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 30,
                  height: 1.1,
                  letterSpacing: -0.7,
                  fontWeight: FontWeight.w800,
                  shadows: hasImage
                      ? [
                          Shadow(
                            color: Colors.black.withValues(alpha: 0.45),
                            blurRadius: 14,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          ],
        ),
        if (metaParts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
            child: Text(
              metaParts.join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: HookType.caption + 1,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _HeroRoundAction(
              icon: HookIcons.shuffle,
              tooltip: shuffleTooltip,
              diameter: 46,
              iconSize: 20,
              backgroundColor: palette.pillSurface,
              iconColor: hasTracks
                  ? palette.textPrimary
                  : palette.textSecondary.withValues(alpha: 0.5),
              onTap: hasTracks ? onShuffle : null,
            ),
            const SizedBox(width: 18),
            _HeroRoundAction(
              icon: HookIcons.play,
              tooltip: playTooltip,
              diameter: 62,
              iconSize: 28,
              backgroundColor: palette.textPrimary,
              iconColor: palette.background,
              onTap: hasTracks ? onPlay : null,
            ),
            const SizedBox(width: 18),
            _HeroRoundAction(
              icon: HookIcons.queue,
              tooltip: queueTooltip,
              diameter: 46,
              iconSize: 20,
              backgroundColor: palette.pillSurface,
              iconColor: hasTracks
                  ? palette.textPrimary
                  : palette.textSecondary.withValues(alpha: 0.5),
              onTap: hasTracks ? onAddToQueue : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: palette.accent.withValues(alpha: 0.14),
          shape: StadiumBorder(
            side: BorderSide(
              color: palette.accent.withValues(alpha: 0.30),
              width: 0.7,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: hasTracks ? onWave : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    HookIcons.waveform,
                    size: 16,
                    color: hasTracks ? palette.accent : palette.textSecondary,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    waveLabel,
                    style: TextStyle(
                      color: hasTracks
                          ? palette.textPrimary
                          : palette.textSecondary,
                      fontSize: HookType.caption + 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
    );
  }
}

class _FallbackGlow extends StatelessWidget {
  const _FallbackGlow({required this.palette});
  final _ArtistAdaptivePalette palette;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0, -0.35),
          radius: 1.1,
          colors: [
            palette.accent.withValues(alpha: 0.22),
            palette.background,
          ],
        ),
      ),
    );
  }
}

class _HeroRoundAction extends StatelessWidget {
  const _HeroRoundAction({
    required this.icon,
    required this.tooltip,
    required this.diameter,
    required this.iconSize,
    required this.backgroundColor,
    required this.iconColor,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final double diameter;
  final double iconSize;
  final Color backgroundColor;
  final Color iconColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: diameter,
            height: diameter,
            child: Icon(icon, size: iconSize, color: iconColor),
          ),
        ),
      ),
    );
  }
}

class _LatestReleaseCard extends StatelessWidget {
  const _LatestReleaseCard({
    required this.release,
    required this.artistName,
    required this.palette,
    required this.typeLabel,
    required this.onTap,
  });

  final InnertubeArtistRelease release;
  final String artistName;
  final _ArtistAdaptivePalette palette;
  final String typeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Material(
      color: palette.cardSurface,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.border, width: 0.7),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              TrackArtwork(
                url: release.artworkUrl,
                artist: artistName,
                title: release.title,
                size: 74,
                borderRadius: BorderRadius.circular(12),
                placeholderColor: palette.background,
                iconColor: palette.textSecondary,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (release.subtitle.isNotEmpty)
                      Text(
                        release.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textSecondary,
                          fontSize: HookType.caption + 1,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      release.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textPrimary,
                        fontSize: HookType.body,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      typeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: palette.textSecondary,
                        fontSize: HookType.label,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: palette.pillSurface,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  HookIcons.forward,
                  size: 18,
                  color: palette.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.palette,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final _ArtistAdaptivePalette palette;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: palette.accent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel!,
                style: TextStyle(
                  color: palette.accent,
                  fontSize: HookType.bodySmall,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReleaseCarousel extends StatelessWidget {
  const _ReleaseCarousel({
    required this.title,
    required this.releases,
    required this.artistName,
    required this.palette,
    required this.onTapRelease,
  });

  final String title;
  final List<InnertubeArtistRelease> releases;
  final String artistName;
  final _ArtistAdaptivePalette palette;
  final ValueChanged<InnertubeArtistRelease> onTapRelease;

  @override
  Widget build(BuildContext context) {
    final textHeight =
        MediaQuery.textScalerOf(context).scale(HookType.bodySmall) * 2.5 + 16;
    final listHeight = (142 + textHeight).clamp(192.0, 240.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        _SectionHeader(title: title, palette: palette),
        SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: releases.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final rel = releases[index];
              return SizedBox(
                width: 142,
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onTapRelease(rel),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TrackArtwork(
                        url: rel.artworkUrl,
                        artist: artistName,
                        title: rel.title,
                        size: 142,
                        borderRadius: BorderRadius.circular(14),
                        placeholderColor: palette.cardSurface,
                        iconColor: palette.textSecondary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        rel.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (rel.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          rel.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: HookType.caption + 0.5,
                          ),
                        ),
                      ],
                    ],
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

class _SimilarArtistsCarousel extends StatelessWidget {
  const _SimilarArtistsCarousel({
    required this.title,
    required this.artists,
    required this.palette,
    required this.onTapArtist,
  });

  final String title;
  final List<InnertubeRelatedArtist> artists;
  final _ArtistAdaptivePalette palette;
  final ValueChanged<InnertubeRelatedArtist> onTapArtist;

  @override
  Widget build(BuildContext context) {
    final textHeight =
        MediaQuery.textScalerOf(context).scale(HookType.bodySmall) * 2.5 + 16;
    final listHeight = (132 + textHeight).clamp(182.0, 232.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        _SectionHeader(title: title, palette: palette),
        SizedBox(
          height: listHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: artists.length,
            separatorBuilder: (_, __) => const SizedBox(width: 14),
            itemBuilder: (context, index) {
              final rel = artists[index];
              return SizedBox(
                width: 132,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => onTapArtist(rel),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TrackArtwork(
                        url: rel.avatarUrl,
                        artist: rel.name,
                        size: 132,
                        borderRadius: BorderRadius.circular(16),
                        placeholderColor: palette.cardSurface,
                        iconColor: palette.textSecondary,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        rel.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: palette.textPrimary,
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (rel.subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          rel.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textSecondary,
                            fontSize: HookType.caption + 0.5,
                          ),
                        ),
                      ],
                    ],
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

class _ArtistBioSection extends StatelessWidget {
  const _ArtistBioSection({
    required this.title,
    required this.description,
    required this.subscriberText,
    required this.expanded,
    required this.moreLabel,
    required this.lessLabel,
    required this.palette,
    required this.onToggle,
  });

  final String title;
  final String description;
  final String subscriberText;
  final bool expanded;
  final String moreLabel;
  final String lessLabel;
  final _ArtistAdaptivePalette palette;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              description,
              maxLines: expanded ? 30 : 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: palette.textSecondary,
                fontSize: HookType.bodySmall,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 4),
            GestureDetector(
              onTap: onToggle,
              child: Text(
                expanded ? lessLabel : moreLabel,
                style: TextStyle(
                  color: palette.accent,
                  fontSize: HookType.bodySmall,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
          if (subscriberText.isNotEmpty) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: ShapeDecoration(
                color: palette.cardSurface,
                shape: StadiumBorder(
                  side: BorderSide(color: palette.border, width: 0.7),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    HookIcons.social,
                    size: 15,
                    color: palette.textSecondary,
                  ),
                  const SizedBox(width: 7),
                  Text(
                    subscriberText,
                    style: TextStyle(
                      color: palette.textPrimary,
                      fontSize: HookType.caption + 1,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ReleaseTracksSheet extends ConsumerStatefulWidget {
  const _ReleaseTracksSheet({
    required this.release,
    required this.artistName,
    required this.palette,
    required this.theme,
    required this.fallbackTracks,
  });

  final InnertubeArtistRelease release;
  final String artistName;
  final _ArtistAdaptivePalette palette;
  final HookTheme theme;
  final List<MediaTrack> fallbackTracks;

  @override
  ConsumerState<_ReleaseTracksSheet> createState() =>
      _ReleaseTracksSheetState();
}

class _ReleaseTracksSheetState extends ConsumerState<_ReleaseTracksSheet> {
  List<MediaTrack>? _tracks;
  String? _subtitle;

  @override
  void initState() {
    super.initState();
    _subtitle = widget.release.subtitle;
    _load();
  }

  Future<void> _load() async {
    if (widget.release.browseId.isEmpty) {
      setState(() => _tracks = widget.fallbackTracks);
      return;
    }
    final details = await YouTubeInnertube.fetchAlbumDetails(
      widget.release.browseId,
      fallbackArtist: widget.artistName,
      fallbackTitle: widget.release.title,
      fallbackArtworkUrl: widget.release.artworkUrl,
    );
    if (!mounted) return;
    setState(() {
      if (details != null && details.tracks.isNotEmpty) {
        _tracks = details.tracks;
        if (details.subtitle.isNotEmpty) _subtitle = details.subtitle;
      } else {
        _tracks = widget.fallbackTracks;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final palette = widget.palette;
    final tracks = _tracks;
    final maxH = MediaQuery.sizeOf(context).height * 0.78;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(top: BorderSide(color: palette.border, width: 0.7)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.24),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
              child: Row(
                children: [
                  TrackArtwork(
                    url: widget.release.artworkUrl,
                    artist: widget.artistName,
                    title: widget.release.title,
                    size: 72,
                    borderRadius: BorderRadius.circular(12),
                    placeholderColor: palette.cardSurface,
                    iconColor: palette.textSecondary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.release.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if ((_subtitle ?? '').isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            _subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.textSecondary,
                              fontSize: HookType.caption + 1,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (tracks != null && tracks.isNotEmpty) ...[
                    const SizedBox(width: 10),
                    _HeroRoundAction(
                      icon: HookIcons.play,
                      tooltip: strings.play,
                      diameter: 46,
                      iconSize: 22,
                      backgroundColor: palette.textPrimary,
                      iconColor: palette.background,
                      onTap: () {
                        HookHaptics.tap();
                        Navigator.of(context).pop();
                        ref
                            .read(queueProvider.notifier)
                            .playQueue(tracks, startIndex: 0);
                      },
                    ),
                  ],
                ],
              ),
            ),
            Divider(color: palette.border, height: 1),
            if (tracks == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 42),
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else if (tracks.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 36),
                child: Text(
                  strings.playlistEmpty,
                  style: TextStyle(color: palette.textSecondary),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: tracks.length,
                  itemBuilder: (context, index) => SpotifyTrackTile(
                    theme: widget.theme,
                    track: tracks[index],
                    onTap: () {
                      Navigator.of(context).pop();
                      ref
                          .read(queueProvider.notifier)
                          .playQueue(tracks, startIndex: index);
                    },
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
