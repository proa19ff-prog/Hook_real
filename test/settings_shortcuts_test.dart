import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/core/ui/hook_haptics.dart';
import 'package:hook/features/account/account_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/settings/presentation/settings_screen.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late LocalStorageService storage;
  late HookTheme theme;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
    theme = HookTheme.fromJson({});
  });

  tearDown(() => AccountService.configuredForTesting = true);

  Future<void> pumpSettings(
    WidgetTester tester, {
    double width = 320,
    double scale = 1,
  }) async {
    // The account section talks to Supabase, which no widget test initialises.
    AccountService.configuredForTesting = false;
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [localStorageServiceProvider.overrideWithValue(storage)],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the shortcut reference fits a narrow screen at large text', (
    tester,
  ) async {
    await pumpSettings(tester, scale: 2);
    await tester.scrollUntilVisible(
      find.text('M'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Space'), findsOneWidget);
    expect(find.text('Ctrl + ↑  ↓'), findsOneWidget);
    expect(find.text('M'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the shortcut rows spell out the muted key combination', (
    tester,
  ) async {
    await pumpSettings(tester);
    await tester.scrollUntilVisible(
      find.text('M'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Горячие клавиши'), findsOneWidget);
    expect(find.text('Ctrl + ←  →'), findsOneWidget);
    expect(find.text('Ctrl + ↑  ↓'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('playback switches persist and reach the statics they drive', (
    tester,
  ) async {
    await pumpSettings(tester);

    final haptics = find.byKey(const ValueKey('haptics-setting'));
    await tester.scrollUntilVisible(
      haptics,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(HookHaptics.enabled, isTrue);
    await tester.tap(haptics);
    await tester.pumpAndSettle();
    expect(storage.getHapticsEnabled(), isFalse);
    expect(HookHaptics.enabled, isFalse);

    final prefetch = find.byKey(const ValueKey('background-prefetch-setting'));
    await tester.scrollUntilVisible(
      prefetch,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(AudioPlayerService.prefetchEnabled, isTrue);
    await tester.tap(prefetch);
    await tester.pumpAndSettle();
    expect(storage.getBackgroundPrefetch(), isFalse);
    expect(AudioPlayerService.prefetchEnabled, isFalse);

    final motion = find.byKey(const ValueKey('reduce-motion-setting'));
    await tester.scrollUntilVisible(
      motion,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(motion);
    await tester.pumpAndSettle();
    expect(storage.getReduceMotion(), isTrue);
    expect(tester.takeException(), isNull);

    // Leave the statics as the rest of the suite expects them.
    HookHaptics.enabled = true;
    AudioPlayerService.prefetchEnabled = true;
  });

  testWidgets('the server resolver and cookie controls are gone from settings', (
    tester,
  ) async {
    await pumpSettings(tester);

    final accountTile = find.byKey(
      const ValueKey('youtube-account-general-settings'),
    );
    await tester.scrollUntilVisible(
      accountTile,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(accountTile, findsOneWidget);
    expect(find.byKey(const ValueKey('remote-resolver-setting')), findsNothing);
    expect(find.byKey(const ValueKey('cookie-status-subtitle')), findsNothing);
    expect(find.text('Резолвер-сервер'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('lyrics performer, sections, and auto-intro switches persist cleanly', (
    tester,
  ) async {
    await pumpSettings(tester);

    Future<void> toggleKey(String key) async {
      final finder = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    expect(storage.getLyricsShowPerformers(), isTrue);
    expect(storage.getLyricsShowSections(), isTrue);
    expect(storage.getLyricsAutoIntroOffset(), isTrue);

    await toggleKey('lyrics-show-performers-setting');
    await toggleKey('lyrics-show-sections-setting');
    await toggleKey('lyrics-auto-intro-setting');

    expect(storage.getLyricsShowPerformers(), isFalse);
    expect(storage.getLyricsShowSections(), isFalse);
    expect(storage.getLyricsAutoIntroOffset(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('default lyrics service setting persists chosen backend', (
    tester,
  ) async {
    await pumpSettings(tester);
    expect(storage.getLyricsDefaultSource(), 'auto');

    final settingRow = find.byKey(
      const ValueKey('lyrics-default-source-setting'),
    );
    await tester.scrollUntilVisible(
      settingRow,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(settingRow);
    await tester.pumpAndSettle();

    await tester.tap(
      find.byKey(const ValueKey('lyrics-source-option-netease')),
    );
    await tester.pumpAndSettle();

    expect(storage.getLyricsDefaultSource(), 'netease');
    expect(find.text('NetEase'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
