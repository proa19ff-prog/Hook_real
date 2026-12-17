import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/localized_labels.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_skeleton.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../artwork/artwork_service.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../extractor/models/media_track.dart';
import '../../extractor/sources/youtube_innertube.dart';
import '../../import/presentation/import_bottom_sheet.dart';
import '../../library/presentation/library_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import '../data/lyrics_search_service.dart';
import 'artist_screen.dart';
import 'search_history_provider.dart';

final lyricsSearchServiceProvider = Provider<LyricsSearchService>((ref) {
  final service = LyricsSearchService();
  ref.onDispose(service.close);
  return service;
});

enum MusicSearchMode { tracks, lyrics }

class SearchScreen extends ConsumerStatefulWidget {
  final HookTheme theme;
  final int focusRequestId;
  const SearchScreen({
    super.key,
    required this.theme,
    required this.focusRequestId,
  });

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _searchController = TextEditingController();
  final _focusNode = FocusNode();
  Timer? _debounceTimer;
  List<MediaTrack> _results = const [];
  Map<MediaTrack, String> _snippets = const {};
  MusicSearchMode _mode = MusicSearchMode.tracks;
  bool _isLoading = false;
  bool _hasSearched = false;
  String? _error;
  int _requestId = 0;
  // Null = every source; otherwise the search is scoped to one.
  TrackSource? _source;
  final Set<String> _avatarLookedUp = <String>{};

