import 'package:flutter/material.dart';

import 'hook_haptics.dart';

/// Micro-interaction primitive inspired by Apple HIG & Emil Kowalski's interaction physics:
/// - Responds instantly on pointer down with a subtle physical compression (`scale: 0.96-0.97`).
/// - Springs back smoothly on pointer release or cancellation.
/// - Harmonizes visual spring with haptic feedback.
/// - Respects `prefers-reduced-motion` (`MediaQuery.disableAnimationsOf`).
class HookTapScale extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scaleDown;
  final Duration duration;
  final bool enableHaptic;
  final HitTestBehavior behavior;

  const HookTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scaleDown = 0.965,
    this.duration = const Duration(milliseconds: 110),
    this.enableHaptic = false,
    this.behavior = HitTestBehavior.opaque,
  });

  @override
  State<HookTapScale> createState() => _HookTapScaleState();
}

class _HookTapScaleState extends State<HookTapScale>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: const Duration(milliseconds: 160),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: widget.scaleDown).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.onTap == null && widget.onLongPress == null) return;
    if (widget.enableHaptic) {
      HookHaptics.tap();
    }
    if (!MediaQuery.disableAnimationsOf(context)) {
      _controller.forward();
    }
  }

  void _handleTapUp(TapUpDetails details) {
    if (_controller.status == AnimationStatus.forward ||
        _controller.status == AnimationStatus.completed) {
      _controller.reverse();
    }
  }

  void _handleTapCancel() {
    if (_controller.status == AnimationStatus.forward ||
        _controller.status == AnimationStatus.completed) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasAction = widget.onTap != null || widget.onLongPress != null;
    if (!hasAction) {
      return widget.child;
    }

    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: _handleTapDown,
      onTapUp: _handleTapUp,
      onTapCancel: _handleTapCancel,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _scaleAnimation,
        builder: (context, child) {
          return Transform.scale(scale: _scaleAnimation.value, child: child);
        },
        child: widget.child,
      ),
    );
  }
}
