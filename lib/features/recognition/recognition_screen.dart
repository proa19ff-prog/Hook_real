import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui/hook_icons.dart';
import '../../core/ui/hook_tokens.dart';
import '../../l10n/generated/app_localizations.dart';
import '../audio_player/presentation/player_state_provider.dart';
import '../library/presentation/library_provider.dart';
import 'music_recognition.dart';

enum _Stage {
  ready,
  recording,
  matching,
  missing,
  microphone,
  silent,
  error,
  unavailable,
  found,
}

class RecognitionScreen extends ConsumerStatefulWidget {
  const RecognitionScreen({super.key});

  @override
  ConsumerState<RecognitionScreen> createState() => _RecognitionScreenState();
}

class _RecognitionScreenState extends ConsumerState<RecognitionScreen>
    with WidgetsBindingObserver {
  _Stage _stage = _Stage.ready;
  IdentifiedSong? _song;
  final _level = ValueNotifier<double>(0);
  int _run = 0;
  bool get _busy => _stage == _Stage.recording || _stage == _Stage.matching;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    _level.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _busy) _cancel();
  }

  void _cancel() {
    _run++;
    ref.read(recognitionProvider).cancel();
    setState(() {
      _stage = _Stage.ready;
      _song = null;
    });
  }

  Future<void> _listen() async {
    final service = ref.read(recognitionProvider);
    final run = ++_run;
    bool active() =>
        mounted && run == _run && ModalRoute.of(context)?.isCurrent == true;
    setState(() {
      _stage = _Stage.recording;
      _song = null;
    });
    try {
      _level.value = 0;
      final earlyMatch = Completer<IdentifiedSong?>();
      final earlyAttempt = Completer<IdentifiedSong?>();
      var partialStarted = false;
      final capture = service.sample(
        onLevel: (peak) {
          if (mounted && run == _run) {
            _level.value = math.sqrt(peak * 4).clamp(0, 1);
          }
        },
        onPartialSample: (partial) {
          if (partialStarted) return;
          partialStarted = true;
          if (active()) setState(() => _stage = _Stage.matching);
          service
              .identifyShazam(partial)
              .then(
                (candidate) {
                  if (!earlyAttempt.isCompleted) {
                    earlyAttempt.complete(candidate);
                  }
                  if (candidate == null || !active()) return;
                  service.stopSampling();
                  if (!earlyMatch.isCompleted) {
                    earlyMatch.complete(candidate);
                  }
                },
                onError: (Object _, StackTrace __) {
                  if (!earlyAttempt.isCompleted) {
                    earlyAttempt.complete(null);
                  }
                },
              );
        },
      );
      final fullLookup = capture.then((clip) async {
        if (!active()) return null;
        setState(() => _stage = _Stage.matching);
        // Let the five-second request finish first. If it found nothing, retry
        // with the complete recording before reporting that there was no match.
        if (partialStarted) {
          final early = await earlyAttempt.future.timeout(
            const Duration(seconds: 2),
            onTimeout: () => null,
          );
          if (early != null) return early;
        }
        service.cancelRequests();
        return service.identify(clip);
      });
      final song = await Future.any([fullLookup, earlyMatch.future]);
      if (!active()) return;
      service.cancelRequests();
      if (song == null) {
        setState(() => _stage = _Stage.missing);
        return;
      }
      setState(() => _song = song);
      final local = song.match([
        ...ref.read(favoritesProvider),
        ...ref.read(historyProvider),
      ]);
      final track =
          local ??
          song.match(
            await ref
                .read(streamResolverProvider)
                .search(query: '${song.artist} ${song.title}')
                .timeout(const Duration(seconds: 12)),
          );
      if (!active()) return;
      if (track == null) {
        setState(() => _stage = _Stage.unavailable);
        return;
      }
      final player = ref.read(audioPlayerServiceProvider);
      setState(() => _stage = _Stage.found);
      await player.playIdentified(track, song.startPosition(track));
      if (active() && player.currentTrack == null) {
        setState(() => _stage = _Stage.unavailable);
      }
    } on PlatformException catch (error) {
      if (active()) {
        setState(() {
          _stage = switch (error.code) {
            'cancelled' => _Stage.ready,
            'silent' => _Stage.silent,
            _ => _song == null ? _Stage.microphone : _Stage.unavailable,
          };
        });
      }
    } catch (_) {
      if (active()) {
        setState(
          () => _stage = _song != null ? _Stage.unavailable : _Stage.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(recognitionProvider);
    final strings = AppLocalizations.of(context);
    final colors = ref.watch(themeProvider).colors;
    final message = switch (_stage) {
      _Stage.ready => strings.recognitionHint,
      _Stage.recording => strings.recognitionRecording,
      _Stage.matching => strings.recognitionLooking,
      _Stage.microphone => strings.recognitionMic,
      _Stage.silent => strings.recognitionSilent,
      _Stage.missing => strings.recognitionMissing,
      _Stage.error => strings.recognitionError,
      _Stage.unavailable => strings.recognitionNoStream,
      _Stage.found => strings.recognitionSuccess,
    };
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(title: Text(strings.recognizeMusic)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(HookSpace.xxl),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 240,
                    height: 240,
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        colors: [
                          colors.accent.withValues(alpha: 0.68),
                          colors.accent.withValues(alpha: 0),
                        ],
                      ),
                    ),
                    child: Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          for (var i = 0; i < 4; i++)
                            Container(
                              width: 168 + 21.0 * i,
                              height: 168 + 21.0 * i,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: colors.primary.withValues(
                                    alpha: 0.28 - 0.06 * i,
                                  ),
                                ),
                              ),
                            ),
                          if (_stage == _Stage.recording)
                            ValueListenableBuilder<double>(
                              valueListenable: _level,
                              builder: (_, level, __) => AnimatedContainer(
                                duration: const Duration(milliseconds: 100),
                                width: 140 + 84 * level,
                                height: 140 + 84 * level,
                                decoration: BoxDecoration(
                                  color: colors.primary.withValues(alpha: 0.23),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          if (_stage == _Stage.matching)
                            SizedBox.square(
                              dimension: 152,
                              child: CircularProgressIndicator(
                                color: colors.primary,
                                strokeWidth: 3,
                                value: MediaQuery.disableAnimationsOf(context)
                                    ? 1
                                    : null,
                              ),
                            ),
                          IconButton.filled(
                            key: const ValueKey('recognition-listen'),
                            tooltip: _busy
                                ? strings.cancel
                                : strings.recognizeMusic,
                            onPressed: _busy ? _cancel : _listen,
                            style: IconButton.styleFrom(
                              fixedSize: const Size.square(132),
                              backgroundColor: colors.primary,
                              foregroundColor: colors.onPrimary,
                              shape: const CircleBorder(),
                            ),
                            iconSize: 56,
                            icon: Icon(_busy ? HookIcons.stop : HookIcons.mic),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_song case final song?) ...[
                    Text(
                      song.title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    Text(
                      song.artist,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: HookSpace.lg),
                  ],
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      message,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: colors.textPrimary,
                        height: 1.5,
                        fontSize: HookType.body,
                      ),
                    ),
                  ),
                  if (_stage != _Stage.ready)
                    TextButton(
                      onPressed: _busy ? _cancel : _listen,
                      child: Text(
                        _busy ? strings.cancel : strings.recognizeMusic,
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
}
