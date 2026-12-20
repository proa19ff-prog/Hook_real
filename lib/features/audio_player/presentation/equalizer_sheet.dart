import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_icons.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../data/equalizer_controller.dart';
import 'equalizer_curve.dart';

Future<void> showEqualizerSheet(
  BuildContext context, {
  required HookTheme theme,
  required EqualizerController controller,
}) {
  if (HookBreakpoints.isDesktop(context)) {
    return showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (context) => Dialog(
        backgroundColor: theme.colors.raised,
        insetPadding: const EdgeInsets.all(40),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(HookRadius.lg),
          side: BorderSide(color: theme.colors.border),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: EqualizerSheet(
            theme: theme,
            controller: controller,
            asDialog: true,
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: theme.colors.surface,
    constraints: const BoxConstraints(maxWidth: 640),
    shape: RoundedRectangleBorder(
      borderRadius: HookRadius.sheet(theme.styling.borderRadius),
    ),
    builder: (context) => EqualizerSheet(theme: theme, controller: controller),
  );
}

List<double> _sampleAtAnchors(Map<double, double> gains) {
  final settings = EqualizerSettings(gains: gains);
  return [
    for (final anchor in EqualizerSettings.anchors) settings.gainAt(anchor),
  ];
}

/// A mixer in Hook's type and surface colours: a draggable response curve in
/// place of per-band sliders, built-in and listener-saved profiles, and the
/// output stage with a live view of the headroom reduction.
class EqualizerSheet extends StatelessWidget {
  final HookTheme theme;
  final EqualizerController controller;
  final bool asDialog;
  const EqualizerSheet({
    super.key,
    required this.theme,
    required this.controller,
    this.asDialog = false,
  });

  static const builtInPresets = [
    EqualizerPreset.flat,
    EqualizerPreset.bass,
    EqualizerPreset.vocal,
    EqualizerPreset.rock,
    EqualizerPreset.electronic,
    EqualizerPreset.soft,
    EqualizerPreset.speech,
    EqualizerPreset.night,
  ];

  static String presetLabel(AppLocalizations strings, EqualizerPreset preset) =>
      switch (preset) {
        EqualizerPreset.flat => strings.equalizerFlat,
        EqualizerPreset.bass => strings.equalizerBass,
        EqualizerPreset.vocal => strings.equalizerVocal,
        EqualizerPreset.rock => strings.equalizerRock,
        EqualizerPreset.electronic => strings.equalizerElectronic,
        EqualizerPreset.soft => strings.equalizerSoft,
        EqualizerPreset.speech => strings.equalizerSpeech,
        EqualizerPreset.night => strings.equalizerNight,
        EqualizerPreset.custom => strings.equalizerCustom,
      };

  static String frequencyLabel(double hz) => equalizerFrequencyLabel(hz);
  static String decibels(double db) => equalizerDecibels(db);

  EqualizerUserPreset? _activeUserPreset() {
    for (final preset in controller.settings.userPresets) {
      if (controller.isUserPresetActive(preset)) return preset;
    }
    return null;
  }

  Future<void> _savePreset(BuildContext context) async {
    final strings = AppLocalizations.of(context);
    final presets = controller.settings.userPresets;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _PresetNameDialog(
        theme: theme,
        title: strings.equalizerSavePreset,
        confirmLabel: strings.equalizerSavePreset,
        initialName: '',
        hint: strings.equalizerPresetName,
        existingNames: {for (final preset in presets) preset.name},
        allowReplace: true,
        atLimit: presets.length >= EqualizerSettings.maxUserPresets,
        duplicateNote: strings.equalizerPresetNameDuplicate,
        limitNote: strings.equalizerPresetLimit(
          EqualizerSettings.maxUserPresets,
        ),
        cancelLabel: strings.cancel,
      ),
    );
    if (name == null) return;
    controller.saveUserPreset(name);
    HookHaptics.impact();
  }

  Future<void> _editUserPreset(
    BuildContext context,
    EqualizerUserPreset preset,
  ) async {
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: colors.raised,
      shape: RoundedRectangleBorder(
        borderRadius: HookRadius.sheet(theme.styling.borderRadius),
      ),
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                HookSpace.xl,
                HookSpace.lg,
                HookSpace.xl,
                HookSpace.sm,
              ),
              child: Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: theme.styling.fontFamily,
                  fontSize: HookType.heading,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
            ),
            ListTile(
              key: const ValueKey('equalizer-rename-preset-action'),
              leading: Icon(HookIcons.edit, color: colors.textSecondary),
              title: Text(
                strings.equalizerRenamePreset,
                style: TextStyle(color: colors.textPrimary),
              ),
              onTap: () => Navigator.of(sheetContext).pop('rename'),
            ),
            ListTile(
              key: const ValueKey('equalizer-delete-preset-action'),
              leading: Icon(HookIcons.delete, color: colors.danger),
              title: Text(
                strings.delete,
                style: TextStyle(color: colors.danger),
              ),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: HookSpace.sm),
          ],
        ),
      ),
    );
    if (!context.mounted || action == null) return;
    if (action == 'rename') {
      final name = await showDialog<String>(
        context: context,
        builder: (_) => _PresetNameDialog(
          theme: theme,
          title: strings.equalizerRenamePreset,
          confirmLabel: strings.equalizerRenamePreset,
          initialName: preset.name,
          hint: strings.equalizerPresetName,
          existingNames: {
            for (final other in controller.settings.userPresets)
              if (other.name != preset.name) other.name,
          },
          allowReplace: false,
          atLimit: false,
          duplicateNote: strings.equalizerPresetNameDuplicate,
          limitNote: strings.equalizerPresetLimit(
            EqualizerSettings.maxUserPresets,
          ),
          cancelLabel: strings.cancel,
        ),
      );
      if (name != null && name != preset.name) {
        controller.renameUserPreset(preset.name, name);
      }
    } else if (action == 'delete') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: colors.surface,
          title: Text(
            strings.equalizerDeletePresetQuestion(preset.name),
            style: TextStyle(color: colors.textPrimary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(strings.cancel),
            ),
            FilledButton(
              key: const ValueKey('equalizer-delete-preset-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: colors.danger,
                foregroundColor: colors.onDanger,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(strings.delete),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        HookHaptics.warn();
        controller.deleteUserPreset(preset.name);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final settings = controller.settings;
        final hardware = controller.hardware;
        final ready = controller.status == EqualizerStatus.ready;
        final gains = controller.bandGains;
        final userPresets = settings.userPresets;
        final activeUser = ready ? _activeUserPreset() : null;
        // Very large text on a narrow phone leaves no room for a labelled
        // save action beside the section title; the icon keeps it reachable.
        final compact = MediaQuery.textScalerOf(context).scale(HookType.label) > 20;
        final hintStyle = TextStyle(
          color: colors.textSecondary,
          fontSize: HookType.bodySmall,
          height: 1.4,
        );
        final content = Theme(
          data: Theme.of(context).copyWith(
            colorScheme: Theme.of(context).colorScheme.copyWith(
              surface: asDialog ? colors.raised : colors.surface,
              onSurface: colors.textPrimary,
              primary: colors.accent,
              onSurfaceVariant: colors.textSecondary,
            ),
          ),
          child: DefaultTextStyle(
            style: TextStyle(
              color: colors.textPrimary,
              fontFamily: theme.styling.fontFamily,
              fontSize: HookType.body,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        strings.equalizer,
                        style: TextStyle(
                          fontFamily: theme.styling.fontFamily,
                          fontSize: HookType.title,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    if (ready && settings.enabled) ...[
                      _CompareButton(
                        theme: theme,
                        bypassed: controller.bypassed,
                        onChanged: controller.setBypass,
                      ),
                      const SizedBox(width: HookSpace.xs),
                    ],
                    IconButton(
                      tooltip: MaterialLocalizations.of(
                        context,
                      ).closeButtonTooltip,
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(HookIcons.close, color: colors.textSecondary),
                    ),
                  ],
                ),
                SwitchListTile.adaptive(
                  key: const ValueKey('equalizer-enabled-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    strings.equalizerEnabled,
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: HookSpace.xs),
                    child: Text(strings.equalizerLive, style: hintStyle),
                  ),
                  value: settings.enabled && ready,
                  onChanged: ready ? controller.setEnabled : null,
                ),
                if (!ready)
                  _StatusCard(
                    theme: theme,
                    icon: controller.status == EqualizerStatus.failed
                        ? HookIcons.warning
                        : HookIcons.info,
                    message: switch (controller.status) {
                      EqualizerStatus.unsupported =>
                        strings.equalizerUnsupported,
                      EqualizerStatus.failed => strings.equalizerFailed,
                      _ => strings.equalizerWaiting,
                    },
                    actionLabel: controller.status == EqualizerStatus.failed
                        ? strings.equalizerRetry
                        : null,
                    onAction: controller.retry,
                  )
                else ...[
                  if (!settings.enabled)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: HookSpace.xs,
                        bottom: HookSpace.xs,
                      ),
                      child: Text(strings.equalizerDisabledHint, style: hintStyle),
                    ),
                  const SizedBox(height: HookSpace.md),
                  Row(
                    children: [
                      Expanded(child: _SectionLabel(strings.equalizerBands)),
                      TextButton(
                        key: const ValueKey('equalizer-reset'),
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: HookSpace.md,
                            vertical: HookSpace.xs,
                          ),
                          visualDensity: VisualDensity.compact,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: TextStyle(
                            fontFamily: theme.styling.fontFamily,
                            fontSize: HookType.label,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: controller.reset,
                        child: Text(strings.reset),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: HookSpace.md),
                    child: Text(strings.equalizerCurveHint, style: hintStyle),
                  ),
                  Container(
                    key: const ValueKey('equalizer-curve-card'),
                    decoration: BoxDecoration(
                      color: colors.background,
                      borderRadius: HookRadius.mdAll,
                      border: Border.all(color: colors.border),
                    ),
                    child: EqualizerCurveEditor(
                      key: const ValueKey('equalizer-curve'),
                      theme: theme,
                      hardware: hardware!,
                      gains: gains,
                      onBandChanged: controller.setBand,
                    ),
                  ),
                  const SizedBox(height: HookSpace.xl),
                  _SectionLabel(strings.equalizerPresets),
                  const SizedBox(height: HookSpace.sm),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    child: Row(
                      children: [
                        for (final preset in builtInPresets) ...[
                          _PresetChip(
                            key: ValueKey('equalizer-preset-${preset.name}'),
                            theme: theme,
                            label: presetLabel(strings, preset),
                            curve: EqualizerSettings.curveFor(preset),
                            selected: settings.preset == preset,
                            onTap: () {
                              HookHaptics.tap();
                              controller.setPreset(preset);
                            },
                          ),
                          const SizedBox(width: HookSpace.sm),
                        ],
                        if (settings.preset == EqualizerPreset.custom &&
                            activeUser == null) ...[
                          _PresetChip(
                            key: const ValueKey('equalizer-preset-custom'),
                            theme: theme,
                            label: strings.equalizerCustom,
                            curve: _sampleAtAnchors(settings.gains),
                            selected: true,
                          ),
                          const SizedBox(width: HookSpace.sm),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: HookSpace.xl),
                  Row(
                    children: [
                      Expanded(child: _SectionLabel(strings.equalizerMyPresets)),
                      if (compact)
                        IconButton(
                          key: const ValueKey('equalizer-save-preset'),
                          tooltip: strings.equalizerSavePreset,
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _savePreset(context),
                          icon: Icon(HookIcons.add, color: colors.accent),
                        )
                      else
                        TextButton.icon(
                          key: const ValueKey('equalizer-save-preset'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(
                              horizontal: HookSpace.sm,
                              vertical: HookSpace.xs,
                            ),
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            textStyle: TextStyle(
                              fontFamily: theme.styling.fontFamily,
                              fontSize: HookType.label,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () => _savePreset(context),
                          icon: const Icon(HookIcons.add, size: 16),
                          label: Text(strings.equalizerSavePreset),
                        ),
                    ],
                  ),
                  if (userPresets.isNotEmpty) ...[
                    const SizedBox(height: HookSpace.sm),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      clipBehavior: Clip.none,
                      child: Row(
                        children: [
                          for (final preset in userPresets) ...[
                            _PresetChip(
                              key: ValueKey(
                                'equalizer-user-preset-${preset.name}',
                              ),
                              theme: theme,
                              label: preset.name,
                              curve: _sampleAtAnchors(preset.gains),
                              selected: activeUser?.name == preset.name,
                              onTap: () {
                                HookHaptics.tap();
                                controller.applyUserPreset(preset);
                              },
                              onLongPress: () =>
                                  _editUserPreset(context, preset),
                              onSecondaryTap: () =>
                                  _editUserPreset(context, preset),
                            ),
                            const SizedBox(width: HookSpace.sm),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (userPresets.length >=
                      EqualizerSettings.maxUserPresets)
                    Padding(
                      padding: const EdgeInsets.only(top: HookSpace.sm),
                      child: Text(
                        strings.equalizerPresetLimit(
                          EqualizerSettings.maxUserPresets,
                        ),
                        style: hintStyle,
                      ),
                    ),
                  const SizedBox(height: HookSpace.xl),
                  _SectionLabel(strings.equalizerOutput),
                  const SizedBox(height: HookSpace.sm),
                  _ValueSlider(
                    label: strings.equalizerBassBoost,
                    formattedValue: '${(settings.bass * 100).round()}%',
                    value: settings.bass,
                    min: 0,
                    max: 1,
                    divisions: 20,
                    onChanged: hardware.bassSupported
                        ? controller.setBass
                        : null,
                  ),
                  if (!hardware.bassSupported)
                    Padding(
                      padding: const EdgeInsets.only(top: HookSpace.xs),
                      child: Text(
                        strings.equalizerBassUnsupported,
                        style: hintStyle,
                      ),
                    ),
                  const SizedBox(height: HookSpace.sm),
                  _ValueSlider(
                    label: strings.equalizerPreamp,
                    formattedValue: decibels(settings.preampDb),
                    value: settings.preampDb,
                    min: -12,
                    max: 0,
                    divisions: 24,
                    onChanged: controller.setPreamp,
                  ),
                  SwitchListTile.adaptive(
                    key: const ValueKey('equalizer-headroom-switch'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      strings.equalizerHeadroom,
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        strings.equalizerHeadroomDescription,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: HookType.bodySmall,
                          height: 1.45,
                        ),
                      ),
                    ),
                    value: settings.autoHeadroom,
                    onChanged: controller.setAutoHeadroom,
                  ),
                  const SizedBox(height: HookSpace.xs),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Icon(
                          HookIcons.info,
                          size: 15,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: HookSpace.sm),
                      Expanded(
                        child: Text(
                          strings.equalizerReduction(
                            decibels(controller.projectedAttenuationDb),
                          ),
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: HookType.bodySmall,
                            height: 1.4,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
        if (asDialog) {
          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.86,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                HookSpace.xxl,
                HookSpace.xl,
                HookSpace.xxl,
                HookSpace.xxl,
              ),
              child: content,
            ),
          );
        }
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.86,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                HookSpace.xxl,
                HookSpace.lg,
                HookSpace.xxl,
                HookSpace.xxl,
              ),
              child: content,
            ),
          ),
        );
      },
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: HookType.body,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
  );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.theme,
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final HookTheme theme;
  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return Container(
      padding: const EdgeInsets.all(HookSpace.lg),
      decoration: BoxDecoration(
        color: colors.background,
        borderRadius: HookRadius.mdAll,
        border: Border.all(color: colors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.textSecondary),
          const SizedBox(width: HookSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: HookType.bodySmall,
                    height: 1.45,
                  ),
                ),
                if (actionLabel != null && onAction != null)
                  Padding(
                    padding: const EdgeInsets.only(top: HookSpace.xs),
                    child: TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: HookSpace.sm,
                        ),
                        minimumSize: const Size(0, 36),
                        visualDensity: VisualDensity.compact,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: TextStyle(
                          fontFamily: theme.styling.fontFamily,
                          fontSize: HookType.label,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      onPressed: onAction,
                      child: Text(actionLabel!),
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

/// Press-and-hold A/B: the raw pointer listener reacts on touch-down instead
/// of waiting for the tap recogniser's press delay, and a drag or a sheet
/// dismissal can never leave the bypass stuck on.
class _CompareButton extends StatefulWidget {
  const _CompareButton({
    required this.theme,
    required this.bypassed,
    required this.onChanged,
  });

  final HookTheme theme;
  final bool bypassed;
  final ValueChanged<bool> onChanged;

  @override
  State<_CompareButton> createState() => _CompareButtonState();
}

class _CompareButtonState extends State<_CompareButton> {
  int? _pointer;
  Offset? _downPosition;
  Timer? _semanticRelease;
  bool _held = false;

  void _press() {
    _semanticRelease?.cancel();
    if (_held) return;
    _held = true;
    HookHaptics.tap();
    widget.onChanged(true);
  }

  void _release() {
    _semanticRelease?.cancel();
    _pointer = null;
    _downPosition = null;
    if (!_held) return;
    _held = false;
    widget.onChanged(false);
  }

  void _semanticTap() {
    _press();
    _semanticRelease?.cancel();
    _semanticRelease = Timer(const Duration(milliseconds: 1500), _release);
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _downPosition = event.position;
    _press();
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final start = _downPosition;
    if (start != null && (event.position - start).distance > 12) _release();
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer == _pointer) _release();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _pointer) _release();
  }

  @override
  void didUpdateWidget(covariant _CompareButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The controller resets bypass when processing is switched off.
    if (_held && oldWidget.bypassed && !widget.bypassed) _held = false;
  }

  @override
  void dispose() {
    _semanticRelease?.cancel();
    if (_held) {
      _held = false;
      final onChanged = widget.onChanged;
      scheduleMicrotask(() => onChanged(false));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    final colors = widget.theme.colors;
    final bypassed = widget.bypassed;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final compact = MediaQuery.textScalerOf(context).scale(HookType.label) > 20;
    final foreground = bypassed ? colors.onAccent : colors.textPrimary;
    return Tooltip(
      message: strings.equalizerCompareHint,
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        container: true,
        button: true,
        toggled: bypassed,
        label: strings.equalizerCompare,
        hint: strings.equalizerCompareHint,
        onTap: _semanticTap,
        child: Listener(
          key: const ValueKey('equalizer-compare-button'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: AnimatedContainer(
            duration: reduced ? Duration.zero : HookMotion.fast,
            curve: HookMotion.standard,
            constraints: const BoxConstraints(minHeight: 36),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? HookSpace.sm : HookSpace.md,
            ),
            decoration: ShapeDecoration(
              color: bypassed ? colors.accent : Colors.transparent,
              shape: StadiumBorder(
                side: BorderSide(
                  color: bypassed ? colors.accent : colors.border,
                ),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(HookIcons.waveform, size: 15, color: foreground),
                if (!compact) ...[
                  const SizedBox(width: 6),
                  Text(
                    strings.equalizerCompare,
                    style: TextStyle(
                      fontFamily: widget.theme.styling.fontFamily,
                      fontSize: HookType.label,
                      fontWeight: FontWeight.w600,
                      color: foreground,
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
}

class _PresetChip extends StatelessWidget {
  const _PresetChip({
    super.key,
    required this.theme,
    required this.label,
    required this.curve,
    required this.selected,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
  });

  final HookTheme theme;
  final String label;
  final List<double> curve;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return Semantics(
      button: true,
      selected: selected,
      child: Container(
        decoration: ShapeDecoration(
          color: selected ? colors.accent : colors.background,
          shape: StadiumBorder(
            side: BorderSide(color: selected ? colors.accent : colors.border),
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            onLongPress: onLongPress,
            onSecondaryTap: onSecondaryTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: HookSpace.md),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CustomPaint(
                      size: const Size(30, 14),
                      painter: _SparkPainter(
                        curve: curve,
                        color: selected ? colors.onAccent : colors.accent,
                      ),
                    ),
                    const SizedBox(width: HookSpace.sm),
                    Text(
                      label,
                      style: TextStyle(
                        fontFamily: theme.styling.fontFamily,
                        fontSize: HookType.label,
                        fontWeight: FontWeight.w600,
                        color: selected ? colors.onAccent : colors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter({required this.curve, required this.color});
  final List<double> curve;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (curve.isEmpty) return;
    var maxAbs = 1.0;
    for (final value in curve) {
      maxAbs = math.max(maxAbs, value.abs());
    }
    final scale = math.max(6.0, maxAbs);
    final mid = size.height / 2;
    final amplitude = math.max(0.0, size.height / 2 - 1.0);
    final path = Path();
    for (var i = 0; i < curve.length; i++) {
      final x = curve.length == 1
          ? size.width / 2
          : i / (curve.length - 1) * size.width;
      final y = mid - (curve[i] / scale) * amplitude;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _SparkPainter oldDelegate) {
    if (oldDelegate.color != color ||
        oldDelegate.curve.length != curve.length) {
      return true;
    }
    for (var i = 0; i < curve.length; i++) {
      if (oldDelegate.curve[i] != curve[i]) return true;
    }
    return false;
  }
}

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog({
    required this.theme,
    required this.title,
    required this.confirmLabel,
    required this.initialName,
    required this.hint,
    required this.existingNames,
    required this.allowReplace,
    required this.atLimit,
    required this.duplicateNote,
    required this.limitNote,
    required this.cancelLabel,
  });

  final HookTheme theme;
  final String title;
  final String confirmLabel;
  final String initialName;
  final String hint;
  final Set<String> existingNames;
  final bool allowReplace;
  final bool atLimit;
  final String duplicateNote;
  final String limitNote;
  final String cancelLabel;

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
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

  void _submit(String clean) => Navigator.of(context).pop(clean);

  @override
  Widget build(BuildContext context) {
    final colors = widget.theme.colors;
    final clean = _controller.text.trim();
    final taken = widget.existingNames.contains(clean);
    final duplicateBlocked = taken && !widget.allowReplace;
    final replaces = taken && widget.allowReplace;
    final overLimit = widget.atLimit && !taken;
    final valid =
        clean.isNotEmpty &&
        clean.length <= EqualizerSettings.maxPresetNameLength &&
        !duplicateBlocked &&
        !overLimit;
    return AlertDialog(
      backgroundColor: colors.surface,
      title: Text(
        widget.title,
        style: TextStyle(color: colors.textPrimary),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('equalizer-preset-name-field'),
            controller: _controller,
            autofocus: true,
            maxLength: EqualizerSettings.maxPresetNameLength,
            style: TextStyle(color: colors.textPrimary),
            decoration: InputDecoration(hintText: widget.hint),
            onChanged: (_) => setState(() {}),
            onSubmitted: valid ? _submit : null,
          ),
          if (replaces)
            Padding(
              padding: const EdgeInsets.only(top: HookSpace.xs),
              child: Text(
                widget.duplicateNote,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: HookType.bodySmall,
                  height: 1.4,
                ),
              ),
            ),
          if (duplicateBlocked)
            Padding(
              padding: const EdgeInsets.only(top: HookSpace.xs),
              child: Text(
                widget.duplicateNote,
                style: TextStyle(
                  color: colors.danger,
                  fontSize: HookType.bodySmall,
                  height: 1.4,
                ),
              ),
            ),
          if (overLimit)
            Padding(
              padding: const EdgeInsets.only(top: HookSpace.xs),
              child: Text(
                widget.limitNote,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: HookType.bodySmall,
                  height: 1.4,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(widget.cancelLabel),
        ),
        FilledButton(
          key: const ValueKey('equalizer-preset-save-confirm'),
          onPressed: valid ? () => _submit(clean) : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _ValueSlider extends StatelessWidget {
  final String label;
  final String formattedValue;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double>? onChanged;
  const _ValueSlider({
    required this.label,
    required this.formattedValue,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            formattedValue,
            style: const TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
      Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: formattedValue,
        semanticFormatterCallback: (value) =>
            '$label: ${max == 1 ? '${(value * 100).round()}%' : EqualizerSheet.decibels(value)}',
        onChanged: onChanged,
      ),
    ],
  );
}
