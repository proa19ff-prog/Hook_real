import 'package:flutter/material.dart';

import '../../features/theme_engine/domain/hook_theme.dart';
import 'hook_tokens.dart';

/// Compact section header following the Hook spacing & typography grid.
class HookSectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;
  final HookColors colors;
  final EdgeInsetsGeometry padding;

  const HookSectionHeader({
    super.key,
    required this.title,
    required this.colors,
    this.actionLabel,
    this.onAction,
    this.padding = const EdgeInsets.fromLTRB(
      HookSpace.xl,
      HookSpace.lg,
      HookSpace.xl,
      HookSpace.sm,
    ),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.textSecondary,
                fontSize: HookType.caption,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: colors.primary,
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: HookSpace.sm),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                actionLabel!,
                style: const TextStyle(
                  fontSize: HookType.label,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Centered empty / unavailable state used across library, search, and sheets.
class HookEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final HookColors colors;

  const HookEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.colors,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: HookSpace.xxl,
          vertical: HookSpace.xxxl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 40,
              color: colors.textSecondary.withValues(alpha: 0.45),
            ),
            const SizedBox(height: HookSpace.md),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: HookType.heading,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: HookSpace.xs),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: HookType.bodySmall,
                  height: 1.4,
                ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: HookSpace.lg),
              FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class HookActionItem {
  final IconData icon;
  final String label;
  final String? subtitle;
  final Color? color;
  final bool busy;
  final VoidCallback onTap;

  const HookActionItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.color,
    this.busy = false,
  });
}

class HookActionGroup {
  final String? title;
  final List<HookActionItem> items;

  const HookActionGroup({this.title, required this.items});
}

/// Presents a compact, scrollable, grouped bottom sheet using [HookActionSheetBody].
Future<void> showHookActionSheet({
  required BuildContext context,
  required HookColors colors,
  required Widget Function(BuildContext sheetContext) headerBuilder,
  required List<HookActionGroup> Function(BuildContext sheetContext)
  groupsBuilder,
}) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: colors.surface,
    isScrollControlled: true,
    useSafeArea: true,
    // The sheet body draws its own handle; the theme default would double it.
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(HookRadius.lg)),
    ),
    builder: (sheetContext) => HookActionSheetBody(
      colors: colors,
      header: headerBuilder(sheetContext),
      groups: groupsBuilder(sheetContext),
    ),
  );
}

/// Reusable scrollable grouped action-sheet body with drag handle, grouped
/// rounded surfaces, and >=48 dp touch rows.
class HookActionSheetBody extends StatelessWidget {
  final HookColors colors;
  final Widget header;
  final List<HookActionGroup> groups;

  const HookActionSheetBody({
    super.key,
    required this.colors,
    required this.header,
    required this.groups,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.82,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            HookSpace.lg,
            HookSpace.sm + 2,
            HookSpace.lg,
            HookSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 34,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.textSecondary.withValues(alpha: 0.35),
                    borderRadius: HookRadius.pillAll,
                  ),
                ),
              ),
              const SizedBox(height: HookSpace.md),
              header,
              const SizedBox(height: HookSpace.sm),
              for (final group in groups)
                if (group.items.isNotEmpty) ...[
                  if (group.title != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        HookSpace.xs,
                        HookSpace.sm,
                        HookSpace.xs,
                        HookSpace.xs,
                      ),
                      child: Text(
                        group.title!.toUpperCase(),
                        style: TextStyle(
                          color: colors.textSecondary.withValues(alpha: 0.72),
                          fontSize: HookType.caption,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                  Container(
                    margin: const EdgeInsets.only(bottom: HookSpace.sm),
                    decoration: BoxDecoration(
                      color: colors.background.withValues(alpha: 0.35),
                      borderRadius: HookRadius.smAll,
                      border: Border.all(
                        color: colors.border.withValues(alpha: 0.25),
                        width: 0.7,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < group.items.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.5,
                              color: colors.border.withValues(alpha: 0.22),
                            ),
                          _HookActionRow(
                            item: group.items[i],
                            colors: colors,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HookActionRow extends StatelessWidget {
  final HookActionItem item;
  final HookColors colors;

  const _HookActionRow({required this.item, required this.colors});

  @override
  Widget build(BuildContext context) {
    final tint = item.color ?? colors.textPrimary;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: HookRadius.smAll,
        onTap: item.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: HookSpace.md,
              vertical: HookSpace.sm + 2,
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: item.busy
                      ? Padding(
                          padding: const EdgeInsets.all(2),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.accent,
                          ),
                        )
                      : Icon(item.icon, size: 20, color: tint),
                ),
                const SizedBox(width: HookSpace.md),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(
                      color: tint,
                      fontSize: HookType.body,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (item.subtitle != null)
                  Text(
                    item.subtitle!,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: HookType.label,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
