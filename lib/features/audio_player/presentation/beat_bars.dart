import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// One pill of the three-bar now-playing indicator.
class BeatBar {
  BeatBar({
    required this.value,
    required this.target,
    required this.phase,
    required this.bias,
    required this.stiffness,
    required this.damping,
  });

  double value;
  double target;
  double velocity = 0;
  final double phase;
  final double bias;
  final double stiffness;
  final double damping;
}

/// Dart port of the reference HTML canvas simulation: a 116 BPM 16th-note
/// kick/snare/hat pattern nudging three spring-damped bars.
class BeatBarsSimulation {
  BeatBarsSimulation({int seed = 0x484F4F4B}) : _random = math.Random(seed);

  static const double bpm = 116;
  static const List<double> restHeights = [0.34, 0.52, 0.4];

  final math.Random _random;
  final List<BeatBar> bars = [
    BeatBar(
      value: 0.35,
      target: 0.55,
      phase: 0.0,
      bias: 1.0,
      stiffness: 155,
      damping: 14,
    ),
    BeatBar(
      value: 0.65,
      target: 0.88,
      phase: 1.7,
      bias: 1.14,
      stiffness: 130,
      damping: 12,
    ),
    BeatBar(
      value: 0.42,
      target: 0.62,
      phase: 3.1,
      bias: 0.94,
      stiffness: 195,
      damping: 16,
    ),
  ];

  double _beat = 0;
  int _lastSubStep = -1;
  double _time = 0;

  void resetBeat() {
    _beat = 0;
    _lastSubStep = -1;
    _time = 0;
  }

  void step(double dt) {
    _time += dt;
    _beat += (bpm / 60) * dt;
    final subStep = (_beat * 4).floor();
    if (subStep != _lastSubStep) {
      _lastSubStep = subStep;
      final pos = subStep % 16;

      final isKick = pos == 0 || pos == 6 || pos == 8 || pos == 14;
      final isSnare = pos == 4 || pos == 12;
      final isHat = pos.isOdd;

      if (isKick) {
        bars[0].target = 0.78 + _random.nextDouble() * 0.2;
        bars[1].target = math.max(
          bars[1].target,
          0.58 + _random.nextDouble() * 0.22,
        );
      }
      if (isSnare) {
        bars[1].target = 0.88 + _random.nextDouble() * 0.12;
        bars[2].target = 0.68 + _random.nextDouble() * 0.26;
        bars[0].target = math.max(
          bars[0].target,
          0.45 + _random.nextDouble() * 0.18,
        );
      }
      if (isHat) {
        bars[2].target = math.max(0.32, 0.48 + _random.nextDouble() * 0.42);
      }
      if (!isKick && !isSnare) {
        bars[0].target *= 0.78;
        bars[1].target *= 0.82;
      }
      if (!isHat && !isSnare) {
        bars[2].target *= 0.74;
      }
    }

    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final wave =
          math.sin(_time * (2.6 + i * 0.9) + b.phase) * 0.08 +
          math.cos(_time * (4.1 - i * 0.5) + i) * 0.05;
      final desired = math.min(
        1.0,
        math.max(0.16, b.target * b.bias + wave),
      );
      final force = (desired - b.value) * b.stiffness;
      b.velocity = (b.velocity + force * dt) * math.exp(-b.damping * dt);
      b.value = math.min(1.0, math.max(0.12, b.value + b.velocity * dt));
    }
  }

  /// Springs the bars toward their rest heights and reports whether they
  /// have arrived (used while paused so the bars shrink into mini pills).
  bool settle(double dt) {
    var settled = true;
    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final desired = restHeights[i];
      b.target = desired;
      final force = (desired - b.value) * b.stiffness;
      b.velocity = (b.velocity + force * dt) * math.exp(-b.damping * dt);
      b.value = math.min(1.0, math.max(0.12, b.value + b.velocity * dt));
      if ((b.value - desired).abs() > 0.002 || b.velocity.abs() > 0.02) {
        settled = false;
      }
    }
    return settled;
  }

  void snapToRest() {
    for (var i = 0; i < bars.length; i++) {
      bars[i]
        ..value = restHeights[i]
        ..target = restHeights[i]
        ..velocity = 0;
    }
  }
}

