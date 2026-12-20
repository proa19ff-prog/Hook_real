import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'player_state_provider.dart';

/// Sleep timer state: null end time means the timer is off.
class SleepTimerState {
  const SleepTimerState({this.endAt, this.untilEnd = false});

  final bool untilEnd;
  final DateTime? endAt;

  bool get active => untilEnd || (endAt != null && endAt!.isAfter(DateTime.now()));

  Duration? get remaining =>
      active ? endAt?.difference(DateTime.now()) : null;
}

/// Counts down to an automated, faded-out pause. Session-only: a sleep
/// timer makes no sense to persist across restarts.
class SleepTimerNotifier extends StateNotifier<SleepTimerState> {
  SleepTimerNotifier(this._ref) : super(const SleepTimerState()) {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  final Ref _ref;
  late final Timer _ticker;
  bool _firing = false;
  void Function()? _detach;

  void start(Duration duration) {
    if (duration <= Duration.zero) return;
    _detach?.call();
    _firing = false;
    state = SleepTimerState(endAt: DateTime.now().add(duration));
  }

  /// Follow actual completion, including pauses, seeking and speed changes.
  void startUntilTrackEnd() {
    _detach?.call();
    final service = _ref.read(audioPlayerServiceProvider);
    service.sleepAtTrackEnd = cancel;
    _detach = () {
      service.sleepAtTrackEnd = null;
      _detach = null;
    };
    state = const SleepTimerState(untilEnd: true);
  }

  void cancel() {
    _detach?.call();
    _firing = false;
    state = const SleepTimerState();
  }

  void _onTick() {
    final endAt = state.endAt;
    if (endAt == null || _firing) return;
    if (endAt.isAfter(DateTime.now())) return;
    _firing = true;
    state = const SleepTimerState();
    final service = _ref.read(audioPlayerServiceProvider);
    // A four-second slide to silence beats an abrupt cut mid-song.
    unawaited(
      service.fadeOutAndPause().catchError((_) {}).then(
            (_) => _firing = false,
          ),
    );
  }

  @override
  void dispose() {
    _detach?.call();
    _ticker.cancel();
    super.dispose();
  }
}

final sleepTimerProvider =
    StateNotifierProvider<SleepTimerNotifier, SleepTimerState>((ref) {
  return SleepTimerNotifier(ref);
});
