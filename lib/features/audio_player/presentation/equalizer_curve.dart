import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/equalizer_controller.dart';

String equalizerFrequencyLabel(double hz) => hz >= 1000
    ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)} kHz'
    : '${hz.round()} Hz';

String equalizerDecibels(double db) {
  final value = db.abs() < 0.05 ? 0.0 : db;
  return '${value > 0 ? '+' : ''}${value.toStringAsFixed(1)} dB';
}

class _CurveLayout {
  const _CurveLayout({
    required this.size,
    required this.plot,
    required this.xs,
    required this.minDb,
    required this.maxDb,
  });

  static const double padLeft = 40;
  static const double padRight = 14;
  static const double padTop = 26;
  static const double padBottom = 26;

  final Size size;
  final Rect plot;
  final List<double> xs;
  final double minDb;
  final double maxDb;

  double yOf(double db) =>
      plot.top + (maxDb - db) / (maxDb - minDb) * plot.height;

  double dbOf(double y) =>
      maxDb - (y - plot.top) / plot.height * (maxDb - minDb);

  double get minGap {
    var gap = double.infinity;
    for (var i = 1; i < xs.length; i++) {
      gap = math.min(gap, xs[i] - xs[i - 1]);
    }
    return gap;
  }
}

/// An interactive response curve: one draggable dot per hardware band on a
/// log-frequency, linear-dB grid. Dragging snaps to 0.5 dB, a double tap
/// resets a band, and every band exposes slider semantics.
class EqualizerCurveEditor extends StatefulWidget {
  const EqualizerCurveEditor({
    super.key,
    required this.theme,
    required this.hardware,
    required this.gains,
    this.onBandChanged,
  });

  final HookTheme theme;
  final EqualizerHardware hardware;
  final List<double> gains;
  final void Function(int index, double db)? onBandChanged;

  static const double height = 236;

  @override
  State<EqualizerCurveEditor> createState() => _EqualizerCurveEditorState();
}

