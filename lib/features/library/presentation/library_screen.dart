import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/audio_cache_manager.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_skeleton.dart';
import '../../../core/ui/hook_tap_scale.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/playlist_downloads_provider.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../audio_player/presentation/spotify_track_tile.dart';
import '../../audio_player/presentation/track_downloads_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../import/presentation/import_bottom_sheet.dart';
import '../../stats/stats_screen.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/playlist_artwork.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import 'library_provider.dart';
import 'playlist_detail_screen.dart';

enum _TrackSort { recent, title, artist, duration }

enum _PlaylistSort { libraryOrder, name, size }

class LibraryScreen extends ConsumerStatefulWidget {
  final HookTheme theme;

  const LibraryScreen({super.key, required this.theme});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  int _tabIndex = 0;
  _TrackSort _trackSort = _TrackSort.recent;
  _PlaylistSort _playlistSort = _PlaylistSort.libraryOrder;
  final Set<String> _selected = <String>{};
  List<CachedTrack> _cachedTracks = const [];

  /// Resolved once per screen: the directory does not move while the app runs,
  /// and asking the filesystem on every rebuild would make the tab flicker.
  Future<String>? _cachePathFuture;
  Future<List<CachedTrack>>? _cacheTracksFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(_onTabChanged);
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _onTabChanged() {
    final index = _tabController.index;
    if (index == _tabIndex) return;
    setState(() {
      _tabIndex = index;
      _selected.clear();
      if (index == 3) _cacheTracksFuture = null;
    });
  }

  static String _keyOf(MediaTrack track) => '${track.source.name}:${track.id}';

  bool _matchesQuery(MediaTrack track) {
    if (_query.isEmpty) return true;
    return track.title.toLowerCase().contains(_query) ||
        track.artist.toLowerCase().contains(_query) ||
        (track.album?.toLowerCase().contains(_query) ?? false);
  }

  int _compareTracks(MediaTrack a, MediaTrack b, _TrackSort sort) {
    switch (sort) {
      case _TrackSort.title:
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      case _TrackSort.artist:
        return a.artist.toLowerCase().compareTo(b.artist.toLowerCase());
      case _TrackSort.duration:
        return a.duration.compareTo(b.duration);
      case _TrackSort.recent:
        return 0;
    }
  }

  List<MediaTrack> _visibleTracks(List<MediaTrack> tracks) {
    final filtered = tracks.where(_matchesQuery).toList();
    if (_trackSort == _TrackSort.recent || filtered.length < 2) {
      return filtered;
    }
    filtered.sort((a, b) => _compareTracks(a, b, _trackSort));
    return filtered;
  }

  List<CachedTrack> _visibleCached(List<CachedTrack> cached) {
    final filtered = cached.where((c) => _matchesQuery(c.track)).toList();
    if (_trackSort == _TrackSort.recent || filtered.length < 2) {
      return filtered;
    }
    filtered.sort((a, b) => _compareTracks(a.track, b.track, _trackSort));
    return filtered;
  }

  void _toggleTrackSelection(MediaTrack track) {
    HookHaptics.tap();
    final key = _keyOf(track);
    setState(() {
      if (!_selected.remove(key)) _selected.add(key);
    });
  }

  void _toggleSelectAll(List<MediaTrack> visible) {
    final keys = visible.map(_keyOf).toSet();
    setState(() {
      if (keys.isNotEmpty && keys.every(_selected.contains)) {
        _selected.removeAll(keys);
      } else {
        _selected.addAll(keys);
      }
    });
  }

  void _downloadSelection(List<MediaTrack> tracks) {
    HookHaptics.tap();
    ref.read(playlistDownloadsProvider.notifier).downloadAll(tracks);
    setState(_selected.clear);
  }

