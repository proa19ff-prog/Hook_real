import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/localization/locale_provider.dart';
import '../../../core/localization/supported_languages.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../audio_player/presentation/player_state_provider.dart';
import '../../theme_engine/domain/hook_theme.dart';
import '../../theme_engine/presentation/dynamic_shader_background.dart';
import '../onboarding_provider.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  void _selectLanguage(String code) {
    ref.read(localeProvider.notifier).select(code);
  }

  Future<void> _finish() async {
    await ref.read(onboardingProvider.notifier).complete();
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(themeProvider);
    final strings = AppLocalizations.of(context);
    final colors = theme.colors;
    final selectedCode = ref.watch(localeProvider)?.languageCode;

    return Theme(
      data: theme.toThemeData(),
      child: Scaffold(
        backgroundColor: colors.background,
        body: DynamicShaderBackground(
          theme: theme,
          child: SafeArea(
            child: Stack(
              children: [
                Column(
                  children: [
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(24, 60, 24, 16),
                        children: [
                          Image.asset('assets/icons/app_mark.png', height: 68),
                          const SizedBox(height: 16),
                          Text(
                            strings.onboardingWelcomeTitle,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: HookType.display - 2,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            strings.onboardingWelcomeCaption,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: colors.textSecondary,
                              fontSize: HookType.body,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            key: const ValueKey('onboarding-language-grid'),
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.center,
                            children: [
                              for (final (code, name) in supportedLanguages)
                                _LanguageChip(
                                  theme: theme,
                                  code: code,
                                  name: name,
                                  selected: selectedCode == code,
                                  onSelect: () => _selectLanguage(code),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                      child: FilledButton(
                        key: const ValueKey('onboarding-finish'),
                        onPressed: _finish,
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.accent,
                          foregroundColor: colors.onAccent,
                          minimumSize: const Size.fromHeight(52),
                          shape: RoundedRectangleBorder(
                            borderRadius: HookRadius.mdAll,
                          ),
                        ),
                        child: Text(
                          strings.onboardingStart,
                          style: const TextStyle(
                            fontSize: HookType.body,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Positioned(
                  top: 0,
                  right: 0,
                  child: TextButton(
                    key: const ValueKey('onboarding-skip'),
                    onPressed: _finish,
                    style: TextButton.styleFrom(
                      foregroundColor: colors.textSecondary,
                    ),
                    child: Text(strings.onboardingSkip),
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

class _LanguageChip extends StatelessWidget {
  const _LanguageChip({
    required this.theme,
    required this.code,
    required this.name,
    required this.selected,
    required this.onSelect,
  });

  final HookTheme theme;
  final String code;
  final String name;
  final bool selected;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = theme.colors;
    return ChoiceChip(
      key: ValueKey('onboarding-language-$code'),
      label: Text(name),
      selected: selected,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      onSelected: (_) => onSelect(),
      selectedColor: colors.accent,
      backgroundColor: colors.surface,
      side: BorderSide(
        color: selected ? colors.accent : colors.accent.withValues(alpha: 0.3),
      ),
      labelStyle: TextStyle(
        color: selected ? colors.onAccent : colors.textPrimary,
        fontSize: HookType.body,
        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
      ),
    );
  }
}
