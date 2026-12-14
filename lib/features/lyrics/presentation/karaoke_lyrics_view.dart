import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../extractor/models/media_track.dart';
import '../../settings/presentation/settings_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/lyrics_client.dart';
import '../domain/lyric_line.dart';
import '../domain/lyrics_display_mode.dart';
import '../domain/lyrics_timeline.dart';
import 'lyric_quote_sheet.dart';
import 'lyrics_chrome.dart';
import 'lyrics_preferences_provider.dart';
import 'lyrics_source_sheet.dart';
import 'lyrics_translation_panel.dart';

const _easeOut = Cubic(0.22, 1, 0.36, 1);

String? _localizedSongPart(String? raw, AppLocalizations strings) {
  if (raw == null || raw.trim().isEmpty) return null;
  final key = raw.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');
  return switch (key) {
    'intro' => strings.songPartIntro,
    'verse' => strings.songPartVerse,
    'prechorus' => strings.songPartPreChorus,
    'chorus' => strings.songPartChorus,
    'bridge' => strings.songPartBridge,
    'outro' => strings.songPartOutro,
    'solo' || 'instrumental' => strings.songPartSolo,
    _ => raw.trim(),
  };
}

String _precisionCaption(LyricsResult result, AppLocalizations strings) {
  final base = lyricsPrecisionLabel(result, strings);
  final source = result.sourceName;
  if (source == null || source.isEmpty) return base;
  return '$base · $source';
}

class KaraokeLyricsView extends ConsumerStatefulWidget {
  final HookTheme theme;

  const KaraokeLyricsView({super.key, required this.theme});

  @override
  ConsumerState<KaraokeLyricsView> createState() => _KaraokeLyricsViewState();
}