/// Animated three-bar "now playing" indicator. The ticker only runs while
/// [playing] and the platform allows motion; otherwise the bars shrink to
/// their rest heights and fade to a dimmed mini-bars state, brightening and
/// bouncing again once playback resumes.
class BeatBars extends StatefulWidget {
  const BeatBars({
    super.key,
    required this.playing,
    required this.color,
    this.height = 34,
  });

  final bool playing;
  final Color color;

  /// Canvas height; the reference design is 140 px tall with 22 px bars and
  /// 14 px gaps, and those proportions are kept at any height.
  final double height;

  static const double referenceBarWidth = 22;
  static const double referenceBarGap = 14;
  static const double referenceHeight = 140;
  static const double pausedOpacity = 0.5;
  static const double _maxFrameStep = 0.05;

  double get barWidth => height * referenceBarWidth / referenceHeight;
  double get barGap => height * referenceBarGap / referenceHeight;
  double get totalWidth => barWidth * 3 + barGap * 2;

  @override
  State<BeatBars> createState() => _BeatBarsState();
}

class _BeatBarsState extends State<BeatBars>
    with SingleTickerProviderStateMixin {
  static const Duration _maxSettle = Duration(milliseconds: 1400);

  final BeatBarsSimulation _simulation = BeatBarsSimulation();
  final ValueNotifier<int> _frame = ValueNotifier<int>(0);
  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastElapsed = Duration.zero;
  Duration _settleClock = Duration.zero;
  bool _settling = false;
  bool _reduceMotion = false;

  bool get _shouldRun => widget.playing && !_reduceMotion;

  @override
  void initState() {
    super.initState();
    _simulation.snapToRest();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant BeatBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _syncMotion();
  }

  void _syncMotion() {
    if (_shouldRun) {
      _settling = false;
      if (!_ticker.isActive) {
        _simulation.resetBeat();
        _lastElapsed = Duration.zero;
        _ticker.start();
      }
    } else if (_ticker.isActive) {
      if (_reduceMotion) {
        _ticker.stop();
        _simulation.snapToRest();
        _frame.value++;
      } else {
        _settling = true;
        _settleClock = Duration.zero;
      }
    }
  }

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastElapsed;
    _lastElapsed = elapsed;
    if (delta <= Duration.zero) return;
    final dt = math.min(
      BeatBars._maxFrameStep,
      delta.inMicroseconds / Duration.microsecondsPerSecond,
    );
    if (_settling) {
      _settleClock += delta;
      final settled = _simulation.settle(dt);
      if (settled || _settleClock >= _maxSettle) {
        _simulation.snapToRest();
        _settling = false;
        _ticker.stop();
      }
    } else {
      _simulation.step(dt);
    }
    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedOpacity(
        opacity: _shouldRun ? 1.0 : BeatBars.pausedOpacity,
        duration: _reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(widget.totalWidth, widget.height),
            painter: BeatBarsPainter(
              simulation: _simulation,
              repaint: _frame,
              color: widget.color,
              barWidth: widget.barWidth,
              barGap: widget.barGap,
            ),
          ),
        ),
      ),
    );
  }
}

class BeatBarsPainter extends CustomPainter {
  BeatBarsPainter({
    required this.simulation,
    required this.color,
    required this.barWidth,
    required this.barGap,
    super.repaint,
  });

  final BeatBarsSimulation simulation;
  final Color color;
  final double barWidth;
  final double barGap;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final maxHalf = size.height * 0.4;
    final startX = cx - (barWidth * 3 + barGap * 2) / 2;
    final radius = Radius.circular(barWidth / 2);

    for (var i = 0; i < simulation.bars.length; i++) {
      final x = startX + i * (barWidth + barGap);
      final halfH = math.max(barWidth / 2, simulation.bars[i].value * maxHalf);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(x, cy - halfH, x + barWidth, cy + halfH),
          radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant BeatBarsPainter oldDelegate) =>
      oldDelegate.simulation != simulation ||
      oldDelegate.color != color ||
      oldDelegate.barWidth != barWidth ||
      oldDelegate.barGap != barGap;
}
