import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/localization/localized_labels.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../extractor/models/media_track.dart';
import '../../library/presentation/library_provider.dart';
import '../../recommendations/recommendation_service.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/dynamic_shader_background.dart';
import '../../theme_engine/presentation/track_artwork.dart';
import 'player_state_provider.dart';
import 'sleep_timer_provider.dart';
import 'spotify_track_tile.dart';
import 'track_action_data.dart';

enum _Page {
  menu,
  playlist,
  timer,
  moments,
  share,
  source,
  info,
  report,
  songs,
}

Future<void> showTrackActionsSheet(
  BuildContext context,
  WidgetRef ref,
  HookTheme theme,
  MediaTrack song, {
  bool openSources = false,
}) async {
  final tint =
      AmbientThemeScope.of(context)?.dominantColor ?? theme.colors.accent;
  final choice = await showModalBottomSheet<_Page>(
    context: context,
    backgroundColor: Colors.transparent,
    showDragHandle: false,
    isScrollControlled: true,
    useSafeArea: true,
    barrierColor: Colors.black54,
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => TrackActionsSheet(
      theme: theme,
      song: song,
      tint: tint,
      openSources: openSources,
    ),
  );
  if (!context.mounted) return;
  if (choice == _Page.playlist) {
    await chooseTrackPlaylist(context, ref, theme, song);
  } else if (choice == _Page.timer) {
    showSleepTimerSheet(context, AppLocalizations.of(context));
  }
}

class TrackActionsSheet extends ConsumerStatefulWidget {
  const TrackActionsSheet({
    super.key,
    required this.theme,
    required this.song,
    required this.tint,
    this.openSources = false,
  });
  final HookTheme theme;
  final MediaTrack song;
  final Color tint;
  final bool openSources;

  @override
  ConsumerState<TrackActionsSheet> createState() => _TrackActionsSheetState();
}

class _TrackActionsSheetState extends ConsumerState<TrackActionsSheet> {
  _Page page = _Page.menu;
  SongList? list;
  Future<List<MediaTrack>>? results;
  String? issue;
  String? failure;
  TrackSource? switching;
  int attempt = 0;
  bool timed = false;
  String? markedRecordingKey;
  bool findingOriginal = false;
  bool originalChecked = false;
  List<MediaTrack> originals = const [];
  late final int seconds;
  late final String key;
  late final String momentKey;
  MediaTrack get song => widget.song;
  AppLocalizations get s => AppLocalizations.of(context);
  Color get ink => widget.theme.colors.textPrimary;
  Color get muted => widget.theme.colors.textSecondary;
  Color get accent => widget.theme.colors.accent;
  Color get fill => ink.withValues(alpha: 0.055);
  String get elapsed => momentTime(seconds);

  @override
  void initState() {
    super.initState();
    page = widget.openSources ? _Page.source : _Page.menu;
    final player = ref.read(audioPlayerServiceProvider);
    seconds = player.playbackSource == null
        ? 0
        : player.rawPlayer.position.inSeconds;
    key = RecommendationService.songKey(song);
    momentKey = '${song.source.name}:${song.id}';
  }

  void open(_Page next) {
    setState(() {
      attempt++;
      switching = null;
      failure = null;
      page = next;
    });
  }

  void discover(SongList selection) {
    final hidden = ref.read(hiddenSongsProvider);
    list = selection;
    results = TrackDiscovery(ref.read(streamResolverProvider))
        .load(selection, song, hidden)
        .timeout(const Duration(seconds: 20));
    open(_Page.songs);
  }

  Future<void> change(TrackSource source) async {
    final token = ++attempt;
    bool active() =>
        mounted &&
        attempt == token &&
        ModalRoute.of(context)?.isCurrent == true;
    setState(() {
      switching = source;
      failure = null;
    });
    try {
      final success = await ref
          .read(audioPlayerServiceProvider)
          .changeSource(source, active: active);
      if (!active()) return;
      if (success) {
        open(_Page.menu);
      } else {
        setState(() => failure = s.noOtherSource);
      }
    } catch (_) {
      if (active()) setState(() => failure = s.connectionFailed);
    } finally {
      if (active()) setState(() => switching = null);
    }
  }