class _KaraokeLyricsViewState extends ConsumerState<KaraokeLyricsView>
    with TickerProviderStateMixin {
  final ScrollController _scrollController = ScrollController();

  /// Playback position, refreshed every frame. just_audio extrapolates its
  /// position between platform updates, so the sweep moves smoothly instead
  /// of in 200 ms steps. When paused/buffering, the clock locks immediately.
  final ValueNotifier<Duration> _clock = ValueNotifier(Duration.zero);
  late final Ticker _ticker;
  AnimationController? _autoScrollController;
  Animation<double>? _autoScrollAnim;

  List<LyricLine>? _source;
  List<LyricsTimelineItem> _items = const [];
  List<GlobalKey> _keys = const [];
  int _active = -1;
  double _syncOffsetSeconds = 0.0;
  String? _offsetTrackKey;
  String? _offsetTrackId;
  String? _offsetFallbackKey;
  bool _showOffsetControls = false;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isUserScrolling = false;

  /// YouTube reuploads often carry an intro the canonical lyric timings do
  /// not know about. Once the player reports its real duration, the view
  /// shifts the lyrics by the difference — unless the listener has already
  /// tuned this track by hand.
  bool _autoOffsetApplied = false;
  LyricsResult? _lastResult;

  DateTime _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _resumeTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _autoScrollController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 460),
    )..addListener(_onAutoScrollTick);
  }

  void _onAutoScrollTick() {
    final anim = _autoScrollAnim;
    if (anim == null || !mounted || !_scrollController.hasClients) return;
    if (_isUserScrolling) {
      _autoScrollController?.stop();
      return;
    }
    final pos = _scrollController.position;
    _scrollController.jumpTo(
      anim.value.clamp(pos.minScrollExtent, pos.maxScrollExtent),
    );
  }

  void _syncTickerState() {
    final shouldRun =
        mounted &&
        _isPlaying &&
        !_isBuffering &&
        _items.isNotEmpty &&
        TickerMode.valuesOf(context).enabled;
    if (shouldRun && !_ticker.isActive) {
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _syncClock([Duration? overrideRaw]) {
    if (_items.isEmpty) return;
    final raw = overrideRaw ?? _rawPosition();
    final pos = raw + Duration(milliseconds: (_syncOffsetSeconds * 1000).round());
    if (_clock.value != pos) {
      _clock.value = pos;
    }
    final index = _indexAt(pos);
    if (index != _active) {
      setState(() => _active = index);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_active));
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _autoScrollController?.dispose();
    _resumeTimer?.cancel();
    _clock.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Duration _rawPosition() =>
      ref.read(audioPlayerServiceProvider).rawPlayer.position;

  Duration _position() {
    return _rawPosition() +
        Duration(milliseconds: (_syncOffsetSeconds * 1000).round());
  }

  void _onTick(Duration _) {
    _syncClock();
  }

  /// Index of the item playing at [pos]; -1 before the first one and
  /// `_items.length` after the last one ends. When lines overlap (e.g. duets),
  /// picks the lead item with the largest `start <= pos`.
  int _indexAt(Duration pos) {
    if (_items.isEmpty || pos < _items.first.start) return -1;
    var bestLead = -1;
    var bestLeadStart = const Duration(microseconds: -1);
    var bestOther = -1;
    var bestOtherStart = const Duration(microseconds: -1);

    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      if (item.start > pos) break;
      if (pos >= item.end) continue;
      if (item.line?.isBacking != true) {
        if (item.start >= bestLeadStart) {
          bestLeadStart = item.start;
          bestLead = i;
        }
      } else if (item.start >= bestOtherStart) {
        bestOtherStart = item.start;
        bestOther = i;
      }
    }
    if (bestLead >= 0) return bestLead;
    if (bestOther >= 0) return bestOther;

    var lo = 0;
    var hi = _items.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (_items[mid].start <= pos) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo == _items.length - 1 ? _items.length : lo;
  }

  void _setLines(List<LyricLine> lines) {
    _source = lines;
    _items = buildLyricsTimeline(lines);
    _keys = List.generate(_items.length, (_) => GlobalKey());
    _clock.value = _position();
    _active = _indexAt(_clock.value);
    _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _isUserScrolling = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_active < 0 && _scrollController.hasClients) {
        _scrollController.jumpTo(0);
      } else {
        _scrollTo(_active, animate: false);
      }
    });
  }

  void _scrollTo(int index, {bool animate = true}) {
    if (!mounted || index < 0 || index >= _items.length) return;
    if (DateTime.now().isBefore(_userScrollUntil)) return;

    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final itemContext = _keys[index].currentContext;
    if (itemContext != null && _scrollController.hasClients) {
      final renderObject = itemContext.findRenderObject();
      final viewport = RenderAbstractViewport.maybeOf(renderObject);
      if (renderObject != null && viewport != null) {
        final offsetToReveal = viewport.getOffsetToReveal(
          renderObject,
          0.32,
        );
        final pos = _scrollController.position;
        final target = offsetToReveal.offset.clamp(
          pos.minScrollExtent,
          pos.maxScrollExtent,
        );
        if (!animate || reduceMotion) {
          _autoScrollController?.stop();
          _scrollController.jumpTo(target);
          return;
        }
        final current = _scrollController.offset;
        if ((target - current).abs() < 2.0) return;
        final ctrl = _autoScrollController;
        if (ctrl == null) {
          _scrollController.jumpTo(target);
          return;
        }
        ctrl.stop();
        _autoScrollAnim = Tween<double>(
          begin: current,
          end: target,
        ).animate(CurvedAnimation(parent: ctrl, curve: _easeOut));
        ctrl.forward(from: 0);
        return;
      }
      Scrollable.ensureVisible(
        itemContext,
        alignment: 0.32,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 460),
        curve: _easeOut,
      );
      return;
    }
    if (!_scrollController.hasClients) return;

    // The item is not laid out yet (a seek far ahead): jump near it, then
    // align precisely once it is built.
    final position = _scrollController.position;
    final estimate = (index * 72.0).clamp(0.0, position.maxScrollExtent);
    _scrollController.jumpTo(estimate);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = mounted && index < _keys.length
          ? _keys[index].currentContext
          : null;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.32,
          duration: Duration.zero,
        );
      }
    });
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _autoScrollController?.stop();
      if (!_isUserScrolling) {
        setState(() => _isUserScrolling = true);
      }
      _userScrollUntil = DateTime.now().add(const Duration(seconds: 4));
      _resumeTimer?.cancel();
      _resumeTimer = Timer(const Duration(milliseconds: 4100), () {
        if (!mounted) return;
        setState(() => _isUserScrolling = false);
        _scrollTo(_active);
      });
    }
    return false;
  }

  void _returnToCurrentLine() {
    HookHaptics.tap();
    _resumeTimer?.cancel();
    _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
    setState(() => _isUserScrolling = false);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollTo(_active));
  }

  void _seekTo(LyricLine line) {
    HookHaptics.tap();
    final offset = Duration(milliseconds: (_syncOffsetSeconds * 1000).round());
    final target = line.startTime - offset;
    final clamped = target < Duration.zero ? Duration.zero : target;
    ref.read(audioPlayerServiceProvider).seek(clamped);
    _resumeTimer?.cancel();
    _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
    if (_isUserScrolling) {
      setState(() => _isUserScrolling = false);
    }
    _syncClock(clamped);
  }

  void _syncLineToNow(LyricLine line) {
    HookHaptics.impact();
    final newOffset =
        (line.startTime - _rawPosition()).inMilliseconds / 1000.0;
    _setOffset(newOffset);
    _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
    if (_isUserScrolling) {
      setState(() => _isUserScrolling = false);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _clock.value = _position();
      final idx = _indexAt(_clock.value);
      if (idx != _active) {
        setState(() => _active = idx);
      }
      _scrollTo(_active);
    });
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).lyricsSyncedHere),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showLineActions(LyricLine line) {
    HookHaptics.impact();
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final track = ref.read(currentTrackProvider);

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.surface,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.78,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.background.withValues(alpha: 0.45),
                    borderRadius: HookRadius.mdAll,
                    border: Border.all(
                      color: colors.border.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '«${line.text}»',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          height: 1.35,
                        ),
                      ),
                      if (track != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          '${track.artist} — ${track.title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: HookType.label,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: Icon(HookIcons.copy, color: colors.textPrimary),
                  title: Text(strings.lyricsCopyLine),
                  shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: line.text));
                    if (sheetCtx.mounted) Navigator.of(sheetCtx).pop();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(strings.lyricsCopied),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
                ListTile(
                  leading: Icon(HookIcons.share, color: colors.textPrimary),
                  title: Text(strings.lyricsShareQuote),
                  shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
                  onTap: () async {
                    Navigator.of(sheetCtx).pop();
                    final quote = track == null
                        ? '«${line.text}»'
                        : '«${line.text}»\n— ${track.artist}, ${track.title}';
                    await SharePlus.instance.share(
                      ShareParams(text: quote, subject: track?.title),
                    );
                  },
                ),
                if ((_source?.isNotEmpty ?? false) && !line.isBacking)
                  ListTile(
                    leading: Icon(HookIcons.palette, color: colors.accent),
                    title: Text(strings.lyricsShareCard),
                    shape: RoundedRectangleBorder(
                      borderRadius: HookRadius.smAll,
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      final sourceLines = _source!;
                      var idx = sourceLines.indexOf(line);
                      if (idx < 0) {
                        idx = sourceLines.indexWhere(
                          (item) =>
                              item.startTime == line.startTime &&
                              item.text == line.text,
                        );
                      }
                      if (idx < 0) idx = 0;
                      showLyricQuoteCardSheet(
                        context: context,
                        theme: widget.theme,
                        track: track,
                        lines: sourceLines,
                        initialIndex: idx,
                      );
                    },
                  ),
                ListTile(
                  leading: Icon(HookIcons.play, color: colors.accent),
                  title: Text(strings.lyricsSeekToLine),
                  shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _seekTo(line);
                  },
                ),
                ListTile(
                  leading: Icon(HookIcons.mixer, color: colors.primary),
                  title: Text(strings.lyricsSyncToHere),
                  shape: RoundedRectangleBorder(borderRadius: HookRadius.smAll),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _syncLineToNow(line);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lyricsAsync = ref.watch(trackLyricsProvider);
    final mode = ref.watch(lyricsDisplayModeProvider);
    _isPlaying = ref.watch(isPlayingProvider);
    _isBuffering = ref.watch(isTrackLoadingProvider);
    ref.listen<bool>(isPlayingProvider, (prev, next) {
      if (prev == true && !next && _items.isNotEmpty) {
        _syncClock(_rawPosition());
      }
    });
    ref.listen<bool>(isTrackLoadingProvider, (prev, next) {
      if (prev == false && next && _items.isNotEmpty) {
        _syncClock(_rawPosition());
      }
    });
    ref.listen<AsyncValue<Duration>>(positionStreamProvider, (_, next) {
      final pos = next.valueOrNull;
      if (pos != null) {
        _syncClock(
          _isPlaying && !_isBuffering && _ticker.isActive ? null : pos,
        );
      }
    });
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final track = ref.watch(currentTrackProvider);
    final resolvedDuration = ref.watch(resolvedTrackDurationProvider);
    final trackId = track == null ? null : lyricsTrackIdOf(track);
    final defaultSource = ref.watch(lyricsDefaultSourceProvider);
    final activeSource = trackId == null
        ? defaultSource
        : (ref.watch(trackLyricsSourcesProvider.select((m) => m[trackId])) ??
              defaultSource);
    final legacyKey = lyricsOffsetKeyOf(track);
    final offsetKey = lyricsOffsetKeyOf(
      track,
      resolvedDuration: resolvedDuration,
    );
    if (_offsetTrackId != trackId) {
      _offsetTrackId = trackId;
      _offsetTrackKey = offsetKey;
      _offsetFallbackKey = legacyKey;
      _syncOffsetSeconds = ref
          .read(lyricsOffsetsProvider.notifier)
          .offsetFor(offsetKey, fallbackKey: legacyKey);
      _showOffsetControls = false;
      _autoOffsetApplied = false;
      _lastResult = null;
      _source = null;
      _items = const [];
      _keys = const [];
      _active = -1;
      _isUserScrolling = false;
    } else if (_offsetTrackKey != offsetKey) {
      _offsetTrackKey = offsetKey;
      _offsetFallbackKey = legacyKey;
      _syncOffsetSeconds = ref
          .read(lyricsOffsetsProvider.notifier)
          .offsetFor(offsetKey, fallbackKey: legacyKey);
      _autoOffsetApplied = false;
    } else if (offsetKey != null) {
      _syncOffsetSeconds = ref.watch(
        lyricsOffsetsProvider.select(
          (offsets) =>
              offsets[offsetKey] ??
              (legacyKey != null ? offsets[legacyKey] : null) ??
              0.0,
        ),
      );
    }

    return lyricsAsync.when(
      loading: () =>
          Center(child: CircularProgressIndicator(color: colors.primary)),
      error: (_, __) => _buildMessage(
        colors,
        HookIcons.block,
        strings.lyricsNotFound,
        track: track,
        resolvedDuration: resolvedDuration,
        activeSource: activeSource,
      ),
      data: (LyricsResult? result) {
        if (result == null || result.isEmpty) {
          return _buildMessage(
            colors,
            HookIcons.mic,
            strings.karaokeUnavailable,
            track: track,
            resolvedDuration: resolvedDuration,
            activeSource: activeSource,
          );
        }

        if (!identical(result, _lastResult)) {
          _lastResult = result;
          _autoOffsetApplied = false;
        }
        if (result.isRealSync && !identical(result.lines, _source)) {
          _setLines(result.lines);
        }
        _syncTickerState();
        _maybeApplyIntroOffset(
          result,
          resolvedDuration ?? ref.watch(durationStreamProvider).valueOrNull,
        );
        return LyricsTranslationPanel(
          key: ValueKey((
            offsetKey,
            result,
            Localizations.localeOf(context).languageCode,
          )),
          lyrics: result,
          theme: widget.theme,
          caption: _precisionCaption(result, strings),
          onSelectSource: track == null
              ? null
              : () => _openSourcePicker(track, resolvedDuration),
          builder: (translations) => result.isRealSync
              ? _buildSynced(result, colors, mode, translations)
              : _buildStatic(result, colors, translations),
        );
      },
    );
  }

  void _openSourcePicker(MediaTrack track, Duration? resolvedDuration) {
    final defaultSource = ref.read(lyricsDefaultSourceProvider);
    final trackId = lyricsTrackIdOf(track);
    final current =
        ref.read(trackLyricsSourcesProvider)[trackId] ?? defaultSource;
    showLyricsSourceSheet(
      context: context,
      theme: widget.theme,
      current: current,
      track: track,
      queryDuration: effectiveLyricsDuration(track, resolvedDuration),
      onSelect: (chosen) => ref
          .read(trackLyricsSourcesProvider.notifier)
          .selectForTrack(trackId, chosen, defaultSource: defaultSource),
    );
  }

  Future<void> _importCustomLyrics() async {
    final track = ref.read(currentTrackProvider);
    if (track == null) return;
    final strings = AppLocalizations.of(context);
    final defaultSource = ref.read(lyricsDefaultSourceProvider);
    final trackId = lyricsTrackIdOf(track);
    final activeSource =
        ref.read(trackLyricsSourcesProvider)[trackId] ?? defaultSource;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['lrc', 'ttml', 'xml', 'txt'],
      );
      if (files.isEmpty) return;
      final bytes = await files.single.readAsBytes();
      if (bytes.lengthInBytes > 2 * 1024 * 1024) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.lyricsImportFailed)),
          );
        }
        return;
      }
      final raw = utf8.decode(bytes, allowMalformed: true);
      final parsed = LyricsClient.parseCustomLyrics(
        raw,
        duration: track.duration,
      );
      if (parsed == null || parsed.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(strings.lyricsImportFailed)),
          );
        }
        return;
      }
      await ref
          .read(lyricsClientProvider)
          .saveCustomLyrics(
            trackName: track.title,
            artistName: track.artist,
            duration: effectiveLyricsDuration(
              track,
              ref.read(resolvedTrackDurationProvider),
            ),
            trackKey: trackId,
            source: activeSource,
            result: parsed,
          );
      ref.invalidate(trackLyricsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(strings.lyricsImported),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.lyricsImportFailed)),
        );
      }
    }
  }

  Widget _buildMessage(
    HookColors colors,
    IconData icon,
    String text, {
    MediaTrack? track,
    Duration? resolvedDuration,
    LyricsSourcePreference activeSource = LyricsSourcePreference.auto,
  }) {
    final strings = AppLocalizations.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 48,
              color: colors.textSecondary.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.body,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (track != null) ...[
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    key: const ValueKey('lyrics-empty-source-selector'),
                    onPressed: () => _openSourcePicker(track, resolvedDuration),
                    icon: Icon(
                      HookIcons.lyrics,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                    label: Text(
                      activeSource == LyricsSourcePreference.auto
                          ? strings.lyricsSourceChangeButton
                          : '${strings.lyricsSourceChangeButton} (${lyricsSourceLabel(activeSource, strings)})',
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _importCustomLyrics,
                    icon: Icon(
                      HookIcons.importFile,
                      size: 18,
                      color: colors.textPrimary,
                    ),
                    label: Text(
                      strings.lyricsImportFile,
                      style: TextStyle(color: colors.textPrimary),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _edgeFade({required Widget child}) {
    return ShaderMask(
      shaderCallback: (rect) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.transparent,
          Colors.white,
          Colors.white,
          Colors.transparent,
        ],
        stops: [0.0, 0.1, 0.86, 1.0],
      ).createShader(rect),
      blendMode: BlendMode.dstIn,
      child: child,
    );
  }

  Widget _buildStatic(
    LyricsResult result,
    HookColors colors,
    Map<String, String> translations,
  ) {
    final lines = result.lines.isNotEmpty
        ? result.lines.map((line) => line.text).toList()
        : (result.plainLyrics ?? '').split('\n');
    return _edgeFade(
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(28, 24, 28, 48),
        itemCount: lines.length,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  lines[index],
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: colors.textPrimary.withValues(alpha: 0.82),
                  ),
                ),
                if (translations[lines[index]] case final String translation)
                  _TranslationText(
                    text: translation,
                    color: colors.textSecondary,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildSynced(
    LyricsResult result,
    HookColors colors,
    LyricsDisplayMode mode,
    Map<String, String> translations,
  ) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final strings = AppLocalizations.of(context);
    final showPerformers = ref.watch(lyricsShowPerformersProvider);
    final showSections = ref.watch(lyricsShowSectionsProvider);
    final isActivelyPlaying = _isPlaying && !_isBuffering;
    final hasWriters = result.songWriters.isNotEmpty;
    final leadLines = result.lines.where((l) => !l.isBacking);
    final hasMultipleVoices =
        leadLines.map((l) => l.placement).toSet().length > 1 ||
        leadLines
                .map((l) => l.singer?.trim())
                .whereType<String>()
                .where((s) => s.isNotEmpty)
                .toSet()
                .length >
            1 ||
        leadLines
                .map((l) => l.performer?.trim())
                .whereType<String>()
                .where((s) => s.isNotEmpty)
                .toSet()
                .length >
            1;
    final sections = <({String label, LyricLine line})>[
      if (showSections)
        for (final item in _items)
          if (!item.isInterlude && item.showSectionHeader)
            if (_localizedSongPart(item.line!.songPart, strings)
                case final String label)
              (label: label, line: item.line!),
    ];

    final listBody = Stack(
      children: [
        if (mode == LyricsDisplayMode.focus)
          _buildFocus(
            colors,
            reduceMotion,
            translations,
            isActivelyPlaying,
            hasMultipleVoices: hasMultipleVoices,
            showPerformers: showPerformers,
            showSections: showSections,
          )
        else
          MediaQuery.withClampedTextScaling(
            minScaleFactor: 0.9,
            maxScaleFactor: 1.12,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final h = constraints.maxHeight;
                return NotificationListener<ScrollNotification>(
                  onNotification: _onScrollNotification,
                  child: _edgeFade(
                    child: ListView.builder(
                      controller: _scrollController,
                      padding: EdgeInsets.fromLTRB(20, h * 0.28, 20, h * 0.62),
                      itemCount: _items.length + (hasWriters ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index >= _items.length) {
                          return _LyricsCreditsFooter(
                            writers: result.songWriters,
                            colors: colors,
                          );
                        }
                        final item = _items[index];
                        final isActive = index == _active;
                        if (item.isInterlude) {
                          return KeyedSubtree(
                            key: _keys[index],
                            child: _BreakDots(
                              item: item,
                              active: isActive,
                              clock: _clock,
                              color: colors.textPrimary,
                              mutedColor: colors.textSecondary,
                              reduceMotion: reduceMotion,
                              isPlaying: isActivelyPlaying,
                              showPerformers: showPerformers,
                              showSections: showSections,
                            ),
                          );
                        }
                        final distance = _active < 0
                            ? index + 1
                            : (index - _active).abs();
                        final sectionLabel = showSections &&
                                item.showSectionHeader
                            ? _localizedSongPart(item.line!.songPart, strings)
                            : null;
                        final performerLabel = showPerformers &&
                                (item.showPerformerHeader ||
                                    item.showSectionHeader)
                            ? item.line!.performer?.trim()
                            : null;
                        final hasHeader =
                            sectionLabel != null ||
                            (performerLabel != null &&
                                performerLabel.isNotEmpty);
                        return KeyedSubtree(
                          key: _keys[index],
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (hasHeader)
                                _SectionHeader(
                                  label: sectionLabel,
                                  performer: performerLabel,
                                  placement: item.line!.placement,
                                  colors: colors,
                                  dimmed: distance > 0 && !_isUserScrolling,
                                ),
                              VocalLyricGroup(
                                line: item.line!,
                                distance: distance,
                                clock: _clock,
                                colors: colors,
                                reduceMotion: reduceMotion,
                                wordSweep: mode == LyricsDisplayMode.karaoke,
                                isPlaying: isActivelyPlaying,
                                forceSharp: _isUserScrolling,
                                hasMultipleVoices: hasMultipleVoices,
                                onSeek: _seekTo,
                                onLongPress: _showLineActions,
                                translations: translations,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          ),
        if (_isUserScrolling && mode != LyricsDisplayMode.focus)
          Positioned(
            bottom: 14,
            left: 16,
            child: LyricsChrome(
              key: const ValueKey('lyrics-return-chrome'),
              hidden: LyricsControlsScope.hiddenOf(context),
              slideUp: false,
              child: FilledButton.tonalIcon(
                onPressed: _returnToCurrentLine,
                style: FilledButton.styleFrom(
                  backgroundColor: colors.surface.withValues(alpha: 0.92),
                  foregroundColor: colors.textPrimary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
                icon: Icon(HookIcons.lyrics, size: 16, color: colors.accent),
                label: Text(
                  strings.returnToCurrentLine,
                  style: const TextStyle(
                    fontSize: HookType.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        if (_source?.isNotEmpty ?? false)
          Positioned(
            bottom: 12,
            left: 16,
            right: 16,
            child: LyricsChrome(
              key: const ValueKey('lyrics-sync-chrome'),
              hidden: LyricsControlsScope.hiddenOf(context),
              slideUp: false,
              child: Align(
                alignment: _showOffsetControls
                    ? Alignment.center
                    : Alignment.centerRight,
                child: _showOffsetControls
                    ? _buildOffsetBar(colors)
                    : IconButton(
                        tooltip: strings.adjustLyricsSync,
                        style: IconButton.styleFrom(
                          backgroundColor: colors.surface.withValues(
                            alpha: 0.88,
                          ),
                          foregroundColor: colors.textSecondary,
                          side: BorderSide(
                            color: colors.border.withValues(alpha: 0.45),
                          ),
                        ),
                        icon: const Icon(HookIcons.settings),
                        onPressed: () {
                          setState(() => _showOffsetControls = true);
                        },
                      ),
              ),
            ),
          ),
      ],
    );

    if (sections.length < 2) return listBody;

    return Column(
      children: [
        LyricsChrome(
          key: const ValueKey('lyrics-sections-chrome'),
          hidden: LyricsControlsScope.hiddenOf(context),
          slideUp: true,
          child: SizedBox(
            height: 36,
            child: ValueListenableBuilder<Duration>(
              valueListenable: _clock,
              builder: (context, pos, _) {
                var activeSection = 0;
                for (var i = 0; i < sections.length; i++) {
                  if (pos >= sections[i].line.startTime) {
                    activeSection = i;
                  }
                }
                return ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  itemCount: sections.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 6),
                  itemBuilder: (context, i) {
                    final selected = i == activeSection;
                    return ActionChip(
                      label: Text(
                        sections[i].label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: selected
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                      ),
                      backgroundColor: selected
                          ? colors.textPrimary.withValues(alpha: 0.14)
                          : colors.surface.withValues(alpha: 0.45),
                      side: BorderSide(
                        color: selected
                            ? colors.textPrimary.withValues(alpha: 0.35)
                            : colors.border.withValues(alpha: 0.25),
                        width: 0.7,
                      ),
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _seekTo(sections[i].line),
                    );
                  },
                );
              },
            ),
          ),
        ),
        Expanded(child: listBody),
      ],
    );
  }

  Widget _buildFocus(
    HookColors colors,
    bool reduceMotion,
    Map<String, String> translations,
    bool isActivelyPlaying, {
    bool hasMultipleVoices = false,
    bool showPerformers = true,
    bool showSections = true,
  }) {
    final strings = AppLocalizations.of(context);
    final current = _active >= 0 && _active < _items.length
        ? _items[_active]
        : null;
    final currentLine = current?.line;
    final position = _clock.value;
    final overlapping = _items
        .where(
          (item) =>
              item.line != null &&
              position >= item.start &&
              position < item.end,
        )
        .toList();

    LyricLine? prev;
    for (var i = math.min(_active - 1, _items.length - 1); i >= 0; i--) {
      if (_items[i].line != null) {
        prev = _items[i].line;
        break;
      }
    }

    LyricLine? next;
    for (var i = math.max(0, _active + 1); i < _items.length; i++) {
      if (_items[i].line != null) {
        next = _items[i].line;
        break;
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 44, 28, 84),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (prev != null) ...[
                  Text(
                    prev.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary.withValues(alpha: 0.36),
                      fontSize: 17,
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
                AnimatedSwitcher(
                  duration: reduceMotion
                      ? Duration.zero
                      : const Duration(milliseconds: 340),
                  switchInCurve: _easeOut,
                  switchOutCurve: _easeOut,
                  child: Align(
                    key: ValueKey('focus:$_active'),
                    alignment: Alignment.centerLeft,
                    child: currentLine != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if ((showSections &&
                                      _localizedSongPart(
                                            currentLine.songPart,
                                            strings,
                                          ) !=
                                          null) ||
                                  (showPerformers &&
                                      (currentLine.performer
                                              ?.trim()
                                              .isNotEmpty ??
                                          false)))
                                _SectionHeader(
                                  label: showSections
                                      ? _localizedSongPart(
                                          currentLine.songPart,
                                          strings,
                                        )
                                      : null,
                                  performer: showPerformers
                                      ? currentLine.performer?.trim()
                                      : null,
                                  placement: currentLine.placement,
                                  colors: colors,
                                  dimmed: false,
                                ),
                              for (final item
                                  in overlapping.isEmpty
                                      ? [current!]
                                      : overlapping)
                                VocalLyricGroup(
                                  line: item.line!,
                                  distance: 0,
                                  clock: _clock,
                                  colors: colors,
                                  reduceMotion: reduceMotion,
                                  isPlaying: isActivelyPlaying,
                                  forceSharp: true,
                                  hasMultipleVoices: hasMultipleVoices,
                                  onSeek: _seekTo,
                                  onLongPress: _showLineActions,
                                  translations: translations,
                                ),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (current?.isInterlude == true)
                                _BreakDots(
                                  item: current!,
                                  active: true,
                                  clock: _clock,
                                  color: colors.textPrimary,
                                  mutedColor: colors.textSecondary,
                                  reduceMotion: reduceMotion,
                                  isPlaying: isActivelyPlaying,
                                ),
                              Text(
                                _active < 0
                                    ? strings.startsSoon
                                    : strings.musicContinues,
                                style: TextStyle(
                                  color: colors.textSecondary.withValues(
                                    alpha: 0.85,
                                  ),
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
                if (next != null) ...[
                  const SizedBox(height: 28),
                  Text(
                    next.text,
                    style: TextStyle(
                      color: colors.textSecondary.withValues(alpha: 0.58),
                      fontSize: 18,
                      fontWeight: FontWeight.w500,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOffsetBar(HookColors colors) {
    final strings = AppLocalizations.of(context);
    final offset =
        '${_syncOffsetSeconds > 0 ? '+' : ''}${_syncOffsetSeconds.toStringAsFixed(1)}';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: colors.border.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: () => _shiftOffset(-0.5),
            style: TextButton.styleFrom(
              minimumSize: const Size(40, 36),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              foregroundColor: colors.textSecondary,
            ),
            child: const Text('-0.5', style: TextStyle(fontSize: 12)),
          ),
          IconButton(
            tooltip: strings.decreaseLyricsOffset,
            onPressed: () => _shiftOffset(-0.1),
            icon: Icon(HookIcons.remove, color: colors.textPrimary),
          ),
          TextButton(
            onPressed: () => _setOffset(0),
            child: Text(
              strings.lyricsOffset(offset),
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.label,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            tooltip: strings.increaseLyricsOffset,
            onPressed: () => _shiftOffset(0.1),
            icon: Icon(HookIcons.add, color: colors.textPrimary),
          ),
          TextButton(
            onPressed: () => _shiftOffset(0.5),
            style: TextButton.styleFrom(
              minimumSize: const Size(40, 36),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              foregroundColor: colors.textSecondary,
            ),
            child: const Text('+0.5', style: TextStyle(fontSize: 12)),
          ),
          IconButton(
            tooltip: strings.lyricsImportFile,
            onPressed: _importCustomLyrics,
            icon: Icon(
              HookIcons.importFile,
              color: colors.textSecondary,
              size: 18,
            ),
          ),
          IconButton(
            tooltip: strings.hideSetting,
            onPressed: () => setState(() => _showOffsetControls = false),
            icon: Icon(
              HookIcons.close,
              color: colors.textSecondary,
              size: 18,
            ),
          ),
        ],
      ),
    );
  }

  /// Shifts the lyrics later when the playing version is longer than the
  /// record the timings were matched against (an uploader's intro). Runs at
  /// most once per track and never overrides a saved manual tuning.
  void _maybeApplyIntroOffset(LyricsResult result, Duration? playing) {
    if (!ref.watch(lyricsAutoIntroOffsetProvider)) return;
    if (_autoOffsetApplied || _offsetTrackKey == null) return;
    final auto = LyricsResult.autoIntroOffsetSeconds(
      isRealSync: result.isRealSync,
      sourceDurationMs: result.sourceDurationMs,
      playingDuration: playing,
      firstLineStart: result.lines.isEmpty
          ? null
          : result.lines.first.startTime,
    );
    final key = _offsetTrackKey!;
    final fallbackKey = _offsetFallbackKey;
    final notifier = ref.read(lyricsOffsetsProvider.notifier);
    if (auto == null) {
      if (playing != null &&
          playing > Duration.zero &&
          _syncOffsetSeconds != 0.0 &&
          !notifier.hasManualOverride(key, fallbackKey: fallbackKey)) {
        _autoOffsetApplied = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          notifier.setEphemeralAutoOffset(key, 0.0, fallbackKey: fallbackKey);
          if (_syncOffsetSeconds != 0.0) {
            setState(() => _syncOffsetSeconds = 0.0);
            _syncClock();
          }
        });
      }
      return;
    }
    _autoOffsetApplied = true;
    if (notifier.hasManualOverride(key, fallbackKey: fallbackKey)) {
      return; // The listener already tuned this track; their word is final.
    }
    // Called from build: apply after the frame settles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      notifier.setEphemeralAutoOffset(key, auto, fallbackKey: fallbackKey);
      if (_syncOffsetSeconds != auto) {
        setState(() => _syncOffsetSeconds = auto);
        _syncClock();
      }
    });
  }

  void _shiftOffset(double delta) => _setOffset(_syncOffsetSeconds + delta);

  void _setOffset(double value) {
    final normalized = double.parse(
      value.clamp(-95.0, 95.0).toStringAsFixed(1),
    );
    _autoOffsetApplied = true;
    setState(() {
      _syncOffsetSeconds = normalized;
    });
    _syncClock();
    final key = _offsetTrackKey;
    if (key == null) return;
    unawaited(
      ref
          .read(lyricsOffsetsProvider.notifier)
          .saveOffset(key, normalized, fallbackKey: _offsetFallbackKey)
          .catchError((Object error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    AppLocalizations.of(context).lyricsOffsetSaveFailed,
                  ),
                ),
              );
            }
          }),
    );
  }
}

const _lineStyle = TextStyle(
  fontSize: 27,
  fontWeight: FontWeight.w700,
  height: 1.22,
  letterSpacing: -0.45,
);

class _SectionHeader extends StatelessWidget {
  final String? label;
  final String? performer;
  final LyricPlacement placement;
  final HookColors colors;
  final bool dimmed;

  const _SectionHeader({
    this.label,
    this.performer,
    required this.placement,
    required this.colors,
    required this.dimmed,
  });

  @override
  Widget build(BuildContext context) {
    final cleanLabel = label?.trim();
    final cleanPerformer = performer?.trim();
    final hasLabel = cleanLabel != null && cleanLabel.isNotEmpty;
    final hasPerformer = cleanPerformer != null && cleanPerformer.isNotEmpty;
    if (!hasLabel && !hasPerformer) return const SizedBox.shrink();

    final textAlpha = dimmed ? 0.35 : 0.65;
    final align = switch (placement) {
      LyricPlacement.left => Alignment.centerLeft,
      LyricPlacement.right => Alignment.centerRight,
      LyricPlacement.center => Alignment.center,
    };
    final wrapAlign = switch (placement) {
      LyricPlacement.left => WrapAlignment.start,
      LyricPlacement.right => WrapAlignment.end,
      LyricPlacement.center => WrapAlignment.center,
    };

    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 3),
      child: Align(
        alignment: align,
        child: Wrap(
          alignment: wrapAlign,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            if (hasLabel)
              Text(
                cleanLabel.toUpperCase(),
                style: TextStyle(
                  color: colors.textSecondary.withValues(alpha: textAlpha),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
            if (hasPerformer)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                decoration: BoxDecoration(
                  color: colors.textPrimary.withValues(
                    alpha: dimmed ? 0.04 : 0.09,
                  ),
                  borderRadius: HookRadius.pillAll,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      HookIcons.mic,
                      size: 10.5,
                      color: colors.accent.withValues(
                        alpha: dimmed ? 0.45 : 0.9,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        cleanPerformer,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: colors.textPrimary.withValues(
                            alpha: dimmed ? 0.42 : 0.86,
                          ),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.1,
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

class _LyricsCreditsFooter extends StatelessWidget {
  final List<String> writers;
  final HookColors colors;

  const _LyricsCreditsFooter({required this.writers, required this.colors});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 16),
      child: Text(
        strings.lyricsSongwriters(writers.join(', ')),
        style: TextStyle(
          color: colors.textSecondary.withValues(alpha: 0.55),
          fontSize: HookType.label,
          height: 1.4,
        ),
      ),
    );
  }
}

/// Translation follows its original line; it has no invented word timings.
class _TranslationText extends StatelessWidget {
  const _TranslationText({
    required this.text,
    required this.color,
    this.alignment = TextAlign.left,
  });
  final String text;
  final Color color;
  final TextAlign alignment;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      textAlign: alignment,
      style: TextStyle(
        color: color,
        // Lyrics use their own ramp (18 / 27) that is larger than the app type
        // scale on purpose; the translation sits just under the 18px echo.
        fontSize: 16,
        height: 1.4,
        fontWeight: FontWeight.w400,
      ),
    ),
  );
}

class VocalLyricGroup extends StatelessWidget {
  final LyricLine line;
  final int distance;
  final ValueListenable<Duration> clock;
  final HookColors colors;
  final bool reduceMotion;
  final bool wordSweep;
  final bool isPlaying;
  final bool forceSharp;
  final bool hasMultipleVoices;
  final ValueChanged<LyricLine> onSeek;
  final ValueChanged<LyricLine>? onLongPress;
  final Map<String, String> translations;

  const VocalLyricGroup({
    super.key,
    required this.line,
    required this.distance,
    required this.clock,
    required this.colors,
    required this.reduceMotion,
    required this.onSeek,
    this.onLongPress,
    this.translations = const {},
    this.wordSweep = true,
    this.isPlaying = true,
    this.forceSharp = false,
    this.hasMultipleVoices = false,
  });

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Duration>(
    valueListenable: clock,
    builder: (context, position, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final part in [line, ...line.backingVocals])
          _LineTile(
            line: part,
            translation: translations[part.text],
            isActive:
                part.isActiveAt(position) &&
                (!part.hasRealWordTimings ||
                    position <
                        part.vocalEnd + const Duration(milliseconds: 220)),
            isResting:
                part.isActiveAt(position) &&
                part.hasRealWordTimings &&
                position >= part.vocalEnd + const Duration(milliseconds: 220),
            isPast: position >= (part.endTime ?? part.vocalEnd),
            distance: distance,
            clock: clock,
            colors: colors,
            reduceMotion: reduceMotion,
            wordSweep: wordSweep,
            isPlaying: isPlaying,
            forceSharp: forceSharp,
            hasMultipleVoices: hasMultipleVoices,
            onTap: () => onSeek(part),
            onLongPress: onLongPress == null ? null : () => onLongPress!(part),
          ),
      ],
    ),
  );
}

Alignment _lineAlignment(LyricLine line) => switch (line.placement) {
  LyricPlacement.left => Alignment.centerLeft,
  LyricPlacement.right => Alignment.centerRight,
  LyricPlacement.center => Alignment.center,
};

class _LineTile extends StatelessWidget {
  final LyricLine line;
  final String? translation;
  final bool isActive;
  final bool isResting;
  final bool isPast;
  final int distance;
  final ValueListenable<Duration> clock;
  final HookColors colors;
  final bool reduceMotion;
  final bool wordSweep;
  final bool isPlaying;
  final bool forceSharp;
  final bool hasMultipleVoices;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _LineTile({
    required this.line,
    this.translation,
    required this.isActive,
    required this.isResting,
    required this.isPast,
    required this.distance,
    required this.clock,
    required this.colors,
    required this.reduceMotion,
    required this.onTap,
    this.onLongPress,
    this.wordSweep = true,
    this.isPlaying = true,
    this.forceSharp = false,
    this.hasMultipleVoices = false,
  });

  static double _progress(LyricWord w, Duration pos) {
    if (pos <= w.startTime) return 0.0;
    if (pos >= w.endTime) return 1.0;
    final total = (w.endTime - w.startTime).inMicroseconds;
    if (total <= 0) return 1.0;
    return (pos - w.startTime).inMicroseconds / total;
  }

  double _targetOpacity() {
    if (isActive) return 1.0;
    if (isResting) return 0.72;
    if (forceSharp) {
      return switch (distance) {
        0 => 1.0,
        1 => 0.74,
        _ => 0.58,
      };
    }
    return switch (distance) {
      0 => 0.92,
      1 => 0.54,
      2 => 0.34,
      _ => 0.22,
    };
  }

  double _targetBlur() {
    if (isActive || isResting || forceSharp || reduceMotion || distance == 0) {
      return 0.0;
    }
    return switch (distance) {
      1 => 0.55,
      2 => 1.45,
      _ => 2.4,
    };
  }

  @override
  Widget build(BuildContext context) {
    final words = line.words.isNotEmpty
        ? line.words
        : [
            LyricWord(
              text: line.text,
              startTime: line.startTime,
              endTime: line.endTime ?? line.startTime,
            ),
          ];
    final opacity = _targetOpacity();
    final blurSigma = _targetBlur();
    final animate = !reduceMotion;
    final alignment = _lineAlignment(line);
    final compactWidth = MediaQuery.sizeOf(context).width < 430;
    final style = _lineStyle.copyWith(
      fontSize: line.isBacking ? 18 : (compactWidth ? 23.5 : 26.5),
      fontWeight: line.isBacking ? FontWeight.w500 : FontWeight.w700,
      height: line.isBacking ? 1.35 : 1.24,
      letterSpacing: compactWidth ? -0.25 : -0.4,
    );

    final body = !wordSweep
        ? Text(
            line.text,
            textAlign: switch (line.placement) {
              LyricPlacement.left => TextAlign.left,
              LyricPlacement.right => TextAlign.right,
              LyricPlacement.center => TextAlign.center,
            },
            style: style.copyWith(
              color: isActive ? colors.textPrimary : colors.textSecondary,
            ),
          )
        : TweenAnimationBuilder<double>(
            tween: Tween(end: isActive ? 1.0 : 0.0),
            duration: animate
                ? const Duration(milliseconds: 420)
                : Duration.zero,
            curve: _easeOut,
            builder: (context, emphasis, _) {
              Widget wrap(Duration? pos) => _WordsWrap(
                line: line,
                words: words,
                style: style,
                placement: line.placement,
                position: pos,
                progressOf: (w) =>
                    pos == null ? (isPast ? 1.0 : 0.0) : _progress(w, pos),
                emphasis: emphasis,
                realTimings: line.hasRealWordTimings,
                colors: colors,
                reduceMotion: reduceMotion,
                isPlaying: isPlaying,
              );
              if (!isActive) return wrap(null);
              return ValueListenableBuilder<Duration>(
                valueListenable: clock,
                builder: (context, pos, _) => wrap(pos),
              );
            },
          );

    Widget content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        body,
        if (translation != null)
          _TranslationText(
            text: translation!,
            color: colors.textSecondary,
            alignment: switch (line.placement) {
              LyricPlacement.left => TextAlign.left,
              LyricPlacement.right => TextAlign.right,
              LyricPlacement.center => TextAlign.center,
            },
          ),
      ],
    );

    if (blurSigma >= 0.35) {
      content = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: content,
      );
    }

    return Semantics(
      key: ValueKey('vocal:${line.startTime.inMicroseconds}:${line.text}'),
      label:
          '${line.singer == null ? line.text : '${line.singer}: ${line.text}'}${translation == null ? '' : '\n$translation'}',
      selected: isActive,
      button: true,
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: EdgeInsets.only(top: line.isBacking ? 0 : 12, bottom: 12),
          child: Align(
            alignment: alignment,
            child: FractionallySizedBox(
              widthFactor: line.isBacking
                  ? 0.84
                  : (hasMultipleVoices ? 0.92 : 1.0),
              child: AnimatedOpacity(
                opacity: opacity,
                duration: animate
                    ? const Duration(milliseconds: 350)
                    : Duration.zero,
                curve: _easeOut,
                child: AnimatedScale(
                  scale: !animate
                      ? 1.0
                      : isActive
                      ? 1.0
                      : (isResting ? 0.985 : 0.96),
                  alignment: alignment,
                  duration: animate
                      ? const Duration(milliseconds: 460)
                      : Duration.zero,
                  curve: _easeOut,
                  child: content,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WordsWrap extends StatelessWidget {
  final LyricLine line;
  final List<LyricWord> words;
  final TextStyle style;
  final LyricPlacement placement;
  final Duration? position;
  final double Function(LyricWord) progressOf;

  /// 1 while the line is the current one, easing to 0 as it ends.
  final double emphasis;
  final bool realTimings;
  final HookColors colors;
  final bool reduceMotion;
  final bool isPlaying;

  const _WordsWrap({
    required this.line,
    required this.words,
    required this.style,
    required this.placement,
    required this.position,
    required this.progressOf,
    required this.emphasis,
    required this.realTimings,
    required this.colors,
    required this.reduceMotion,
    required this.isPlaying,
  });

  @override
  Widget build(BuildContext context) {
    final dim = colors.textSecondary;
    final sung = Color.lerp(dim, colors.textPrimary, emphasis)!;
    final spaceWidth = (style.fontSize ?? 27) * 0.27;
    final clusters = groupWordClusters(words);
    final midPause = position != null && realTimings
        ? detectMidLinePause(line, position!)
        : null;

    // Map word index -> cluster index so an inline pause dot appears cleanly
    // right between the paused word cluster and the upcoming word cluster.
    final pauseAfterCluster = midPause == null
        ? -1
        : () {
            var running = 0;
            for (var c = 0; c < clusters.length; c++) {
              final endWord = running + clusters[c].length - 1;
              if (midPause.afterWordIndex <= endWord) return c;
              running += clusters[c].length;
            }
            return -1;
          }();

    final children = <Widget>[];
    var wordOffset = 0;

    for (var c = 0; c < clusters.length; c++) {
      final cluster = clusters[c];
      final clusterLastWord = cluster.last;
      final nextClusterFirst = c + 1 < clusters.length
          ? clusters[c + 1].first
          : null;
      final spaced =
          clusterLastWord.endsWithWhitespace ||
          (nextClusterFirst != null && nextClusterFirst.startsWithWhitespace);

      final syllableWidgets = <Widget>[];
      for (var s = 0; s < cluster.length; s++) {
        final w = cluster[s];
        final text = w.text.trim();
        final p = progressOf(w);
        final durationMs = w.duration.inMilliseconds;
        final longNote = realTimings && durationMs >= 750;

        // Lift settles immediately when paused or during a mid-line vocal rest
        // so the typography visibly pauses along with the track.
        final double lift;
        if (reduceMotion || !isPlaying || midPause != null) {
          lift = 0.0;
        } else if (longNote && p > 0 && p < 1) {
          final attack = _easeOut.transform((p / 0.22).clamp(0.0, 1.0));
          final release = ((1.0 - p) / 0.14).clamp(0.0, 1.0);
          lift = 2.8 * emphasis * attack * release;
        } else if (p > 0 && p < 1) {
          lift = 1.9 * emphasis * math.sin(p * math.pi);
        } else {
          lift = 0.0;
        }

        final double glow;
        if (!isPlaying || !longNote || p <= 0 || p >= 1) {
          glow = 0.0;
        } else {
          glow = emphasis * math.sin(p * math.pi);
        }

        syllableWidgets.add(
          _SweepWord(
            text: text,
            style: style,
            progress: p,
            sung: sung,
            dim: dim,
            feather: realTimings ? 10 : 22,
            lift: lift,
            glow: glow,
            glowColor: colors.primary,
          ),
        );
      }

      final clusterWidget = syllableWidgets.length == 1
          ? syllableWidgets.single
          : Row(mainAxisSize: MainAxisSize.min, children: syllableWidgets);

      children.add(
        Padding(
          padding: EdgeInsets.only(
            right: spaced && pauseAfterCluster != c ? spaceWidth : 0,
          ),
          child: clusterWidget,
        ),
      );

      if (midPause != null && pauseAfterCluster == c) {
        children.add(
          Padding(
            padding: EdgeInsets.symmetric(horizontal: spaceWidth * 0.6),
            child: _MidLinePausePulse(
              progress: midPause.progress,
              fontSize: style.fontSize ?? 27,
              color: colors.textPrimary,
              isPlaying: isPlaying,
              reduceMotion: reduceMotion,
            ),
          ),
        );
      }

      wordOffset += cluster.length;
    }

    assert(wordOffset == words.length);

    return Wrap(
      alignment: switch (placement) {
        LyricPlacement.left => WrapAlignment.start,
        LyricPlacement.right => WrapAlignment.end,
        LyricPlacement.center => WrapAlignment.center,
      },
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      children: children,
    );
  }
}

/// Compact inline indicator displayed during an explicit mid-line vocal rest
/// (`>= 520 ms`), breathing until the next word attacks.
class _MidLinePausePulse extends StatelessWidget {
  final double progress;
  final double fontSize;
  final Color color;
  final bool isPlaying;
  final bool reduceMotion;

  const _MidLinePausePulse({
    required this.progress,
    required this.fontSize,
    required this.color,
    required this.isPlaying,
    required this.reduceMotion,
  });

  @override
  Widget build(BuildContext context) {
    final fade = progress > 0.85
        ? ((1.0 - progress) / 0.15).clamp(0.0, 1.0)
        : (progress / 0.15).clamp(0.0, 1.0);
    final pulse = reduceMotion || !isPlaying
        ? 0.55
        : 0.4 + 0.55 * (0.5 + 0.5 * math.sin(progress * math.pi * 2));
    final dotSize = (fontSize * 0.22).clamp(4.5, 7.0);
    return Opacity(
      opacity: fade * pulse,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 2; i++)
            Container(
              width: dotSize,
              height: dotSize,
              margin: EdgeInsets.only(right: i == 0 ? 3.5 : 0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
              ),
            ),
        ],
      ),
    );
  }
}

/// A word or syllable filled left to right as it is sung, with a soft leading edge.
class _SweepWord extends StatelessWidget {
  final String text;
  final TextStyle style;
  final double progress;
  final Color sung;
  final Color dim;

  /// Width of the soft edge in logical pixels.
  final double feather;
  final double lift;
  final double glow;
  final Color glowColor;

  const _SweepWord({
    required this.text,
    required this.style,
    required this.progress,
    required this.sung,
    required this.dim,
    required this.feather,
    required this.lift,
    required this.glow,
    required this.glowColor,
  });

  @override
  Widget build(BuildContext context) {
    Widget painted;
    if (progress <= 0) {
      painted = Text(text, style: style.copyWith(color: dim));
    } else if (progress >= 1 && glow <= 0.01) {
      painted = Text(text, style: style.copyWith(color: sung));
    } else {
      painted = ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: (rect) {
          final f = rect.width <= 0
              ? 0.2
              : (feather / rect.width).clamp(0.02, 0.45);
          final edge = -f + progress * (1 + 2 * f);
          return LinearGradient(
            colors: [sung, dim],
            stops: [(edge - f).clamp(0.0, 1.0), (edge + f).clamp(0.0, 1.0)],
          ).createShader(rect);
        },
        child: Text(
          text,
          style: style.copyWith(
            color: Colors.white,
            shadows: glow > 0.01
                ? [
                    Shadow(
                      color: Color.lerp(
                        Colors.white,
                        glowColor,
                        0.35,
                      )!.withValues(alpha: 0.65 * glow),
                      blurRadius: 18,
                    ),
                  ]
                : null,
          ),
        ),
      );
    }
    if (lift > 0.01) {
      painted = Transform.translate(offset: Offset(0, -lift), child: painted);
    }
    return painted;
  }
}

/// Three dots that fill over an instrumental break and breathe while it
/// plays (freezing calmly when paused), then shrink away just before the next line.
class _BreakDots extends StatelessWidget {
  final LyricsTimelineItem item;
  final bool active;
  final ValueListenable<Duration> clock;
  final Color color;
  final Color mutedColor;
  final bool reduceMotion;
  final bool isPlaying;
  final bool showPerformers;
  final bool showSections;

  const _BreakDots({
    required this.item,
    required this.active,
    required this.clock,
    required this.color,
    required this.mutedColor,
    required this.reduceMotion,
    required this.isPlaying,
    this.showPerformers = true,
    this.showSections = true,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final nextPart = showSections
        ? _localizedSongPart(item.nextSongPart, strings)
        : null;
    final nextPerf = showPerformers ? item.nextPerformer?.trim() : null;
    final nextHint = [
      if (nextPart != null) nextPart,
      if (nextPerf != null && nextPerf.isNotEmpty) nextPerf,
    ].join(' · ');

    return AnimatedSize(
      duration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 340),
      curve: _easeOut,
      alignment: Alignment.topLeft,
      child: !active
          ? const SizedBox(width: double.infinity, height: 0)
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: ValueListenableBuilder<Duration>(
                valueListenable: clock,
                builder: (context, pos, _) {
                  final totalMs = (item.end - item.start).inMilliseconds;
                  final p = totalMs <= 0
                      ? 1.0
                      : ((pos - item.start).inMilliseconds / totalMs).clamp(
                          0.0,
                          1.0,
                        );
                  final remainingMs = (item.end - pos).inMilliseconds;
                  final exit = _easeOut.transform(
                    (remainingMs / 440).clamp(0.0, 1.0),
                  );
                  final breathe = reduceMotion || !isPlaying
                      ? 1.0
                      : 1.0 +
                            0.09 *
                                math.sin(
                                  pos.inMilliseconds / 2200 * 2 * math.pi,
                                );
                  final phase = pos.inMilliseconds / 1800 * 2 * math.pi;

                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Opacity(
                      opacity: exit * (isPlaying ? 1.0 : 0.65),
                      child: Transform.scale(
                        scale: breathe * (0.72 + 0.28 * exit),
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < 3; i++)
                              () {
                                final dotFill = (p * 3 - i).clamp(0.0, 1.0);
                                final bob = reduceMotion || !isPlaying
                                    ? 0.0
                                    : -2.2 *
                                          math.sin(phase - i * (math.pi / 2.2));
                                return Transform.translate(
                                  offset: Offset(0, bob),
                                  child: Container(
                                    width: 11,
                                    height: 11,
                                    margin: const EdgeInsets.only(right: 9),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: color.withValues(
                                        alpha: 0.22 + 0.78 * dotFill,
                                      ),
                                      boxShadow: dotFill > 0.2 && isPlaying
                                          ? [
                                              BoxShadow(
                                                color: color.withValues(
                                                  alpha: 0.35 * dotFill,
                                                ),
                                                blurRadius: 8,
                                              ),
                                            ]
                                          : null,
                                    ),
                                  ),
                                );
                              }(),
                            if (nextHint.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '→ $nextHint',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: mutedColor.withValues(alpha: 0.72),
                                    fontSize: HookType.label,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.4,
                                  ),
                                ),
                              ),
                            ] else if (!isPlaying) ...[
                              const SizedBox(width: 6),
                              Text(
                                strings.lyricsPaused,
                                style: TextStyle(
                                  color: mutedColor.withValues(alpha: 0.72),
                                  fontSize: HookType.label,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