  Future<void> _removeSelection(List<MediaTrack> tracks) async {
    final tab = _tabIndex;
    if (tab == 0) {
      final notifier = ref.read(favoritesProvider.notifier);
      for (final track in tracks) {
        await notifier.toggleFavorite(track);
      }
    } else if (tab == 2) {
      final notifier = ref.read(historyProvider.notifier);
      for (final track in tracks) {
        await notifier.removeTrack(track);
      }
    } else if (tab == 3) {
      final notifier = ref.read(trackDownloadsProvider.notifier);
      for (final track in tracks) {
        await notifier.remove(track);
      }
      ref.invalidate(cacheSizeProvider);
      _cacheTracksFuture = null;
    }
    if (!mounted) return;
    setState(_selected.clear);
    if (tab == 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).trackRemovedFromCache),
        ),
      );
    }
  }

  String _removeLabel(AppLocalizations strings) {
    switch (_tabIndex) {
      case 0:
        return strings.removeFavorite;
      case 2:
        return strings.removeFromHistory;
      default:
        return strings.delete;
    }
  }

  IconData _removeIcon() {
    switch (_tabIndex) {
      case 0:
        return HookIcons.heart;
      case 2:
        return HookIcons.history;
      default:
        return HookIcons.delete;
    }
  }

  static List<MediaTrack> _mergeTracks(
    List<MediaTrack> base,
    List<MediaTrack> extra,
  ) {
    final merged = List<MediaTrack>.from(base);
    final seen = merged.map(_keyOf).toSet();
    for (final track in extra) {
      if (seen.add(_keyOf(track))) merged.add(track);
    }
    return merged;
  }

  Future<void> _addSelectionToPlaylist(List<MediaTrack> tracks) async {
    final playlists = ref.read(playlistsProvider);
    if (playlists.isEmpty) {
      await _createPlaylistWith(tracks);
      return;
    }
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final target = await showModalBottomSheet<String>(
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
                leading: Icon(HookIcons.playlist, color: colors.primary),
                title: Text(
                  entry.key,
                  style: TextStyle(color: colors.textPrimary),
                ),
                subtitle: Text(
                  strings.tracksCount(entry.value.length),
                  style: TextStyle(color: colors.textSecondary),
                ),
                onTap: () => Navigator.of(sheetContext).pop(entry.key),
              ),
            Divider(color: colors.border.withValues(alpha: 0.25), height: 1),
            ListTile(
              leading: Icon(HookIcons.add, color: colors.textPrimary),
              title: Text(
                strings.newPlaylist,
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.of(sheetContext).pop(''),
            ),
          ],
        ),
      ),
    );
    if (!mounted || target == null) return;
    if (target.isEmpty) {
      await _createPlaylistWith(tracks);
      return;
    }
    final existing = ref.read(playlistsProvider)[target] ?? const <MediaTrack>[];
    final merged = _mergeTracks(existing, tracks);
    await ref.read(playlistsProvider.notifier).savePlaylist(target, merged);
    if (!mounted) return;
    setState(_selected.clear);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(strings.addedToPlaylist)));
  }

  Future<void> _createPlaylistWith(List<MediaTrack> tracks) async {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NewPlaylistDialog(
        colors: colors,
        initialName: strings.myPlaylist,
        title: strings.newPlaylist,
        hint: strings.name,
        cancelLabel: strings.cancel,
        createLabel: strings.create,
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await ref.read(playlistsProvider.notifier).savePlaylist(name.trim(), tracks);
    if (!mounted) return;
    setState(_selected.clear);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.of(context).addedToPlaylist)),
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final favorites = ref.watch(favoritesProvider);
    final history = ref.watch(historyProvider);
    final queueNotifier = ref.read(queueProvider.notifier);
    final currentTrack = ref.watch(currentTrackProvider);
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final visibleFavorites = _visibleTracks(favorites);
    final visibleHistory = _visibleTracks(history);
    final offlineTracks = _cachedTracks.map((cached) => cached.track).toList();
    final visibleOffline = _visibleTracks(offlineTracks);
    final visibleForTab = _tabIndex == 0
        ? visibleFavorites
        : _tabIndex == 2
        ? visibleHistory
        : _tabIndex == 3
        ? visibleOffline
        : const <MediaTrack>[];
    final byKey = <String, MediaTrack>{
      for (final track in [...favorites, ...history, ...offlineTracks])
        _keyOf(track): track,
    };
    final selectedTracks = _selected
        .map((key) => byKey[key])
        .whereType<MediaTrack>()
        .toList();

    // A finished batch download may have added files to the offline cache;
    // drop the memoized listing so the tab picks them up.
    ref.listen<PlaylistDownloadState>(playlistDownloadsProvider, (
      previous,
      next,
    ) {
      if (previous?.running == true && !next.running && mounted) {
        setState(() => _cacheTracksFuture = null);
      }
    });

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_selected.isNotEmpty)
              _buildSelectionHeader(visibleForTab, colors, strings)
            else
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strings.library,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: HookType.display,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.7,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          strings.localCollection,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: HookType.bodySmall,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    key: const ValueKey('library-stats'),
                    tooltip: strings.statsTitle,
                    icon: Icon(
                      HookIcons.stats,
                      color: colors.textSecondary,
                    ),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => StatsScreen(theme: widget.theme),
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey('library-import'),
                    tooltip: strings.importMusic,
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: Icon(
                      HookIcons.download,
                      color: colors.textPrimary,
                    ),
                    onPressed: () =>
                        ImportBottomSheet.show(context, widget.theme),
                  ),
                ],
              ),
            ),

            // Tab bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: HookSpace.md),
              child: TabBar(
                controller: _tabController,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelPadding: const EdgeInsets.symmetric(horizontal: HookSpace.sm),
                indicatorColor: colors.accent,
                indicatorWeight: 3,
                indicatorSize: TabBarIndicatorSize.label,
                labelColor: colors.textPrimary,
                unselectedLabelColor: colors.textSecondary,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                ),
                dividerColor: colors.border.withValues(alpha: 0.2),
                tabs: [
                  Tab(text: strings.favorites),
                  Tab(text: strings.playlists),
                  Tab(text: strings.history),
                  Tab(text: strings.offline),
                ],
              ),
            ),
            _buildSearchAndSortRow(colors, strings),

            // Tab contents
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // 1. Favorites Tab
                  _buildTrackList(
                    tracks: visibleFavorites,
                    emptyMessage: favorites.isEmpty
                        ? strings.favoritesEmpty
                        : strings.libraryNoMatches,
                    emptyIcon: favorites.isEmpty
                        ? HookIcons.heart
                        : HookIcons.noResults,
                    onPlayAll: visibleFavorites.isNotEmpty
                        ? () => queueNotifier.playQueue(visibleFavorites)
                        : null,
                    onShuffle: visibleFavorites.isNotEmpty
                        ? () {
                            final shuffled = List<MediaTrack>.from(
                              visibleFavorites,
                            )..shuffle();
                            queueNotifier.playQueue(shuffled);
                          }
                        : null,
                    currentTrackId: currentTrack?.id,
                    currentTrackSource: currentTrack?.source,
                  ),

                  // 2. Playlists Tab
                  _buildPlaylistsTab(),

                  // 3. History Tab
                  _buildTrackList(
                    tracks: visibleHistory,
                    emptyMessage: history.isEmpty
                        ? strings.historyEmpty
                        : strings.libraryNoMatches,
                    emptyIcon: history.isEmpty
                        ? HookIcons.history
                        : HookIcons.noResults,
                    onPlayAll: visibleHistory.isNotEmpty
                        ? () => queueNotifier.playQueue(visibleHistory)
                        : null,
                    trailingHeaderAction: history.isNotEmpty
                        ? TextButton.icon(
                            icon: const Icon(
                              HookIcons.deleteForever,
                              size: 16,
                            ),
                            label: Text(strings.clear),
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              foregroundColor: colors.textSecondary,
                            ),
                            onPressed: () =>
                                ref.read(historyProvider.notifier).clear(),
                          )
                        : null,
                    currentTrackId: currentTrack?.id,
                    currentTrackSource: currentTrack?.source,
                  ),

                  // 4. Offline Cache Tab
                  _buildCacheTab(),
                ],
              ),
            ),
            if (_selected.isNotEmpty) _buildSelectionBar(selectedTracks),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionHeader(
    List<MediaTrack> visible,
    HookColors colors,
    AppLocalizations strings,
  ) {
    final allSelected =
        visible.isNotEmpty &&
        visible.every((track) => _selected.contains(_keyOf(track)));
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 12, 12),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('library-selection-close'),
            tooltip: strings.close,
            icon: Icon(HookIcons.close, color: colors.textPrimary),
            onPressed: () => setState(_selected.clear),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              strings.selectedCount(_selected.length),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.heading,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            key: const ValueKey('library-select-all'),
            onPressed: visible.isEmpty
                ? null
                : () => _toggleSelectAll(visible),
            style: TextButton.styleFrom(
              foregroundColor: colors.textPrimary,
              minimumSize: const Size(48, 44),
            ),
            child: Text(allSelected ? strings.clearSelection : strings.selectAll),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndSortRow(HookColors colors, AppLocalizations strings) {
    final fieldBorder = OutlineInputBorder(
      borderRadius: HookRadius.lgAll,
      borderSide: BorderSide(color: colors.border.withValues(alpha: 0.35)),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 46,
              child: TextField(
                key: const ValueKey('library-search-field'),
                controller: _searchController,
                onChanged: (value) => setState(() {
                  _query = value.trim().toLowerCase();
                }),
                textInputAction: TextInputAction.search,
                style: TextStyle(color: colors.textPrimary, fontSize: 14),
                decoration: InputDecoration(
                  isDense: true,
                  filled: true,
                  fillColor: colors.raised,
                  hintText: strings.librarySearchHint,
                  hintStyle: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 14,
                  ),
                  prefixIcon: Icon(
                    HookIcons.search,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 38,
                    minHeight: 40,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: strings.clear,
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          icon: Icon(
                            HookIcons.close,
                            color: colors.textSecondary,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: fieldBorder,
                  enabledBorder: fieldBorder,
                  focusedBorder: OutlineInputBorder(
                    borderRadius: HookRadius.lgAll,
                    borderSide: BorderSide(color: colors.accent),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _buildSortButton(colors, strings),
        ],
      ),
    );
  }

  Widget _buildSortButton(HookColors colors, AppLocalizations strings) {
    final playlistTab = _tabIndex == 1;
    final selectedIndex = playlistTab
        ? (_playlistSort == _PlaylistSort.name ? 0 : 1)
        : _trackSort.index;
    final labels = playlistTab
        ? [strings.sortTitle, strings.sortSize]
        : [
            strings.sortRecent,
            strings.sortTitle,
            strings.sortArtist,
            strings.sortDuration,
          ];
    return SizedBox(
      width: 40,
      height: 40,
      child: PopupMenuButton<int>(
        key: const ValueKey('library-sort-button'),
        tooltip: strings.sortBy,
        icon: Icon(HookIcons.sort, color: colors.textSecondary, size: 20),
        color: colors.surface,
        shape: RoundedRectangleBorder(borderRadius: HookRadius.mdAll),
        onSelected: (value) {
          setState(() {
            if (playlistTab) {
              _playlistSort = value == 0
                  ? _PlaylistSort.name
                  : _PlaylistSort.size;
            } else {
              _trackSort = _TrackSort.values[value];
            }
          });
        },
        itemBuilder: (context) => [
          for (var i = 0; i < labels.length; i++)
            _sortItem(i, labels[i], i == selectedIndex, colors),
        ],
      ),
    );
  }

  PopupMenuItem<int> _sortItem(
    int value,
    String label,
    bool selected,
    HookColors colors,
  ) {
    return PopupMenuItem<int>(
      value: value,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? colors.primary : colors.textPrimary,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 14,
              ),
            ),
          ),
          if (selected)
            Icon(HookIcons.check, size: 16, color: colors.primary),
        ],
      ),
    );
  }

  Widget _buildSelectionBar(List<MediaTrack> selectedTracks) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final batchRunning = ref.watch(playlistDownloadsProvider).running;
    return Material(
      key: const ValueKey('library-selection-bar'),
      color: colors.surface,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: _SelectionAction(
                  actionKey: 'library-bulk-download',
                  icon: HookIcons.download,
                  label: strings.download,
                  tooltip: strings.downloadSelected,
                  colors: colors,
                  onTap: batchRunning || selectedTracks.isEmpty
                      ? null
                      : () => _downloadSelection(selectedTracks),
                ),
              ),
              Expanded(
                child: _SelectionAction(
                  actionKey: 'library-bulk-playlist',
                  icon: HookIcons.playlistAdd,
                  label: strings.addToPlaylist,
                  tooltip: strings.addToPlaylist,
                  colors: colors,
                  onTap: selectedTracks.isEmpty
                      ? null
                      : () => _addSelectionToPlaylist(selectedTracks),
                ),
              ),
              Expanded(
                child: _SelectionAction(
                  actionKey: 'library-bulk-remove',
                  icon: _removeIcon(),
                  label: _removeLabel(strings),
                  tooltip: _removeLabel(strings),
                  colors: colors,
                  onTap: selectedTracks.isEmpty
                      ? null
                      : () => _removeSelection(selectedTracks),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistsTab() {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final playlists = ref.watch(playlistsProvider);
    final queueNotifier = ref.read(queueProvider.notifier);
    // Imported playlists ship without covers; resolve them in the background
    // (idempotent inside the notifier, so rebuilds are cheap). The catalog
    // goes first; SoundCloud and the resolver server cover it when Apple is
    // unreachable.
    Future.microtask(() {
      if (!mounted) return;
      ref
          .read(playlistsProvider.notifier)
          .backfillArtwork(
            catalog: ref.read(playlistArtworkCatalogProvider),
            artworkFallback: (query) => ref
                .read(streamResolverProvider)
                .search(query: query, sources: {
                  TrackSource.soundcloud,
                  TrackSource.remote,
                }),
          );
    });

    if (playlists.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        child: Column(
          children: [
            Icon(
              HookIcons.playlist,
              size: 40,
              color: colors.textSecondary,
            ),
            const SizedBox(height: 20),
            Text(
              strings.noPlaylists,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.title,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              strings.importPlaylistHint,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.body,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              icon: const Icon(HookIcons.download, size: 20),
              label: Text(strings.importMusicAction),
              style: FilledButton.styleFrom(
                backgroundColor: colors.textPrimary,
                foregroundColor: colors.background,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
              ),
              onPressed: () => ImportBottomSheet.show(context, widget.theme),
            ),
          ],
        ),
      );
    }

    final entries =
        playlists.entries
            .where(
              (entry) =>
                  _query.isEmpty || entry.key.toLowerCase().contains(_query),
            )
            .toList();
    if (_playlistSort == _PlaylistSort.name) {
      entries.sort(
        (a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()),
      );
    } else if (_playlistSort == _PlaylistSort.size) {
      entries.sort((a, b) => b.value.length.compareTo(a.value.length));
    }
    if (entries.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        child: Column(
          children: [
            Icon(HookIcons.noResults, size: 40, color: colors.textSecondary),
            const SizedBox(height: 20),
            Text(
              strings.libraryNoMatches,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.body,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        final name = entry.key;
        final tracks = entry.value;

        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: HookTapScale(
            scaleDown: 0.98,
            child: Material(
              color: colors.surface,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                leading: PlaylistArtwork(
                  urls: tracks.map((track) => track.artworkUrl),
                  tracks: tracks,
                  size: 50,
                  borderRadius: BorderRadius.circular(10),
                  placeholderColor: colors.surface,
                  iconColor: colors.textSecondary,
                ),
                title: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.bold,
                    fontSize: HookType.body,
                  ),
                ),
                subtitle: Text(
                  strings.tracksCount(tracks.length),
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: HookType.label,
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  tooltip: strings.playlistActions,
                  icon: Icon(
                    HookIcons.more,
                    color: colors.textSecondary,
                  ),
                  onSelected: (value) {
                    if (value == 'play') queueNotifier.playQueue(tracks);
                    if (value == 'delete') {
                      ref.read(playlistsProvider.notifier).deletePlaylist(name);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'play',
                      enabled: tracks.isNotEmpty,
                      child: Text(strings.playPlaylist),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        strings.deletePlaylist,
                        style: TextStyle(color: widget.theme.colors.danger),
                      ),
                    ),
                  ],
                ),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlaylistDetailScreen(
                        theme: widget.theme,
                        name: name,
                        tracks: tracks,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTrackList({
    required List<MediaTrack> tracks,
    required String emptyMessage,
    required IconData emptyIcon,
    VoidCallback? onPlayAll,
    VoidCallback? onShuffle,
    Widget? trailingHeaderAction,
    String? currentTrackId,
    TrackSource? currentTrackSource,
  }) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);

    if (tracks.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
        child: Column(
          children: [
            Icon(emptyIcon, size: 40, color: colors.textSecondary),
            const SizedBox(height: 20),
            Text(
              emptyMessage,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.body,
                height: 1.5,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onPlayAll != null)
                  FilledButton.icon(
                    icon: const Icon(HookIcons.play, size: 20),
                    label: Text(strings.playAll),
                    style: FilledButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: colors.onAccent,
                      shape: const StadiumBorder(),
                      minimumSize: const Size(48, 48),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    onPressed: onPlayAll,
                  ),
                if (onShuffle != null)
                  IconButton.outlined(
                    tooltip: strings.shuffle,
                    style: IconButton.styleFrom(shape: const CircleBorder()),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    icon: const Icon(
                      HookIcons.shuffle,
                      size: 22,
                    ),
                    color: colors.textPrimary,
                    onPressed: onShuffle,
                  ),
                if (trailingHeaderAction != null) trailingHeaderAction,
              ],
            ),
          ),
        ),

        // Track List
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.only(bottom: 24, left: 4, right: 4),
            itemCount: tracks.length,
            separatorBuilder: (_, __) => Divider(
              height: 1,
              color: colors.border.withValues(alpha: 0.15),
            ),
            itemBuilder: (context, index) {
              final track = tracks[index];
              final isCurrent =
                  track.id == currentTrackId &&
                  track.source == currentTrackSource;
              final key = _keyOf(track);
              final selecting = _selected.isNotEmpty;
              final selected = _selected.contains(key);

              return SpotifyTrackTile(
                theme: widget.theme,
                track: track,
                isCurrent: isCurrent,
                selectionMode: selecting,
                selected: selected,
                onLongPress: () => _toggleTrackSelection(track),
                onTap: () {
                  if (_selected.isNotEmpty) {
                    _toggleTrackSelection(track);
                    return;
                  }
                  ref
                      .read(queueProvider.notifier)
                      .playQueue(tracks, startIndex: index);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCacheTab() {
    final cacheManager = ref.watch(audioCacheManagerProvider);
    final colors = widget.theme.colors;
    final danger = colors.danger;
    final strings = AppLocalizations.of(context);

    final future = _cacheTracksFuture ??= cacheManager.getCachedTracks();
    return FutureBuilder<List<CachedTrack>>(
      future: future,
      builder: (context, snapshot) {
        final cachedTracks = snapshot.data ?? const <CachedTrack>[];
        _cachedTracks = cachedTracks;
        final visibleCached = _visibleCached(cachedTracks);
        final bytes = cachedTracks.fold<int>(
          0,
          (total, cachedTrack) => total + cachedTrack.sizeBytes,
        );

        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Main Cache Info Card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(
                    widget.theme.styling.borderRadius,
                  ),
                  border: Border.all(
                    color: colors.border.withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  children: [
                    Icon(
                      HookIcons.download,
                      size: 32,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      strings.localAudioCache,
                      style: TextStyle(
                        fontSize: HookType.heading,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      strings.cacheDescription,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: HookType.bodySmall,
                        color: colors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: colors.border.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        strings.deviceUsage(_formatBytes(bytes)),
                        style: TextStyle(
                          fontSize: HookType.bodySmall,
                          fontWeight: FontWeight.bold,
                          color: colors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton.icon(
                      icon: const Icon(HookIcons.delete, size: 18),
                      label: Text(strings.clearCache),
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        elevation: 0,
                        backgroundColor: danger.withValues(alpha: 0.15),
                        foregroundColor: danger,
                        side: BorderSide(color: danger),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      onPressed: bytes > 0
                          ? () => _confirmClearCache(cacheManager)
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                strings.savedTracksUpper(cachedTracks.length),
                style: TextStyle(
                  fontSize: HookType.label,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.1,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              if (snapshot.connectionState == ConnectionState.waiting)
                SkeletonTrackList(count: 3, label: strings.loading)
              else if (cachedTracks.isEmpty)
                _buildEmptyCacheList()
              else if (visibleCached.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 24,
                  ),
                  child: Column(
                    children: [
                      Icon(
                        HookIcons.noResults,
                        size: 36,
                        color: colors.textSecondary,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        strings.libraryNoMatches,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: HookType.body,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...visibleCached.map(
                  (cachedTrack) =>
                      _buildCachedTrackTile(cachedTrack, cacheManager),
                ),
              const SizedBox(height: HookSpace.xxl),
              Text(
                strings.cacheFeaturesUpper,
                style: TextStyle(
                  fontSize: HookType.caption,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.1,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: HookSpace.md),
              _buildStoragePanel(cacheManager),
              _buildFeatureTile(
                HookIcons.offline,
                strings.offlineFirst,
                strings.offlineFirstDescription,
              ),
              _buildFeatureTile(
                HookIcons.premium,
                strings.maximumBitrate,
                strings.maximumBitrateDescription,
              ),
              _buildFeatureTile(
                HookIcons.battery,
                strings.trafficAndBattery,
                strings.trafficAndBatteryDescription,
              ),
            ],
          ),
        );
      },
    );
  }

  /// The folder the files actually live in. The old copy here only advertised
  /// "offline first" and "maximum bitrate" with nothing a listener could act
  /// on; a path they can copy is worth more than three slogans.
  Widget _buildStoragePanel(AudioCacheManager cacheManager) {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: HookSpace.md),
      child: Material(
        color: colors.surface,
        borderRadius: HookRadius.mdAll,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            HookSpace.lg,
            HookSpace.md,
            HookSpace.sm,
            HookSpace.md,
          ),
          child: Row(
            children: [
              Icon(HookIcons.folder, size: 20, color: colors.textSecondary),
              const SizedBox(width: HookSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.cacheFolder,
                      style: TextStyle(
                        fontSize: HookType.bodySmall,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: HookSpace.hair),
                    FutureBuilder<String>(
                      future: _cachePathFuture ??= _resolveCachePath(
                        cacheManager,
                      ),
                      builder: (context, snapshot) {
                        // No resolvable directory (unsupported platform, fake
                        // in a widget test): say nothing rather than show a
                        // path that does not exist.
                        final path = snapshot.data;
                        if (path == null || path.isEmpty) {
                          return Text(
                            snapshot.connectionState ==
                                    ConnectionState.waiting
                                ? strings.loading
                                : '',
                            style: TextStyle(
                              fontSize: HookType.label,
                              color: colors.textSecondary,
                            ),
                          );
                        }
                        return Text(
                          path,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: HookType.label,
                            color: colors.textSecondary,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: strings.copyPath,
                icon: Icon(HookIcons.copy, size: 18),
                color: colors.textSecondary,
                onPressed: () async {
                  final path = await _resolveCachePath(cacheManager);
                  if (path.isEmpty) return;
                  await Clipboard.setData(ClipboardData(text: path));
                  if (!mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(strings.pathCopied)));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Wraps the lookup so a platform without a cache directory (or a test
  /// double that does not implement it) degrades to "no path", not a red
  /// screen.
  Future<String> _resolveCachePath(AudioCacheManager cacheManager) async {
    try {
      return await cacheManager.getCacheDirectoryPath();
    } catch (_) {
      return '';
    }
  }

  Widget _buildEmptyCacheList() {
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(widget.theme.styling.borderRadius),
        border: Border.all(color: colors.border.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(
            HookIcons.downloadFile,
            size: 36,
            color: colors.textSecondary.withValues(alpha: 0.6),
          ),
          const SizedBox(height: 8),
          Text(
            strings.cacheEmpty,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            strings.cachedTracksAppear,
            style: TextStyle(color: colors.textSecondary, fontSize: HookType.label),
          ),
        ],
      ),
    );
  }

  Widget _buildCachedTrackTile(
    CachedTrack cachedTrack,
    AudioCacheManager cacheManager,
  ) {
    final track = cachedTrack.track;
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final selecting = _selected.isNotEmpty;
    final selected = _selected.contains(_keyOf(track));

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.14)
            : colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected
              ? BorderSide(color: colors.primary.withValues(alpha: 0.55))
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
          leading: TrackArtwork(
            url: track.artworkUrl,
            artist: track.artist,
            title: track.title,
            duration: track.duration,
            size: 44,
            borderRadius: BorderRadius.circular(8),
            placeholderColor: colors.surface,
            iconColor: colors.textSecondary,
          ),
          title: Text(
            track.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: Text(
            '${track.artist} · ${_formatBytes(cachedTrack.sizeBytes)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.textSecondary, fontSize: HookType.label),
          ),
          trailing: selecting
              ? Padding(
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
              : IconButton(
                  tooltip: strings.removeFromCache,
                  icon: const Icon(HookIcons.delete),
                  color: widget.theme.colors.danger.withValues(alpha: 0.8),
                  onPressed: () =>
                      _confirmRemoveCachedTrack(cacheManager, cachedTrack),
                ),
          onLongPress: () => _toggleTrackSelection(track),
          onTap: () {
            if (_selected.isNotEmpty) {
              _toggleTrackSelection(track);
              return;
            }
            ref.read(queueProvider.notifier).playTrack(track);
          },
        ),
      ),
    );
  }

  Future<void> _confirmRemoveCachedTrack(
    AudioCacheManager cacheManager,
    CachedTrack cachedTrack,
  ) async {
    final strings = AppLocalizations.of(context);
    final dialogColors = widget.theme.colors;
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.removeCachedTrackTitle),
        content: Text(strings.removeCachedTrackBody(cachedTrack.track.title)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: dialogColors.danger,
              foregroundColor: dialogColors.onDanger,
            ),
            child: Text(strings.delete),
          ),
        ],
      ),
    );

    if (shouldRemove != true || !mounted) return;

    await cacheManager.removeCachedTrack(cachedTrack.cacheKey);
    if (!mounted) return;
    ref.invalidate(cacheSizeProvider);
    setState(() {
      _cacheTracksFuture = null;
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(strings.trackRemovedFromCache)));
  }

  Future<void> _confirmClearCache(AudioCacheManager cacheManager) async {
    final strings = AppLocalizations.of(context);
    final dialogColors = widget.theme.colors;
    final shouldClear = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(strings.clearCacheTitle),
        content: Text(strings.clearCacheBody),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(strings.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: dialogColors.danger,
              foregroundColor: dialogColors.onDanger,
            ),
            child: Text(strings.delete),
          ),
        ],
      ),
    );

    if (shouldClear != true || !mounted) return;

    await cacheManager.clearAllCache();
    if (!mounted) return;
    ref.invalidate(cacheSizeProvider);
    setState(() {
      _cacheTracksFuture = null;
      _selected.clear();
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(strings.cacheCleared)));
  }

  Widget _buildFeatureTile(IconData icon, String title, String subtitle) {
    final colors = widget.theme.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 20, color: colors.textSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: HookType.bodySmall,
                    fontWeight: FontWeight.bold,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: HookType.label,
                    color: colors.textSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NewPlaylistDialog extends StatefulWidget {
  final HookColors colors;
  final String initialName;
  final String title;
  final String hint;
  final String cancelLabel;
  final String createLabel;

  const _NewPlaylistDialog({
    required this.colors,
    required this.initialName,
    required this.title,
    required this.hint,
    required this.cancelLabel,
    required this.createLabel,
  });

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(
        widget.title,
        style: TextStyle(color: colors.textPrimary),
      ),
      content: TextField(
        controller: _controller,
        autofocus: true,
        style: TextStyle(color: colors.textPrimary),
        decoration: InputDecoration(hintText: widget.hint),
        onSubmitted: (value) => Navigator.of(context).pop(value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: Text(widget.createLabel),
        ),
      ],
    );
  }
}

class _SelectionAction extends StatelessWidget {
  final String actionKey;
  final IconData icon;
  final String label;
  final String tooltip;
  final HookColors colors;
  final VoidCallback? onTap;

  const _SelectionAction({
    required this.actionKey,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.colors,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final color = colors.textPrimary.withValues(alpha: enabled ? 1 : 0.4);
    return Tooltip(
      message: tooltip,
      child: InkWell(
        key: ValueKey(actionKey),
        borderRadius: HookRadius.smAll,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontSize: HookType.caption,
                  fontWeight: FontWeight.w600,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