  Future<void> markReupload() async {
    final player = ref.read(audioPlayerServiceProvider);
    final resolver = ref.read(streamResolverProvider);
    final storage = ref.read(localStorageServiceProvider);
    final recording = player.publicRecording ?? song;
    final recordingKey = '${recording.source.name}:${recording.id}';
    await storage.markReupload(recordingKey, key);
    resolver.forgetMatch(song);
    if (recordingKey != '${song.source.name}:${song.id}') {
      resolver.forgetMatch(recording);
    }
    ref.invalidate(homeMixTracksProvider);
    if (!mounted) return;
    setState(() {
      markedRecordingKey = recordingKey;
      failure = null;
      originals = const [];
      originalChecked = false;
    });
    unawaited(findOriginal(recording));
  }

  Future<void> undoReupload(String recordingKey) async {
    final storage = ref.read(localStorageServiceProvider);
    await storage.undoReupload(recordingKey);
    ref.invalidate(homeMixTracksProvider);
    if (!mounted) return;
    setState(() {
      markedRecordingKey = null;
      originals = const [];
      originalChecked = false;
      failure = null;
    });
  }

  Future<void> findOriginal(MediaTrack recording) async {
    if (findingOriginal) return;
    setState(() {
      findingOriginal = true;
      failure = null;
    });
    try {
      final cards = await ref
          .read(streamResolverProvider)
          .officialCardsFor(recording, forceSearch: true);
      if (!mounted) return;
      setState(() {
        originals = cards
            .where((card) => card.source != song.source || card.id != song.id)
            .where(
              (card) =>
                  card.source != recording.source || card.id != recording.id,
            )
            .toList();
        originalChecked = true;
      });
    } catch (_) {
      if (mounted) setState(() => failure = s.connectionFailed);
    } finally {
      if (mounted) setState(() => findingOriginal = false);
    }
  }

  Future<void> playOriginal(MediaTrack card) async {
    setState(() {
      switching = card.source;
      failure = null;
    });
    try {
      final player = ref.read(audioPlayerServiceProvider);
      final position = player.rawPlayer.position;
      final target = card.duration > Duration.zero && position >= card.duration
          ? Duration.zero
          : position;
      await player.playIdentified(card, target);
    } catch (_) {
      if (mounted) setState(() => failure = s.connectionFailed);
    } finally {
      if (mounted) setState(() => switching = null);
    }
  }

