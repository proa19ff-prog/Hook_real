import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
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
import '../../library/presentation/library_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/lyrics_client.dart';
import '../domain/lyric_line.dart';
import '../domain/lyrics_display_mode.dart';
import '../domain/lyrics_timeline.dart';
import 'lyrics_chrome.dart';
import 'lyrics_preferences_provider.dart';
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
  final base = !result.isRealSync
      ? strings.unsyncedLyrics
      : switch (result.effectivePrecision) {
          LyricsSyncPrecision.syllable => strings.syllableSyncUpper,
          LyricsSyncPrecision.word => strings.wordSyncUpper,
          LyricsSyncPrecision.line => strings.lineSyncUpper,
          LyricsSyncPrecision.unsynced => strings.unsyncedLyrics,
        };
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
  AnimationController? _springScrollController;

  List<LyricLine>? _source;
  List<LyricsTimelineItem> _items = const [];
  List<GlobalKey> _keys = const [];
  int _active = -1;
  double _syncOffsetSeconds = 0.0;
  String? _offsetTrackKey;
  bool _showOffsetControls = false;
  bool _isPlaying = false;
  bool _isBuffering = false;
  bool _isUserScrolling = false;

  /// YouTube reuploads often carry an intro the canonical lyric timings do
  /// not know about. Once the player reports its real duration, the view
  /// shifts the lyrics by the difference — unless the listener has already
  /// tuned this track by hand.
  bool _autoOffsetApplied = false;

  DateTime _userScrollUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _resumeTimer;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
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
    _springScrollController?.dispose();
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
  /// `_items.length` after the last one ends.
  int _indexAt(Duration pos) {
    if (_items.isEmpty || pos < _items.first.start) return -1;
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
    for (var i = lo; i >= 0; i--) {
      final item = _items[i];
      if (pos < item.end && item.line?.isBacking != true) return i;
    }
    for (var i = lo; i >= 0; i--) {
      if (pos < _items[i].end) return i;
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
          _scrollController.jumpTo(target);
          return;
        }
        _animateSpringScroll(target);
        return;
      }
      Scrollable.ensureVisible(
        itemContext,
        alignment: 0.32,
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 620),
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

  void _animateSpringScroll(double target) {
    if (!_scrollController.hasClients) return;
    final current = _scrollController.offset;
    if ((target - current).abs() < 0.5) return;

    _springScrollController?.stop();
    _springScrollController?.dispose();
    final controller = AnimationController.unbounded(vsync: this);
    _springScrollController = controller;

    controller.addListener(() {
      if (!mounted || !_scrollController.hasClients || _isUserScrolling) {
        controller.stop();
        return;
      }
      final clamped = controller.value.clamp(
        _scrollController.position.minScrollExtent,
        _scrollController.position.maxScrollExtent,
      );
      _scrollController.jumpTo(clamped);
    });

    // Critically damped Apple-style spring: glides swiftly with zero overshoot.
    const spring = SpringDescription(mass: 1.0, stiffness: 120.0, damping: 22.0);
    final simulation = SpringSimulation(spring, current, target, 0.0);
    controller.animateWith(simulation);
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle) {
      _springScrollController?.stop();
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
    ref.listen<AsyncValue<Duration>>(positionStreamProvider, (_, next) {
      final pos = next.valueOrNull;
      if (pos != null && (!_isPlaying || _isBuffering)) {
        _syncClock(pos);
      }
    });
    final colors = widget.theme.colors;
    final strings = AppLocalizations.of(context);
    final track = ref.watch(currentTrackProvider);
    final offsetKey = track == null
        ? null
        : '${track.source.name}:${track.id}:${track.duration.inMilliseconds}';
    if (_offsetTrackKey != offsetKey) {
      _offsetTrackKey = offsetKey;
      _syncOffsetSeconds = offsetKey == null
          ? 0
          : ref.read(localStorageServiceProvider).getLyricsOffset(offsetKey);
      _showOffsetControls = false;
      _autoOffsetApplied = false;
      _source = null;
      _items = const [];
      _keys = const [];
      _active = -1;
      _isUserScrolling = false;
    }

    return lyricsAsync.when(
      loading: () =>
          Center(child: CircularProgressIndicator(color: colors.primary)),
      error: (_, __) => _buildMessage(
        colors,
        HookIcons.block,
        strings.lyricsNotFound,
      ),
      data: (LyricsResult? result) {
        if (result == null || result.isEmpty) {
          return _buildMessage(
            colors,
            HookIcons.mic,
            strings.karaokeUnavailable,
          );
        }

        if (result.isRealSync && !identical(result.lines, _source)) {
          _setLines(result.lines);
        }
        _syncTickerState();
        _maybeApplyIntroOffset(
          result,
          ref.watch(durationStreamProvider).valueOrNull,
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
          builder: (translations) => result.isRealSync
              ? _buildSynced(result, colors, mode, translations)
              : _buildStatic(result, colors, translations),
        );
      },
    );
  }

  Widget _buildMessage(HookColors colors, IconData icon, String text) {
    return Center(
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
        ],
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
    final isActivelyPlaying = _isPlaying && !_isBuffering;
    final hasWriters = result.songWriters.isNotEmpty;

    return Stack(
      children: [
        if (mode == LyricsDisplayMode.focus)
          _buildFocus(colors, reduceMotion, translations, isActivelyPlaying)
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final h = constraints.maxHeight;
              return NotificationListener<ScrollNotification>(
                onNotification: _onScrollNotification,
                child: _edgeFade(
                  child: ListView.builder(
                    controller: _scrollController,
                    padding: EdgeInsets.fromLTRB(24, h * 0.28, 24, h * 0.62),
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
                          ),
                        );
                      }
                      final distance = _active < 0
                          ? index + 1
                          : (index - _active).abs();
                      final sectionLabel = item.showSectionHeader
                          ? _localizedSongPart(item.line!.songPart, strings)
                          : null;
                      return KeyedSubtree(
                        key: _keys[index],
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (sectionLabel != null)
                              _SectionHeader(
                                label: sectionLabel,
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
  }

  Widget _buildFocus(
    HookColors colors,
    bool reduceMotion,
    Map<String, String> translations,
    bool isActivelyPlaying,
  ) {
    final strings = AppLocalizations.of(context);
    final current = _active >= 0 && _active < _items.length
        ? _items[_active]
        : null;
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
                    child: current?.line != null
                        ? Column(
                            children: [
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
    if (_autoOffsetApplied || _offsetTrackKey == null) return;
    final auto = LyricsResult.autoIntroOffsetSeconds(
      isRealSync: result.isRealSync,
      sourceDurationMs: result.sourceDurationMs,
      playingDuration: playing,
    );
    if (auto == null) return;
    _autoOffsetApplied = true;
    if (ref
        .read(localStorageServiceProvider)
        .hasLyricsOffset(_offsetTrackKey!)) {
      return; // The listener already tuned this track; their word is final.
    }
    // Called from build: apply after the frame settles.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _syncOffsetSeconds != auto) {
        setState(() => _syncOffsetSeconds = auto);
        _syncClock();
      }
    });
  }

  void _shiftOffset(double delta) => _setOffset(_syncOffsetSeconds + delta);

  void _setOffset(double value) {
    setState(() {
      _syncOffsetSeconds = double.parse(
        value.clamp(-45.0, 45.0).toStringAsFixed(1),
      );
    });
    _syncClock();
    final key = _offsetTrackKey;
    if (key == null) return;
    unawaited(
      ref
          .read(localStorageServiceProvider)
          .saveLyricsOffset(key, _syncOffsetSeconds)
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
  final String label;
  final LyricPlacement placement;
  final HookColors colors;
  final bool dimmed;

  const _SectionHeader({
    required this.label,
    required this.placement,
    required this.colors,
    required this.dimmed,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 2),
      child: Align(
        alignment: switch (placement) {
          LyricPlacement.left => Alignment.centerLeft,
          LyricPlacement.right => Alignment.centerRight,
          LyricPlacement.center => Alignment.center,
        },
        child: Text(
          label.toUpperCase(),
          style: TextStyle(
            color: colors.textSecondary.withValues(alpha: dimmed ? 0.35 : 0.62),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.5,
          ),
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
                (part.hasRealWordTimings
                    ? position <
                          part.vocalEnd + const Duration(milliseconds: 220)
                    : position <
                          part.vocalEnd + const Duration(milliseconds: 700)),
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
    final style = _lineStyle.copyWith(
      fontSize: line.isBacking ? 18 : 27,
      fontWeight: line.isBacking ? FontWeight.w500 : FontWeight.w700,
      height: line.isBacking ? 1.35 : 1.22,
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
                  ? 0.78
                  : (line.singer == null ? 1 : 0.9),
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
                      ? 1.03
                      : (isResting ? 0.99 : 0.95),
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

  const _BreakDots({
    required this.item,
    required this.active,
    required this.clock,
    required this.color,
    required this.mutedColor,
    required this.reduceMotion,
    required this.isPlaying,
  });

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final nextPart = _localizedSongPart(item.nextSongPart, strings);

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
                            if (nextPart != null) ...[
                              const SizedBox(width: 6),
                              Text(
                                '→ $nextPart',
                                style: TextStyle(
                                  color: mutedColor.withValues(alpha: 0.72),
                                  fontSize: HookType.label,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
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