  void _warmArtistAvatars(Iterable<String> names) {
    final batch = <String>[];
    for (final raw in names) {
      final clean = raw.trim();
      final key = clean.toLowerCase();
      if (key.isEmpty || _avatarLookedUp.contains(key)) continue;
      if (YouTubeInnertube.cachedArtistAvatar(clean) != null) {
        _avatarLookedUp.add(key);
        continue;
      }
      _avatarLookedUp.add(key);
      batch.add(clean);
      if (batch.length >= 8) break;
    }
    if (batch.isEmpty) return;
    // Resolve every name at once: one slow lookup must not hold back all the
    // other cards, and each avatar repaints as soon as its URL lands.
    for (final name in batch) {
      unawaited(() async {
        final url = await YouTubeInnertube.resolveArtistAvatar(name);
        if (url != null && url.isNotEmpty && mounted) setState(() {});
      }());
    }
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequestId != oldWidget.focusRequestId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _requestId++;
    _debounceTimer?.cancel();
    _searchController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _clear({bool keepText = false}) {
    _debounceTimer?.cancel();
    if (!keepText) _searchController.clear();
    setState(() {
      _requestId++;
      _results = const [];
      _snippets = const {};
      _isLoading = false;
      _hasSearched = false;
      _error = null;
    });
  }

  void _onQueryChanged(String value) {
    _debounceTimer?.cancel();
    if (value.trim().isEmpty) {
      _clear(keepText: true);
      return;
    }
    // Invalidate immediately, not after debounce: an older network response
    // must not replace the text the listener is currently typing.
    setState(() {
      _requestId++;
      _results = const [];
      _snippets = const {};
      _isLoading = true;
      _hasSearched = true;
      _error = null;
    });
    _debounceTimer = Timer(
      const Duration(milliseconds: 400),
      () => _search(value),
    );
  }

  Future<void> _search(String value) async {
    _debounceTimer?.cancel();
    final query = value.trim();
    if (query.isEmpty) return;
    final id = ++_requestId;
    final mode = _mode;
    setState(() {
      _isLoading = true;
      _hasSearched = true;
      _error = null;
    });
    try {
      List<MediaTrack> results;
      var snippets = <MediaTrack, String>{};
      if (mode == MusicSearchMode.lyrics) {
        final hits = await ref.read(lyricsSearchServiceProvider).search(query);
        results = hits.map((hit) => hit.track).toList(growable: false);
        snippets = {for (final hit in hits) hit.track: hit.snippet};
      } else {
        results = await ref
            .read(streamResolverProvider)
            .search(query: query, sources: _source == null ? null : {_source!});
      }
      if (!mounted || id != _requestId) return;
      setState(() {
        _results = results;
        _snippets = snippets;
        _isLoading = false;
      });
      // Do not resolve several expensive catalogs on every keystroke. Only the
      // leading result is warmed; the queue prefetch handles subsequent songs.
      ref.read(audioPlayerServiceProvider).prefetch(results.take(1));
      // A query worth results is worth remembering; dead queries stay out.
      if (results.isNotEmpty) {
        ref.read(searchHistoryProvider.notifier).record(query);
      }
    } catch (_) {
      if (!mounted || id != _requestId) return;
      final strings = AppLocalizations.of(context);
      setState(() {
        _isLoading = false;
        _error = mode == MusicSearchMode.lyrics
            ? strings.lyricsUnavailable
            : strings.searchUnavailable;
      });
    }
  }

  void _changeMode(MusicSearchMode mode) {
    if (mode == _mode) return;
    _clear(keepText: true);
    setState(() => _mode = mode);
    if (_searchController.text.trim().isNotEmpty) {
      _search(_searchController.text);
    }
  }

  void _quickSearch(
    String value, {
    MusicSearchMode mode = MusicSearchMode.tracks,
  }) {
    _searchController.text = value;
    setState(() => _mode = mode);
    _search(value);
    _focusNode.unfocus();
  }

  void _play(int index) {
    _focusNode.unfocus();
    final track = _results[index];
    ref.read(queueProvider.notifier).startWave(track);
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: HookBreakpoints.readingMax,
            ),
            child: NestedScrollView(
              headerSliverBuilder: (context, innerBoxIsScrolled) => [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      HookSpace.xxl,
                      HookSpace.lg,
                      HookSpace.xl,
                      HookSpace.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.findYourMusic,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: HookType.display,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.7,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: strings.importMusic,
                          onPressed: () =>
                              ImportBottomSheet.show(context, widget.theme),
                          icon: Icon(
                            HookIcons.link,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // The field stays reachable while results scroll under it.
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _PinnedSearchFieldDelegate(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HookSpace.xl,
                        HookSpace.md,
                        HookSpace.xl,
                        HookSpace.md,
                      ),
                      child: _buildSearchField(strings, colors),
                    ),
                    background: colors.background,
                    borderColor: colors.border,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          HookSpace.xl,
                          HookSpace.xs,
                          HookSpace.xl,
                          HookSpace.sm,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(3),
                                decoration: BoxDecoration(
                                  color: colors.surface.withValues(alpha: 0.7),
                                  borderRadius: HookRadius.mdAll,
                                  border: Border.all(
                                    color: colors.border.withValues(
                                      alpha: 0.35,
                                    ),
                                    width: 1,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    _modeButton(
                                      MusicSearchMode.tracks,
                                      strings.music,
                                    ),
                                    _modeButton(
                                      MusicSearchMode.lyrics,
                                      strings.byLyrics,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: HookSpace.sm),
                            _sourceFilterButton(strings),
                          ],
                        ),
                      ),
                      if (_mode == MusicSearchMode.lyrics)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 4, 24, 12),
                          child: Text(
                            strings.lyricsSearchCaption,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: HookType.label,
                            ),
                          ),
                        ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
              ],
              body: _buildBody(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSearchField(AppLocalizations strings, HookColors colors) {
    return TextField(
      key: const ValueKey('music-search-field'),
      controller: _searchController,
      focusNode: _focusNode,
      maxLength: 200,
      style: TextStyle(
        color: colors.textPrimary,
        fontSize: HookType.body,
        fontWeight: FontWeight.w500,
      ),
      cursorColor: colors.primary,
      decoration: InputDecoration(
        counterText: '',
        hintText: _mode == MusicSearchMode.lyrics
            ? strings.rememberedLyricsHint
            : strings.trackArtistHint,
        hintStyle: TextStyle(
          color: colors.textSecondary,
          fontSize: HookType.body,
        ),
        filled: true,
        fillColor: colors.surface.withValues(alpha: 0.78),
        prefixIcon: Icon(
          HookIcons.search,
          color: colors.textSecondary,
          size: 20,
        ),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _searchController,
          builder: (_, value, __) => value.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  tooltip: strings.clear,
                  onPressed: _clear,
                  icon: Icon(
                    HookIcons.close,
                    color: colors.textSecondary,
                    size: 18,
                  ),
                ),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: HookSpace.lg,
          vertical: 13,
        ),
        border: OutlineInputBorder(
          borderRadius: HookRadius.lgAll,
          borderSide: BorderSide(
            color: colors.border.withValues(alpha: 0.55),
            width: 0.8,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: HookRadius.lgAll,
          borderSide: BorderSide(
            color: colors.border.withValues(alpha: 0.55),
            width: 0.8,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: HookRadius.lgAll,
          borderSide: BorderSide(
            color: colors.primary.withValues(alpha: 0.85),
            width: 1.2,
          ),
        ),
      ),
      textInputAction: TextInputAction.search,
      onChanged: _onQueryChanged,
      onSubmitted: (value) {
        _search(value);
        _focusNode.unfocus();
      },
    );
  }

  Widget _modeButton(MusicSearchMode mode, String label) {
    final colors = widget.theme.colors;
    final selected = _mode == mode;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: HookTapScale(
          scaleDown: 0.96,
          child: InkWell(
            borderRadius: HookRadius.smAll,
            onTap: () => _changeMode(mode),
            child: AnimatedContainer(
              duration: HookMotion.fast,
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(
                color: selected
                    ? colors.textPrimary.withValues(alpha: 0.14)
                    : Colors.transparent,
                borderRadius: HookRadius.smAll,
              ),
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: selected ? colors.textPrimary : colors.textSecondary,
                  fontSize: HookType.bodySmall,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One quiet button instead of a whole chip row; the sources themselves
  /// live in a sheet, so the header stays a single tidy line.
  Widget _sourceFilterButton(AppLocalizations strings) {
    final colors = widget.theme.colors;
    return HookTapScale(
      scaleDown: 0.90,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.7),
          borderRadius: HookRadius.mdAll,
          border: Border.all(
            color: colors.border.withValues(alpha: 0.35),
            width: 1,
          ),
        ),
        child: IconButton(
          tooltip: _source == null
              ? strings.allSources
              : '${strings.allSources}: ${_source!.labelFor(strings)}',
          visualDensity: VisualDensity.compact,
          onPressed: _showSourceSheet,
          icon: Badge(
            isLabelVisible: _source != null,
            smallSize: 7,
            backgroundColor: colors.primary,
            child: Icon(
              HookIcons.filter,
              size: 20,
              color:
                  _source == null ? colors.textSecondary : colors.textPrimary,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSourceSheet() async {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  strings.allSources,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final source in <TrackSource?>[
              null,
              TrackSource.spotify,
              TrackSource.youtubeMusic,
              TrackSource.soundcloud,
              TrackSource.remote,
            ])
              ListTile(
                dense: true,
                leading: Icon(
                  switch (source) {
                    null => HookIcons.apps,
                    TrackSource.spotify => HookIcons.music,
                    TrackSource.youtubeMusic => HookIcons.youtube,
                    TrackSource.soundcloud => HookIcons.syncCloud,
                    TrackSource.remote => HookIcons.server,
                    _ => HookIcons.note,
                  },
                  size: 21,
                  color: colors.primary,
                ),
                title: Text(
                  source == null
                      ? strings.allSources
                      : source.labelFor(strings),
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: HookType.body,
                    fontWeight: source == _source
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
                trailing: source == _source
                    ? Icon(HookIcons.check, size: 20, color: colors.primary)
                    : null,
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  if (source == _source) return;
                  setState(() => _source = source);
                  if (_searchController.text.trim().isNotEmpty) {
                    _search(_searchController.text);
                  }
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    if (_isLoading) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(8, HookSpace.lg, 8, HookSpace.xxl),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HookSpace.md,
                0,
                HookSpace.md,
                HookSpace.md,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: colors.primary,
                    ),
                  ),
                  const SizedBox(width: HookSpace.sm),
                  Expanded(
                    child: Text(
                      _mode == MusicSearchMode.lyrics
                          ? strings.searchingLyrics
                          : strings.searchingSources,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: HookType.label,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            // The result rows keep their exact final footprint while the
            // query runs, so nothing jumps when the answer lands.
            SkeletonTrackList(label: strings.loading),
          ],
        ),
      );
    }
    if (_error != null || (_hasSearched && _results.isEmpty)) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 48, 28, 24),
        child: Column(
          children: [
            Icon(
              _error != null ? HookIcons.offline : HookIcons.noResults,
              size: 38,
              color: colors.textSecondary,
            ),
            const SizedBox(height: 18),
            Text(
              _error != null ? strings.connectionFailed : strings.noMatches,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _error ??
                  (_mode == MusicSearchMode.lyrics
                      ? strings.lyricsNoMatches
                      : strings.trackNoMatches),
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: () => _search(_searchController.text),
              icon: const Icon(HookIcons.refresh),
              label: Text(strings.repeatSearch),
            ),
          ],
        ),
      );
    }
    if (!_hasSearched) return _buildDiscovery();
    final resultArtists = <String, MediaTrack>{};
    for (final track in _results.take(12)) {
      for (final name in ArtworkService.splitArtists(track.artist)) {
        if (name.isEmpty) continue;
        resultArtists.putIfAbsent(name, () => track);
        if (resultArtists.length >= 6) break;
      }
      if (resultArtists.length >= 6) break;
    }

    final showArtistsStrip =
        _mode == MusicSearchMode.tracks && resultArtists.isNotEmpty;
    final headerCount = 1 + (showArtistsStrip ? 1 : 0);

    return ListView.builder(
      key: const ValueKey('search-results'),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: _results.length == 1
          ? headerCount
          : _results.length + headerCount,
      itemBuilder: (_, index) {
        if (index == 0) return _buildTopResult();
        if (showArtistsStrip && index == 1) {
          return _buildSearchArtistsStrip(resultArtists);
        }
        final trackHeaderIndex = headerCount;
        if (index == trackHeaderIndex) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 18, 12, 8),
            child: Text(
              _mode == MusicSearchMode.lyrics
                  ? strings.lyricMatchesUpper
                  : strings.tracksUpper,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.label,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.2,
              ),
            ),
          );
        }
        final trackIndex = index - trackHeaderIndex;
        final track = _results[trackIndex];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SpotifyTrackTile(
              theme: widget.theme,
              track: track,
              showSource: true,
              onTap: () => _play(trackIndex),
            ),
            if (_snippets[track] case final String snippet)
              Padding(
                padding: const EdgeInsets.fromLTRB(76, 0, 24, 12),
                child: Text(
                  '«$snippet»',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: HookType.label,
                    height: 1.4,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildSearchArtistsStrip(Map<String, MediaTrack> artists) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final entries = artists.entries.toList();
    _warmArtistAvatars(entries.take(6).map((e) => e.key));
    final stripHeight =
        (MediaQuery.textScalerOf(context).scale(HookType.bodySmall) * 1.4 + 36)
            .clamp(52.0, 76.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Text(
            strings.statsTopArtists.toUpperCase(),
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: HookType.label,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
        SizedBox(
          height: stripHeight,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: entries.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final entry = entries[index];
              final sample = entry.value;
              final realPortrait =
                  YouTubeInnertube.cachedArtistAvatar(entry.key);
              final art = (realPortrait != null && realPortrait.isNotEmpty)
                  ? realPortrait
                  : (ArtworkService.instance.displayUrl(
                        sample.artworkUrl,
                        artist: sample.artist,
                        title: sample.title,
                      ) ??
                      sample.artworkUrl);
              return HookArtistCard(
                theme: widget.theme,
                name: entry.key,
                artworkUrl: art,
                sampleTrackTitle: realPortrait != null ? null : sample.title,
                sampleTrackDuration:
                    realPortrait != null ? null : sample.duration,
                compact: true,
                onTap: () => openArtistScreen(
                  context,
                  widget.theme,
                  entry.key,
                  browseId: ytPrimaryArtistIdFor(sample, entry.key),
                  initialArtworkUrl: realPortrait,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTopResult() {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final track = _results.first;
    return Semantics(
      button: true,
      label: strings.playTrack(track.title, track.artist),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Material(
          color: colors.surfaceGlass,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: colors.border.withValues(alpha: 0.5),
              width: 0.7,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => _play(0),
            onLongPress: () => showSpotifyTrackActions(
              context,
              ref,
              theme: widget.theme,
              track: track,
            ),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _mode == MusicSearchMode.lyrics
                              ? strings.familiarLinesUpper
                              : strings.bestMatchUpper,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: HookType.label,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          [
                            track.source.labelFor(strings),
                            SpotifyTrackTile.formatDuration(track.duration),
                          ].where((value) => value.isNotEmpty).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: HookType.caption,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      TrackArtwork(
                        url: track.artworkUrl,
                        artist: track.artist,
                        title: track.title,
                        duration: track.duration,
                        size: 68,
                        borderRadius: BorderRadius.circular(12),
                        placeholderColor: colors.surface,
                        iconColor: colors.textSecondary,
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              track.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 19,
                                height: 1.15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(height: 6),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => showArtistPickerOrOpen(
                                context,
                                widget.theme,
                                track.artist,
                                artistId: ytArtistIdOf(track),
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colors.textPrimary.withValues(
                                    alpha: 0.08,
                                  ),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: colors.border.withValues(alpha: 0.4),
                                    width: 0.6,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Flexible(
                                        child: Text(
                                          track.artist,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: colors.textPrimary
                                                .withValues(alpha: 0.88),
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
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.textPrimary,
                        ),
                        child: Icon(
                          HookIcons.play,
                          size: 20,
                          color: colors.background,
                        ),
                      ),
                    ],
                  ),
                  if (_snippets[track] case final String snippet) ...[
                    const SizedBox(height: 14),
                    Text(
                      '«$snippet»',
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: HookType.body,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (track.source.isCatalog) ...[
                    const SizedBox(height: 12),
                    Text(
                      strings.fullVersionOnPlayback,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: HookType.caption,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDiscovery() {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final history = ref.watch(searchHistoryProvider);
    // Circle covers for the artist cards come from whatever artwork the
    // user's own tracks carry; names from favorites first, then history.
    // Collaborating artists are split so each performer gets their own card.
    final artistArt = <String, String>{};
    final artistTracks = <String, MediaTrack>{};
    for (final track in [
      ...ref.watch(favoritesProvider),
      ...ref.watch(historyProvider),
    ]) {
      final names = ArtworkService.splitArtists(track.artist);
      if (names.isEmpty) continue;
      final display = ArtworkService.instance.displayUrl(
        track.artworkUrl,
        artist: track.artist,
        title: track.title,
      );
      for (final name in names) {
        if (name.isEmpty) continue;
        artistTracks.putIfAbsent(name, () => track);
        if (display != null) {
          artistArt.putIfAbsent(name, () => display);
        }
      }
    }
    for (final entry in artistTracks.entries) {
      final realPortrait = YouTubeInnertube.cachedArtistAvatar(entry.key);
      if (realPortrait != null && realPortrait.isNotEmpty) {
        artistArt[entry.key] = realPortrait;
      } else {
        artistArt.putIfAbsent(entry.key, () => entry.value.artworkUrl);
      }
    }
    if (artistArt.isNotEmpty) {
      _warmArtistAvatars(artistArt.keys.take(8));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
      children: [
        Text(
          strings.forgotTitle,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 24,
            height: 1.2,
            fontWeight: FontWeight.w700,
            letterSpacing: -1,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          strings.startAsYouRemember,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: HookType.body,
            height: 1.6,
          ),
        ),
        if (history.isNotEmpty) ...[
          const SizedBox(height: 28),
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.recentQueriesUpper,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: HookType.label,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              IconButton(
                tooltip: strings.clearHistory,
                visualDensity: VisualDensity.compact,
                onPressed: () =>
                    ref.read(searchHistoryProvider.notifier).clear(),
                icon: Icon(
                  HookIcons.deleteForever,
                  size: 19,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in history)
                InputChip(
                  label: Text(query),
                  avatar: Icon(
                    HookIcons.history,
                    size: 16,
                    color: colors.textSecondary,
                  ),
                  onPressed: () => _quickSearch(query),
                  onDeleted: () =>
                      ref.read(searchHistoryProvider.notifier).remove(query),
                  backgroundColor: colors.surface,
                  side: BorderSide.none,
                  labelStyle: TextStyle(
                    color: colors.textPrimary,
                    fontSize: HookType.bodySmall,
                  ),
                ),
            ],
          ),
        ],
        ...[
          const SizedBox(height: 24),
          Text(
            strings.genresTitle,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: HookType.label,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final genre in <({String label, String query})>[
                (label: strings.genrePop, query: 'pop hits'),
                (label: strings.genreRock, query: 'rock classics'),
                (label: strings.genreHipHop, query: 'hip hop hits'),
                (label: strings.genreElectronic, query: 'electronic music'),
                (label: strings.genrePhonk, query: 'phonk'),
                (label: strings.genreRnb, query: 'r&b hits'),
                (label: strings.genreJazz, query: 'jazz'),
                (label: strings.genreIndie, query: 'indie hits'),
                (label: strings.genreClassical, query: 'classical music'),
                (label: strings.genreLofi, query: 'lofi chill'),
                (label: strings.genreMetal, query: 'metal'),
                (label: strings.genreReggae, query: 'reggae'),
              ])
                ActionChip(
                  key: ValueKey('search-genre-${genre.query}'),
                  label: Text(genre.label),
                  onPressed: () => _quickSearch(genre.query),
                  backgroundColor: colors.surface,
                  side: BorderSide(
                    color: colors.border.withValues(alpha: 0.35),
                  ),
                  shape: const StadiumBorder(),
                  labelStyle: TextStyle(
                    color: colors.textPrimary,
                    fontSize: HookType.bodySmall,
                    fontWeight: FontWeight.w600,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                ),
            ],
          ),
        ],
        if (artistArt.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text(
            strings.yourArtistsUpper,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: HookType.label,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 124 + MediaQuery.textScalerOf(context).scale(16),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: artistArt.length.clamp(0, 10),
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final name = artistArt.keys.elementAt(index);
                final artistTrack = artistTracks[name];
                final realPortrait = YouTubeInnertube.cachedArtistAvatar(name);
                final art = realPortrait ?? artistArt[name] ?? '';
                return HookArtistCard(
                  theme: widget.theme,
                  name: name,
                  artworkUrl: art,
                  sampleTrackTitle:
                      realPortrait != null ? null : artistTrack?.title,
                  sampleTrackDuration:
                      realPortrait != null ? null : artistTrack?.duration,
                  onTap: () => openArtistScreen(
                    context,
                    widget.theme,
                    name,
                    browseId: ytPrimaryArtistIdFor(artistTrack, name),
                    initialArtworkUrl: realPortrait,
                  ),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 24),
        _discoveryAction(
          HookIcons.language,
          strings.foreignNameExample,
          strings.foreignNamesCaption,
          () => _quickSearch(strings.foreignNameExample),
        ),
        _discoveryAction(
          HookIcons.lyrics,
          strings.rememberOnlyLine,
          strings.findSongByWords,
          () {
            _clear();
            setState(() => _mode = MusicSearchMode.lyrics);
            _focusNode.requestFocus();
          },
        ),
        _discoveryAction(
          HookIcons.disc,
          'Sunflower',
          'Post Malone & Swae Lee',
          () => _quickSearch('Post Malone Swae Lee Sunflower'),
        ),
      ],
    );
  }

  Widget _discoveryAction(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback action,
  ) {
    final colors = widget.theme.colors;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minVerticalPadding: 12,
      leading: Icon(icon, color: colors.textSecondary, size: 23),
      title: Text(
        title,
        style: TextStyle(
          color: colors.textPrimary,
          fontSize: HookType.heading,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(
          color: colors.textSecondary,
          fontSize: HookType.label,
          height: 1.5,
        ),
      ),
      trailing: Icon(HookIcons.external, color: colors.textSecondary, size: 18),
      onTap: action,
    );
  }
}

/// Keeps the search field on screen while results scroll underneath.
class _PinnedSearchFieldDelegate extends SliverPersistentHeaderDelegate {
  _PinnedSearchFieldDelegate({
    required this.child,
    required this.background,
    required this.borderColor,
  });

  final Widget child;
  final Color background;
  final Color borderColor;
  static const double _extent = 74;

  @override
  double get minExtent => _extent;

  @override
  double get maxExtent => _extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // When rested at top, let the wallpaper/shader show cleanly with no edge-to-edge
    // dark bar. As content scrolls underneath, smoothly introduce frosted blur and
    // a gentle boundary line so rows don't clash with the search bar.
    final progress = (shrinkOffset / 20.0).clamp(0.0, 1.0);
    final hasBackdrop = (shrinkOffset > 0 || overlapsContent) && progress > 0.02;

    final bar = Container(
      width: double.infinity,
      height: _extent,
      decoration: BoxDecoration(
        color: hasBackdrop
            ? background.withValues(alpha: 0.84 * progress)
            : Colors.transparent,
        border: hasBackdrop
            ? Border(
                bottom: BorderSide(
                  color: borderColor.withValues(alpha: 0.25 * progress),
                  width: 0.5,
                ),
              )
            : null,
      ),
      child: child,
    );

    if (!hasBackdrop) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: 10.0 * progress,
          sigmaY: 10.0 * progress,
        ),
        child: bar,
      ),
    );
  }

  @override
  bool shouldRebuild(covariant _PinnedSearchFieldDelegate oldDelegate) =>
      oldDelegate.background != background ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.child != child;
}