class _EqualizerCurveEditorState extends State<EqualizerCurveEditor>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  late List<double> _from;
  late List<double> _to;
  double _progress = 1;
  int? _dragIndex;
  double _dragOffsetY = 0;
  double _lastHapticDb = 0;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _from = List.of(widget.gains);
    _to = List.of(widget.gains);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(covariant EqualizerCurveEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.gains;
    if (target.length != _to.length) {
      _ticker.stop();
      _from = List.of(target);
      _to = List.of(target);
      _progress = 1;
      return;
    }
    var changed = false;
    for (var i = 0; i < target.length; i++) {
      if ((target[i] - _to[i]).abs() > 1e-6) {
        changed = true;
        break;
      }
    }
    if (!changed) return;
    if (_dragIndex != null || _reduceMotion) {
      _ticker.stop();
      _from = List.of(target);
      _to = List.of(target);
      _progress = 1;
      return;
    }
    _from = List.of(_display);
    _to = List.of(target);
    _progress = 0;
    _ticker.stop();
    _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final next =
        elapsed.inMicroseconds / HookMotion.slow.inMicroseconds;
    if (next >= 1) {
      _ticker.stop();
      setState(() => _progress = 1);
    } else {
      setState(() => _progress = next);
    }
  }

  List<double> get _display {
    if (_progress >= 1) return _to;
    final t = HookMotion.enter.transform(_progress);
    return [
      for (var i = 0; i < _to.length; i++)
        _from[i] + (_to[i] - _from[i]) * t,
    ];
  }

  void _endDrag() {
    if (_dragIndex == null) return;
    setState(() => _dragIndex = null);
  }

  _CurveLayout _layoutFor(Size size) {
    final plot = Rect.fromLTRB(
      _CurveLayout.padLeft,
      _CurveLayout.padTop,
      math.max(_CurveLayout.padLeft + 1, size.width - _CurveLayout.padRight),
      math.max(_CurveLayout.padTop + 1, size.height - _CurveLayout.padBottom),
    );
    final freqs = [for (final band in widget.hardware.bands) band.frequency];
    var low = double.infinity;
    var high = 0.0;
    for (final f in freqs) {
      if (f > 0) {
        low = math.min(low, f);
        high = math.max(high, f);
      }
    }
    final canMap = freqs.length > 1 && high > low && low.isFinite;
    final logLow = canMap ? math.log(low) : 0.0;
    final logSpan = canMap ? math.log(high) - logLow : 1.0;
    final xs = <double>[
      for (final f in freqs)
        if (!canMap || f <= 0)
          plot.center.dx
        else
          plot.left +
              ((math.log(f) - logLow) / logSpan).clamp(0.0, 1.0) *
                  plot.width,
    ];
    return _CurveLayout(
      size: size,
      plot: plot,
      xs: xs,
      minDb: widget.hardware.minDb,
      maxDb: widget.hardware.maxDb,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final interactive = widget.onBandChanged != null;
    final values = _display;
    return SizedBox(
      height: EqualizerCurveEditor.height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.hasBoundedWidth
              ? constraints.maxWidth
              : 320.0;
          final layout = _layoutFor(Size(width, EqualizerCurveEditor.height));
          String? bubble;
          final active = _dragIndex;
          if (active != null && active < layout.xs.length) {
            bubble =
                '${equalizerFrequencyLabel(widget.hardware.bands[active].frequency)} · '
                '${equalizerDecibels(_to[active])}';
          }
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CurvePainter(
                    fontFamily: widget.theme.styling.fontFamily,
                    colors: colors,
                    layout: layout,
                    bands: widget.hardware.bands,
                    values: values,
                    activeIndex: _dragIndex,
                    bubble: bubble,
                    textScaler: MediaQuery.textScalerOf(
                      context,
                    ).clamp(maxScaleFactor: 1.25),
                  ),
                ),
              ),
              for (var i = 0; i < layout.xs.length; i++)
                _bandLane(i, layout, interactive),
            ],
          );
        },
      ),
    );
  }

  Widget _bandLane(int index, _CurveLayout layout, bool interactive) {
    final count = layout.xs.length;
    final spacing = count < 2
        ? layout.plot.width
        : layout.plot.width / (count - 1);
    final laneWidth = spacing.clamp(40.0, 64.0);
    final left = (layout.xs[index] - laneWidth / 2)
        .clamp(0.0, math.max(0.0, layout.size.width - laneWidth))
        .toDouble();
    final freq = widget.hardware.bands[index].frequency;
    final value = widget.gains[index];
    final minDb = layout.minDb;
    final maxDb = layout.maxDb;

    double snap(double db) {
      return ((db * 2).round() / 2).clamp(minDb, maxDb).toDouble();
    }

    void commit(double db) => widget.onBandChanged?.call(index, db);

    return Positioned(
      left: left,
      top: 0,
      width: laneWidth,
      height: layout.size.height,
      child: Semantics(
        container: true,
        slider: true,
        label: equalizerFrequencyLabel(freq),
        value: equalizerDecibels(value),
        increasedValue: equalizerDecibels(snap(value + 0.5)),
        decreasedValue: equalizerDecibels(snap(value - 0.5)),
        onIncrease: interactive
            ? () {
                HookHaptics.tap();
                commit(snap(value + 0.5));
              }
            : null,
        onDecrease: interactive
            ? () {
                HookHaptics.tap();
                commit(snap(value - 0.5));
              }
            : null,
        child: MouseRegion(
          cursor: interactive
              ? SystemMouseCursors.resizeUpDown
              : MouseCursor.defer,
          child: GestureDetector(
            key: ValueKey('equalizer-band-$index'),
            behavior: HitTestBehavior.opaque,
            onDoubleTap: interactive
                ? () {
                    HookHaptics.impact();
                    commit(0.0.clamp(minDb, maxDb));
                  }
                : null,
            // A vertical-only recognizer (18 px slop, child wins the arena)
            // beats the sheet's scroll and dismiss drags that a pan would lose.
            onVerticalDragStart: interactive
                ? (details) {
                    final nodeY = layout.yOf(widget.gains[index]);
                    _ticker.stop();
                    _from = List.of(_to);
                    setState(() {
                      _progress = 1;
                      _dragIndex = index;
                      _dragOffsetY = nodeY - details.localPosition.dy;
                      _lastHapticDb = widget.gains[index];
                    });
                  }
                : null,
            onVerticalDragUpdate: interactive
                ? (details) {
                    final targetY = details.localPosition.dy + _dragOffsetY;
                    final next = snap(layout.dbOf(targetY));
                    if ((next - widget.gains[index]).abs() < 1e-9) return;
                    if (next == 0 || (next - _lastHapticDb).abs() >= 1.0) {
                      HookHaptics.tap();
                      _lastHapticDb = next;
                    }
                    commit(next);
                  }
                : null,
            onVerticalDragEnd: interactive ? (_) => _endDrag() : null,
            onVerticalDragCancel: interactive ? _endDrag : null,
          ),
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter({
    required this.fontFamily,
    required this.colors,
    required this.layout,
    required this.bands,
    required this.values,
    required this.activeIndex,
    required this.bubble,
    required this.textScaler,
  });

  final String fontFamily;
  final HookColors colors;
  final _CurveLayout layout;
  final List<EqualizerBand> bands;
  final List<double> values;
  final int? activeIndex;
  final String? bubble;
  final TextScaler textScaler;

  static const _tabular = [FontFeature.tabularFigures()];

  TextPainter _layoutText(String text, TextStyle style) =>
      TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )
        ..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final plot = layout.plot;
    final xs = layout.xs;
    final count = math.min(xs.length, values.length);
    if (count == 0) return;

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final y = plot.top + plot.height * fraction;
      grid.color = colors.border.withValues(alpha: 0.4);
      canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), grid);
    }
    final hasZero = layout.minDb < 0 && layout.maxDb > 0;
    if (hasZero) {
      grid.color = colors.textSecondary.withValues(alpha: 0.32);
      canvas.drawLine(
        Offset(plot.left, layout.yOf(0)),
        Offset(plot.right, layout.yOf(0)),
        grid,
      );
    }
    for (var i = 0; i < count; i++) {
      grid.color = colors.border.withValues(alpha: 0.45);
      canvas.drawLine(
        Offset(xs[i], plot.top),
        Offset(xs[i], plot.bottom),
        grid,
      );
    }

    final points = [
      for (var i = 0; i < count; i++) Offset(xs[i], layout.yOf(values[i])),
    ];
    final line = _curvePath(points);
    final area = Path.from(line)
      ..lineTo(points.last.dx, plot.bottom)
      ..lineTo(points.first.dx, plot.bottom)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.accent.withValues(alpha: 0.24),
            colors.accent.withValues(alpha: 0.02),
          ],
        ).createShader(plot),
    );
    canvas.drawPath(
      line,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = colors.accent,
    );

    final axisStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: HookType.caption,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary.withValues(alpha: 0.85),
      letterSpacing: 0.2,
    );
    final axisValues = <double>[
      layout.maxDb,
      if (hasZero) 0,
      layout.minDb,
    ];
    var lastAxisBottom = -1000.0;
    for (final db in axisValues) {
      final label = db.round() > 0 ? '+${db.round()}' : '${db.round()}';
      final text = _layoutText(label, axisStyle);
      final top = (layout.yOf(db) - text.height / 2).clamp(
        0.0,
        size.height - text.height,
      );
      if (top < lastAxisBottom + 2) continue;
      text.paint(canvas, Offset(plot.left - 8 - text.width, top));
      lastAxisBottom = top + text.height;
    }

    final freqStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: HookType.caption,
      fontWeight: FontWeight.w500,
      color: colors.textSecondary,
    );
    final valueStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: HookType.label,
      fontWeight: FontWeight.w600,
      color: colors.textSecondary,
      fontFeatures: _tabular,
    );
    final activeValueStyle = valueStyle.copyWith(color: colors.textPrimary);
    final bubbleStyle = TextStyle(
      fontFamily: fontFamily,
      fontSize: HookType.caption,
      fontWeight: FontWeight.w700,
      color: colors.onAccent,
      fontFeatures: _tabular,
    );

    final gap = layout.minGap;
    final showValues = count < 2 || gap >= 42;
    final showAllFreq = count < 2 || gap >= 26;
    var lastFreqRight = -1000.0;
    for (var i = 0; i < count; i++) {
      final center = points[i];
      final active = i == activeIndex;

      if (showValues || active) {
        if (!(active && bubble != null)) {
          final text = _layoutText(
            equalizerDecibels(values[i]),
            active ? activeValueStyle : valueStyle,
          );
          final left = (center.dx - text.width / 2)
              .clamp(2.0, math.max(2.0, size.width - text.width - 2))
              .toDouble();
          final top = (center.dy - 9 - text.height)
              .clamp(1.0, math.max(1.0, plot.bottom - text.height))
              .toDouble();
          text.paint(canvas, Offset(left, top));
        }
      }

      final freq = _layoutText(
        equalizerFrequencyLabel(bands[i].frequency),
        freqStyle,
      );
      final freqLeft = (center.dx - freq.width / 2)
          .clamp(2.0, math.max(2.0, size.width - freq.width - 2))
          .toDouble();
      final overlaps = freqLeft < lastFreqRight + 6;
      if (showAllFreq || (!overlaps && (count <= 5 || i.isEven))) {
        freq.paint(canvas, Offset(freqLeft, plot.bottom + 7));
        lastFreqRight = freqLeft + freq.width;
      }

      if (active) {
        canvas.drawCircle(
          center,
          13,
          Paint()..color = colors.accent.withValues(alpha: 0.22),
        );
        canvas.drawCircle(center, 7, Paint()..color = colors.accent);
      } else {
        canvas.drawCircle(center, 5.5, Paint()..color = colors.surface);
        canvas.drawCircle(
          center,
          5.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2
            ..color = colors.accent,
        );
      }
    }

    if (bubble != null && activeIndex != null && activeIndex! < count) {
      final center = points[activeIndex!];
      final text = _layoutText(bubble!, bubbleStyle);
      const padH = 10.0;
      const padV = 5.0;
      final w = text.width + padH * 2;
      final h = text.height + padV * 2;
      final left = (center.dx - w / 2)
          .clamp(
            plot.left - 12,
            math.max(plot.left - 12, plot.right - w + 12),
          )
          .toDouble();
      var top = center.dy - 16 - h;
      if (top < 4) top = center.dy + 16;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(left, top, w, h),
        const Radius.circular(8),
      );
      canvas.drawRRect(rect, Paint()..color = colors.accent);
      text.paint(canvas, Offset(left + padH, top + padV));
    }
  }

  Path _curvePath(List<Offset> points) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = i == 0 ? points[i] : points[i - 1];
      final p1 = points[i];
      final p2 = points[i + 1];
      final p3 = i + 2 < points.length ? points[i + 2] : p2;
      final c1 = Offset(
        p1.dx + (p2.dx - p0.dx) / 6,
        p1.dy + (p2.dy - p0.dy) / 6,
      );
      final c2 = Offset(
        p2.dx - (p3.dx - p1.dx) / 6,
        p2.dy - (p3.dy - p1.dy) / 6,
      );
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path;
  }

  @override
  bool shouldRepaint(covariant _CurvePainter oldDelegate) {
    if (oldDelegate.activeIndex != activeIndex ||
        oldDelegate.bubble != bubble ||
        oldDelegate.textScaler != textScaler ||
        oldDelegate.layout.plot != layout.plot ||
        oldDelegate.layout.minDb != layout.minDb ||
        oldDelegate.layout.maxDb != layout.maxDb ||
        oldDelegate.layout.xs.length != layout.xs.length ||
        oldDelegate.values.length != values.length ||
        oldDelegate.bands.length != bands.length) {
      return true;
    }
    for (var i = 0; i < layout.xs.length; i++) {
      if (oldDelegate.layout.xs[i] != layout.xs[i]) return true;
    }
    for (var i = 0; i < values.length; i++) {
      if ((oldDelegate.values[i] - values[i]).abs() > 1e-4) return true;
    }
    return oldDelegate.colors.accent != colors.accent ||
        oldDelegate.colors.surface != colors.surface ||
        oldDelegate.colors.border != colors.border ||
        oldDelegate.colors.textPrimary != colors.textPrimary ||
        oldDelegate.colors.textSecondary != colors.textSecondary ||
        oldDelegate.colors.onAccent != colors.onAccent ||
        oldDelegate.colors.background != colors.background;
  }
}
