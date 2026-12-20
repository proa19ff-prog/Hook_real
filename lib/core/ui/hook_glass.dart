import 'dart:io' show Platform;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../../features/theme_engine/domain/hook_theme.dart';
import 'hook_tap_scale.dart';
import 'hook_tokens.dart';

/// BitChord-inspired liquid glass surface: translucent backdrop blur, a subtle
/// theme-aware tint, and a directional specular rim highlight.
class HookGlassContainer extends StatelessWidget {
  const HookGlassContainer({
    super.key,
    required this.theme,
    required this.child,
    this.borderRadius = HookRadius.lgAll,
    this.padding,
    this.margin,
    this.blurSigma = 22,
    this.tintOpacity,
    this.fillColor,
    this.borderColor,
    this.showShadow = false,
  });

  final HookTheme theme;
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double blurSigma;
  final double? tintOpacity;
  final Color? fillColor;
  final Color? borderColor;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final isLight = !theme.isDark;
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    final isCompactMobile =
        MediaQuery.sizeOf(context).width < HookBreakpoints.medium ||
        Platform.isAndroid ||
        Platform.isIOS;
    // Heavy BackdropFilter passes choke budget mobile GPUs during scroll;
    // cap live blur sigma on phones while keeping desktop full-fidelity.
    final rawBlur = disableMotion ? 0.0 : blurSigma;
    final effectiveBlur =
        isCompactMobile ? rawBlur.clamp(0.0, 10.0).toDouble() : rawBlur;
    final baseFill =
        fillColor ??
        (isLight
            ? const Color(0xFFF8F8FA).withValues(
                alpha: tintOpacity ?? (effectiveBlur <= 0.5 ? 0.88 : 0.78),
              )
            : Color.alphaBlend(
                theme.colors.surface.withValues(alpha: 0.78),
                Colors.black,
              ).withValues(
                alpha: tintOpacity ?? (effectiveBlur <= 0.5 ? 0.84 : 0.72),
              ));
    final rimColor =
        borderColor ??
        (isLight
            ? Colors.black.withValues(alpha: 0.09)
            : Colors.white.withValues(alpha: 0.14));

    Widget surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isLight
              ? [
                  Color.alphaBlend(Colors.white.withValues(alpha: 0.28), baseFill),
                  Color.alphaBlend(Colors.white.withValues(alpha: 0.04), baseFill),
                ]
              : [
                  Color.alphaBlend(Colors.white.withValues(alpha: 0.055), baseFill),
                  baseFill,
                ],
        ),
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(color: rimColor, width: 0.75),
      ),
      child: child,
    );

    if (effectiveBlur > 0.5) {
      surface = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: effectiveBlur, sigmaY: effectiveBlur),
        child: surface,
      );
    }

    final clipped = ClipRRect(borderRadius: borderRadius, child: surface);

    if (!showShadow && margin == null) return clipped;
    return Container(
      margin: margin,
      decoration: showShadow
          ? BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isLight ? 0.12 : 0.34),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            )
          : null,
      child: clipped,
    );
  }
}

/// Circular translucent glass action button, matching BitChord's floating top
/// and player-row discs while staying comfortably tappable (48x48 hit target).
class HookGlassCircleButton extends StatelessWidget {
  const HookGlassCircleButton({
    super.key,
    this.icon,
    this.child,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.fillColor,
    this.borderColor,
    this.iconSize = 20,
    this.diameter = 42,
    this.isLightBackdrop = false,
  }) : assert(icon != null || child != null);

  final IconData? icon;
  final Widget? child;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final Color? fillColor;
  final Color? borderColor;
  final double iconSize;
  final double diameter;
  final bool isLightBackdrop;

  @override
  Widget build(BuildContext context) {
    final fg =
        color ?? (isLightBackdrop ? const Color(0xFF141419) : Colors.white);
    final fill =
        fillColor ??
        (isLightBackdrop
            ? Colors.black.withValues(alpha: 0.07)
            : Colors.white.withValues(alpha: 0.13));
    final rim =
        borderColor ??
        (isLightBackdrop
            ? Colors.black.withValues(alpha: 0.10)
            : Colors.white.withValues(alpha: 0.16));

    final button = HookTapScale(
      scaleDown: 0.9,
      onTap: onPressed,
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: Border.all(color: rim, width: 0.75),
            ),
            child: child ?? Icon(icon, size: iconSize, color: fg),
          ),
        ),
      ),
    );

    if (tooltip == null || tooltip!.isEmpty) return button;
    return Tooltip(message: tooltip!, child: button);
  }
}

/// Sleek BitChord-style thin rounded track for Flutter [Slider] widgets,
/// keeping native accessibility and drag behavior without bulky Material thumbs.
class HookThinTrackShape extends RoundedRectSliderTrackShape {
  const HookThinTrackShape({this.activeBoost = 0});

  final double activeBoost;

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final trackHeight = (sliderTheme.trackHeight ?? 4) + activeBoost;
    final trackLeft = offset.dx;
    final trackTop = offset.dy + (parentBox.size.height - trackHeight) / 2;
    final trackWidth = parentBox.size.width;
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }
}