  Future<void> share(String text) async {
    final box = context.findRenderObject() as RenderBox?;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: text,
          subject: song.title,
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (_) {
      if (mounted) setState(() => failure = s.connectionFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    // Don't seek or switch providers on a different song after an auto-skip.
    ref.listen(currentTrackProvider, (_, current) {
      if (current?.id != song.id || current?.source != song.source) {
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      }
    });
    final source = ref.watch(playbackSourceProvider);
    final timer = ref.watch(sleepTimerProvider);
    final remaining = timer.remaining;
    final storage = ref.watch(localStorageServiceProvider);
    final hidden = ref.watch(hiddenSongsProvider).contains(key);
    final moments = storage.songMoments(momentKey);
    final player = ref.read(audioPlayerServiceProvider);
    final recording = player.publicRecording ?? song;
    final recordingKey = '${recording.source.name}:${recording.id}';
    final reports = storage.getReuploadReports();
    final markedKey = reports[recordingKey] == key
        ? recordingKey
        : markedRecordingKey ??
              reports.entries
                  .where((entry) => entry.value == key)
                  .map((entry) => entry.key)
                  .firstOrNull;
    final reuploadReported = markedKey != null;
    final duration = ref.watch(resolvedTrackDurationProvider) ?? song.duration;
    final album = song.album?.trim() ?? '';
    final base = widget.theme.colors.surface;
    final title = switch (page) {
      _Page.moments => s.savedMoments,
      _Page.share => s.trackShare,
      _Page.report => s.reportSong,
      _Page.info => s.trackDetails,
      _Page.source => s.switchSource,
      _Page.songs => switch (list!) {
        SongList.album => album,
        SongList.related => s.similarTracksPrefix,
        SongList.versions => s.trackVersions,
      },
      _ => song.title,
    };
    final from = '${s.shareFrom} $elapsed';
    final providerName = source?.labelFor(s) ?? s.selectingSource;
    final name = '${song.artist} — ${song.title}';
    final url =
        publicSongLink(
          player.publicRecording ?? song,
          seconds: timed ? seconds : 0,
        ) ??
        publicSongLink(song, seconds: timed ? seconds : 0);
    final report = [
      'Hook · $issue',
      name,
      '$providerName · $elapsed',
    ].join('\n');
    final message = [
      name,
      if (timed) from,
      if (url != null) url.toString(),
    ].join('\n');
    final body = <Widget>[
      if (page == _Page.menu) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _quick(
              HookIcons.playlistAdd,
              s.quickPlaylist,
              () => Navigator.pop(context, _Page.playlist),
              tooltip: s.addToPlaylist,
            ),
            const SizedBox(width: 8),
            _quick(HookIcons.share, s.trackShare, () => open(_Page.share)),
            const SizedBox(width: 8),
            _quick(
              Icons.bookmark_border_rounded,
              s.saveMoment,
              () => open(_Page.moments),
              tooltip: s.savedMoments,
              badge: moments.length,
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (album.isNotEmpty)
          _row(
            HookIcons.disc,
            s.trackAlbum,
            () => discover(SongList.album),
            value: album,
          ),
        _row(
          HookIcons.waveform,
          s.similarTracksPrefix,
          () => discover(SongList.related),
        ),
        _row(
          HookIcons.music,
          s.trackVersions,
          () => discover(SongList.versions),
        ),
        _divider(),
        _row(
          HookIcons.sync,
          s.switchSource,
          duration.inSeconds > 0 ? () => open(_Page.source) : null,
          value: providerName,
        ),
        _row(
          HookIcons.timer,
          s.sleepTimer,
          () => Navigator.pop(context, _Page.timer),
          value: timer.untilEnd
              ? s.sleepUntilTrackEnd
              : remaining == null
              ? null
              : momentTime(remaining.inSeconds),
        ),
        _row(HookIcons.info, s.trackDetails, () => open(_Page.info)),
        _divider(),
        _row(
          hidden ? HookIcons.refresh : HookIcons.thumbDown,
          hidden ? s.restoreSong : s.hideSong,
          () async {
            final ok = await storage.setSongHidden(key, !hidden);
            if (!mounted) return;
            if (ok) {
              ref.invalidate(hiddenSongsProvider);
              ref.invalidate(homeMixTracksProvider);
            } else {
              setState(() => failure = s.retry);
            }
          },
          arrow: false,
          selected: hidden,
        ),
        _row(
          HookIcons.warning,
          s.reportSong,
          () => open(_Page.report),
          subdued: true,
        ),
      ] else if (page == _Page.moments) ...[
        if (source != null && !moments.contains(seconds))
          _button(HookIcons.add, '${s.saveMoment} · $elapsed', () async {
            final saved = await storage.setSongMoment(momentKey, seconds, true);
            if (mounted) setState(() => failure = saved ? null : s.retry);
          }),
        if (source == null) _notice(s.loading),
        for (final second in moments)
          _row(
            HookIcons.play,
            momentTime(second),
            () async {
              Navigator.pop(context);
              await player.seek(Duration(seconds: second));
              if (player.currentTrack == song && !player.rawPlayer.playing) {
                unawaited(player.play());
              }
            },
            trailing: IconButton(
              tooltip: s.delete,
              icon: Icon(HookIcons.delete, color: muted, size: 19),
              onPressed: () async {
                final ok = await storage.setSongMoment(
                  momentKey,
                  second,
                  false,
                );
                if (mounted) setState(() => failure = ok ? null : s.retry);
              },
            ),
          ),
      ] else if (page == _Page.share) ...[
        _notice(message),
        if (seconds > 0)
          SwitchListTile.adaptive(
            activeThumbColor: accent,
            title: Text(from, style: TextStyle(color: ink)),
            value: timed,
            onChanged: (v) => setState(() => timed = v),
          ),
        _button(HookIcons.share, s.trackShare, () => share(message)),
      ] else if (page == _Page.report) ...[
        for (final reason in [s.wrongSong, s.poorAudio, s.cannotPlay])
          _row(
            issue == reason ? HookIcons.checkCircle : HookIcons.circle,
            reason,
            () => setState(() => issue = reason),
            selected: issue == reason,
            arrow: false,
          ),
        _divider(),
        if (!reuploadReported)
          _row(HookIcons.warning, s.reportReupload, markReupload, arrow: false)
        else ...[
          _notice(s.reuploadReportedNotice),
          if (findingOriginal)
            _row(
              HookIcons.search,
              s.reuploadFindingOriginal,
              null,
              arrow: false,
              trailing: _spinner(),
            )
          else if (!originalChecked)
            _row(
              HookIcons.search,
              s.reuploadFindOriginal,
              () => findOriginal(player.publicRecording ?? song),
              arrow: false,
            )
          else if (originals.isEmpty)
            _notice(s.reuploadNoOriginal)
          else
            for (final card in originals)
              _row(
                switch (card.source) {
                  TrackSource.youtubeMusic => HookIcons.youtube,
                  TrackSource.soundcloud => HookIcons.syncCloud,
                  TrackSource.spotify => HookIcons.disc,
                  _ => HookIcons.music,
                },
                s.reuploadSwitchOriginal,
                switching != null ? null : () => playOriginal(card),
                value: card.source.labelFor(s),
                trailing: switching == card.source ? _spinner() : null,
              ),
          _row(
            HookIcons.refresh,
            s.reuploadUndo,
            () => undoReupload(markedKey),
            arrow: false,
          ),
        ],
        if (issue != null) ...[
          _notice(report),
          _button(HookIcons.share, s.trackShare, () => share(report)),
        ],
      ] else if (page == _Page.source) ...[
        for (final item in {
          if (source != null) source,
          TrackSource.youtubeMusic,
          TrackSource.soundcloud,
        })
          _row(
            switch (item) {
              TrackSource.youtubeMusic => HookIcons.youtube,
              TrackSource.soundcloud => HookIcons.syncCloud,
              _ => HookIcons.music,
            },
            item.labelFor(s),
            switching != null || source == item ? null : () => change(item),
            selected: item == source,
            trailing: switching == item ? _spinner() : null,
          ),
      ] else if (page == _Page.info) ...[
        _detail(s.audioProvider, providerName),
        _detail(
          s.trackDuration,
          duration.inSeconds > 0 ? momentTime(duration.inSeconds) : '—',
        ),
        _detail(s.audioFormat, player.playbackFormat ?? '—'),
        _detail(
          s.audioBitrate,
          player.playbackBitrate == null
              ? '—'
              : '${player.playbackBitrate} kbps',
        ),
        if (album.isNotEmpty) _detail(s.artistAlbums, album),
      ] else if (page == _Page.songs)
        FutureBuilder<List<MediaTrack>>(
          future: results,
          builder: (_, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Padding(
                padding: const EdgeInsets.all(36),
                child: Center(child: _spinner()),
              );
            }
            final songs = snapshot.data ?? [];
            if (songs.isEmpty) {
              return ListView(
                shrinkWrap: true,
                children: [
                  _notice(
                    snapshot.hasError ? s.searchUnavailable : s.noMatches,
                  ),
                  _button(HookIcons.refresh, s.retry, () => discover(list!)),
                ],
              );
            }
            return ListView.builder(
              shrinkWrap: true,
              primary: false,
              padding: EdgeInsets.zero,
              itemCount: songs.length,
              itemBuilder: (_, i) => SpotifyTrackTile(
                track: songs[i],
                theme: widget.theme,
                showSource: list == SongList.versions,
                artistTappable: false,
                padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 3),
                onTap: () {
                  final queue = ref.read(queueProvider.notifier);
                  Navigator.pop(context);
                  unawaited(queue.playQueue(songs, startIndex: i));
                },
              ),
            );
          },
        ),
      if (failure != null) _notice(failure!),
    ];
    return PopScope(
      canPop: page == _Page.menu,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && page != _Page.menu) open(_Page.menu);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.9,
        ),
        child: Material(
          color: base,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.alphaBlend(widget.tint.withValues(alpha: 0.22), base),
                  base,
                ],
                stops: const [0, 0.48],
              ),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 8),
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: ink.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 6, 10, 16),
                    child: Row(
                      children: [
                        if (page != _Page.menu)
                          IconButton(
                            onPressed: () => open(_Page.menu),
                            tooltip: MaterialLocalizations.of(context)
                                .backButtonTooltip,
                            icon: Icon(Icons.arrow_back_rounded, color: ink),
                          ),
                        if (page == _Page.menu) ...[
                          TrackArtwork(
                            url: song.artworkUrl,
                            title: song.title,
                            artist: song.artist,
                            duration: song.duration,
                            size: 56,
                            borderRadius: BorderRadius.circular(13),
                            placeholderColor: fill,
                            iconColor: ink,
                          ),
                          const SizedBox(width: 14),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                page == _Page.menu ? song.artist : name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: muted, fontSize: 14),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.pop(context),
                          tooltip: s.close,
                          icon: Icon(HookIcons.close, size: 21, color: muted),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: page == _Page.songs
                          ? body.first
                          : ListView(
                              key: ValueKey(page),
                              padding: EdgeInsets.zero,
                              primary: false,
                              shrinkWrap: true,
                              children: body,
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

  Widget _quick(
    IconData icon,
    String label,
    VoidCallback run, {
    String? tooltip,
    int badge = 0,
  }) => Expanded(
    child: Semantics(
      button: true,
      tooltip: tooltip,
      child: Material(
        color: ink.withValues(alpha: 0.075),
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: run,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 3),
            child: Column(
              children: [
                Badge.count(
                  count: badge,
                  isLabelVisible: badge > 0,
                  backgroundColor: accent,
                  textColor: widget.theme.colors.background,
                  child: Icon(icon, size: 23, color: accent),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _row(
    IconData icon,
    String label,
    VoidCallback? run, {
    String? value,
    bool selected = false,
    bool arrow = true,
    bool subdued = false,
    Widget? trailing,
  }) {
    final color = selected
        ? accent
        : subdued || run == null
        ? muted
        : ink;
    final stacked =
        MediaQuery.textScalerOf(context).scale(15) > 18 ||
        MediaQuery.sizeOf(context).width < 370;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: run,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 53),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Icon(icon, size: 21, color: selected ? accent : muted),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          color: color,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (value != null && stacked)
                        Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: muted),
                        ),
                    ],
                  ),
                ),
                if (value != null && !stacked)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 105),
                    child: Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ),
                if (trailing != null)
                  trailing
                else if (arrow) ...[
                  const SizedBox(width: 6),
                  Icon(
                    selected ? HookIcons.check : Icons.chevron_right_rounded,
                    size: 19,
                    color: selected ? accent : muted.withValues(alpha: 0.65),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _spinner() => SizedBox.square(
    dimension: 20,
    child: CircularProgressIndicator(strokeWidth: 2, color: accent),
  );

  Widget _divider() =>
      Divider(height: 17, color: ink.withValues(alpha: 0.095), indent: 44);

  Widget _button(IconData icon, String label, VoidCallback run) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(50),
        backgroundColor: accent,
        foregroundColor:
            ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
            ? Colors.white
            : Colors.black,
      ),
      onPressed: run,
      icon: Icon(icon, size: 20),
      label: Text(label),
    ),
  );

  Widget _notice(String text) => Container(
    padding: const EdgeInsets.all(16),
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(16),
    ),
    child: SelectableText(text, style: TextStyle(color: ink, height: 1.5)),
  );

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: muted)),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(color: ink, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
