import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/data/equalizer_controller.dart';
import 'package:hook/features/audio_player/presentation/equalizer_sheet.dart';
import 'package:hook/features/audio_player/presentation/playback_controls.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Backend implements EqualizerBackend {
  bool available = true;
  bool failApply = false;
  final sessions = <int>[];
  List<double> gains = [];
  bool enabled = false;
  double bass = 0;
  int released = 0;
  @override
  bool get supported => available;
  @override
  Future<EqualizerHardware> attach(int id) async {
    sessions.add(id);
    return const EqualizerHardware(
      bands: [
        EqualizerBand(60),
        EqualizerBand(230),
        EqualizerBand(910),
        EqualizerBand(3600),
        EqualizerBand(14000),
      ],
      minDb: -15,
      maxDb: 15,
      bassSupported: true,
    );
  }

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    required double bass,
  }) async {
    if (failApply) throw StateError('No audio effect control');
    this.enabled = enabled;
    this.gains = gains;
    this.bass = bass;
  }

  @override
  Future<void> release() async {
    released++;
    enabled = false;
  }
}

class _Audio extends Fake implements AudioPlayerService {
  @override
  final EqualizerController equalizer;
  _Audio(this.equalizer);
  @override
  PlayerLoopMode get loopMode => PlayerLoopMode.off;
}

HookTheme _theme() => HookTheme.fromJson({
  'colors': {
    'background': '#000000',
    'surface': '#151515',
    'accent': '#00CEC9',
  },
});

Future<void> _capture(GlobalKey key, String name) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 2);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  await Directory('build/equalizer-preview').create(recursive: true);
  await File(
    'build/equalizer-preview/$name.png',
  ).writeAsBytes(bytes!.buffer.asUint8List());
  image.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Backend backend;
  late EqualizerController controller;
  late List<double> volumes;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    backend = _Backend();
    controller = EqualizerController(backend: backend);
    volumes = [];
  });
  tearDown(() => controller.dispose());

  Future<void> bind({int? session = 17}) => controller.bind(
    sessionIds: const Stream.empty(),
    initialSessionId: session,
    writeVolume: (value) async {
      volumes.add(value);
    },
  );

  test('presets interpolate in log-frequency and settings survive JSON', () {
    final settings = const EqualizerSettings(
      enabled: true,
    ).withPreset(EqualizerPreset.bass);
    expect(settings.gainAt(60), 6);
    expect(settings.gainAt(math.sqrt(60 * 230)), closeTo(4.5, 0.001));
    final restored = EqualizerSettings.fromJson(
      jsonDecode(jsonEncode(settings.toJson())),
    );
    expect(restored.enabled, isTrue);
    expect(restored.preset, EqualizerPreset.bass);
    expect(restored.gainAt(230), 3);
  });

  test('speech and night presets shape the curve and keep bass', () async {
    await bind();
    expect(EqualizerSettings.curveFor(EqualizerPreset.speech), [
      -4.0,
      -2.0,
      1.0,
      3.0,
      2.0,
    ]);
    expect(EqualizerSettings.curveFor(EqualizerPreset.night), [
      3.0,
      2.0,
      0.0,
      -2.0,
      -4.0,
    ]);
    controller.setEnabled(true);
    controller.setBass(0.5);
    controller.setPreset(EqualizerPreset.speech);
    await controller.flush();
    expect(backend.gains, [-4, -2, 1, 3, 2]);
    expect(backend.bass, 0.5);
    controller.setPreset(EqualizerPreset.night);
    await controller.flush();
    expect(backend.gains, [3, 2, 0, -2, -4]);
    expect(backend.bass, 0.5);
    expect(controller.settings.bass, 0.5);
  });

  test('invalid stored gains and nonfinite values are sanitized', () {
    final settings = EqualizerSettings.fromJson({
      'gains': {'0': 8, 'NaN': 2, '60': 999, '230': double.nan},
      'bass': double.infinity,
      'preampDb': -99,
      'preset': 'unknown',
    });
    expect(settings.gains, {60.0: 15.0, 230.0: 0.0});
    expect(settings.bass, 0);
    expect(settings.preampDb, -12);
    expect(settings.preset, EqualizerPreset.custom);
  });

  test('stored user presets are sanitized and capped', () {
    final settings = EqualizerSettings.fromJson({
      'userPresets': [
        'junk',
        {
          'name': '  ',
          'gains': {'60': 2},
        },
        {
          'name': 'Ok',
          'gains': {'60': 2, 'bad': 1, '-5': 1, 'NaN': 3, '230': 99},
        },
        {
          'name': 'Ok',
          'gains': {'60': 1},
        },
        {
          'name': 'Empty',
          'gains': {'0': 1},
        },
        {
          'name': 'x' * 25,
          'gains': {'60': 1},
        },
        {
          'name': '  Trimmed  ',
          'gains': {'60': 'nope', '230': 4},
        },
      ],
    });
    expect(settings.userPresets.map((preset) => preset.name), [
      'Ok',
      'Trimmed',
    ]);
    expect(settings.userPresets.first.gains, {60.0: 2.0, 230.0: 15.0});
    expect(settings.userPresets.last.gains, {60.0: 0.0, 230.0: 4.0});
    final many = [
      for (var i = 0; i < 20; i++)
        {
          'name': 'P$i',
          'gains': {'60': 1},
        },
    ];
    expect(
      EqualizerSettings.fromJson({'userPresets': many}).userPresets.length,
      EqualizerSettings.maxUserPresets,
    );
    expect(
      EqualizerSettings.fromJson({'userPresets': 'broken'}).userPresets,
      isEmpty,
    );
  });

  test('user presets save, apply, rename, delete and survive relaunch', () async {
    await bind();
    controller.setEnabled(true);
    controller.setPreset(EqualizerPreset.rock);
    controller.saveUserPreset('  Evening  ');
    final saved = controller.settings.userPresets.single;
    expect(saved.name, 'Evening');
    expect(saved.gains, {
      60.0: 4.0,
      230.0: 2.0,
      910.0: -1.0,
      3600.0: 2.0,
      14000.0: 4.0,
    });
    controller.setPreset(EqualizerPreset.flat);
    expect(controller.isUserPresetActive(saved), isFalse);
    controller.applyUserPreset(saved);
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(controller.isUserPresetActive(saved), isTrue);
    await controller.flush();
    expect(backend.gains, [4, 2, -1, 2, 4]);

    controller.renameUserPreset('Evening', '  Quiet  ');
    final renamed = controller.settings.userPresets.single;
    expect(renamed.name, 'Quiet');
    expect(renamed.gains, saved.gains);
    expect(controller.isUserPresetActive(renamed), isTrue);
    controller.renameUserPreset('Quiet', '   ');
    controller.renameUserPreset('Quiet', 'x' * 25);
    controller.renameUserPreset('Missing', 'Other');
    expect(controller.settings.userPresets.single.name, 'Quiet');
    await controller.flush();

    final restored = EqualizerController(backend: _Backend());
    addTearDown(restored.dispose);
    await restored.bind(
      sessionIds: const Stream.empty(),
      initialSessionId: null,
      writeVolume: (_) async {},
    );
    expect(restored.settings.userPresets.single.name, 'Quiet');
    expect(restored.settings.userPresets.single.gains, saved.gains);
    expect(
      restored.isUserPresetActive(restored.settings.userPresets.single),
      isTrue,
    );

    controller.deleteUserPreset('Quiet');
    expect(controller.settings.userPresets, isEmpty);
    controller.deleteUserPreset('Quiet');
    expect(controller.settings.userPresets, isEmpty);
    await controller.flush();
  });

  test('user presets are capped and same-name saves replace in place', () async {
    await bind();
    for (var i = 0; i < EqualizerSettings.maxUserPresets + 3; i++) {
      controller.setBand(0, i.toDouble());
      controller.saveUserPreset('Preset $i');
    }
    expect(
      controller.settings.userPresets.length,
      EqualizerSettings.maxUserPresets,
    );
    expect(controller.settings.userPresets.last.name, 'Preset 11');

    controller.setBand(0, 9);
    controller.saveUserPreset('Fresh');
    expect(
      controller.settings.userPresets.any((preset) => preset.name == 'Fresh'),
      isFalse,
    );

    controller.setBand(0, 7.5);
    controller.saveUserPreset('Preset 3');
    expect(controller.settings.userPresets[3].name, 'Preset 3');
    expect(controller.settings.userPresets[3].gains[60.0], 7.5);
    expect(
      controller.settings.userPresets
          .where((preset) => preset.name == 'Preset 3')
          .length,
      1,
    );
    expect(
      controller.settings.userPresets.length,
      EqualizerSettings.maxUserPresets,
    );

    controller.saveUserPreset('  ');
    controller.saveUserPreset('n' * 25);
    expect(
      controller.settings.userPresets.length,
      EqualizerSettings.maxUserPresets,
    );
    expect(
      controller.settings.userPresets.any((preset) => preset.name.isEmpty),
      isFalse,
    );

    controller.renameUserPreset('Preset 0', 'Preset 1');
    expect(controller.settings.userPresets.first.name, 'Preset 0');
    expect(
      controller.settings.userPresets
          .where((preset) => preset.name == 'Preset 1')
          .length,
      1,
    );
    await controller.flush();
  });

  test('real effects, bass, headroom and user volume are applied', () async {
    await bind();
    controller.setEnabled(true);
    controller.setPreset(EqualizerPreset.bass);
    controller.setBass(0.5);
    controller.setPreamp(-2);
    await controller.setVolume(0.8);
    await controller.flush();
    expect(backend.enabled, isTrue);
    expect(backend.gains.first, 6);
    expect(backend.bass, 0.5);
    expect(controller.attenuationDb, -11);
    expect(volumes.last, closeTo(0.8 * math.pow(10, -11 / 20), 0.00001));
    controller.setEnabled(false);
    await controller.flush();
    expect(backend.enabled, isFalse);
    expect(volumes.last, 0.8);
  });

  test('headroom only reduces positive boosts and respects preamp', () async {
    await bind();
    controller.setEnabled(true);
    await controller.flush();
    expect(controller.projectedAttenuationDb, 0);
    for (var i = 0; i < backend.gains.length; i++) {
      controller.setBand(i, -4);
    }
    await controller.flush();
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(controller.projectedAttenuationDb, 0);
    expect(controller.attenuationDb, 0);
    expect(volumes.last, 1);

    controller.setPreset(EqualizerPreset.rock);
    await controller.flush();
    expect(controller.projectedAttenuationDb, -4);
    expect(volumes.last, closeTo(math.pow(10, -4 / 20), 0.00001));
    controller.setAutoHeadroom(false);
    await controller.flush();
    expect(controller.projectedAttenuationDb, 0);
    expect(volumes.last, 1);
    controller.setPreamp(-3);
    await controller.flush();
    expect(controller.projectedAttenuationDb, -3);
    controller.setAutoHeadroom(true);
    await controller.flush();
    expect(controller.projectedAttenuationDb, -7);
    controller.setPreamp(0);
    controller.setBass(0.5);
    await controller.flush();
    expect(controller.projectedAttenuationDb, -7);
    controller.setEnabled(false);
    await controller.flush();
    expect(controller.projectedAttenuationDb, -7);
    expect(controller.attenuationDb, 0);
    expect(volumes.last, 1);
  });

  test(
    'compare bypass disables processing without being saved',
    () async {
      await bind();
      controller.setEnabled(true);
      controller.setPreset(EqualizerPreset.bass);
      await controller.setVolume(0.8);
      await controller.flush();
      expect(controller.attenuationDb, -6);

      controller.setBypass(true);
      await controller.flush();
      expect(controller.bypassed, isTrue);
      expect(backend.enabled, isFalse);
      expect(controller.attenuationDb, 0);
      expect(controller.projectedAttenuationDb, -6);
      expect(volumes.last, 0.8);
      final prefs = await SharedPreferences.getInstance();
      final saved =
          jsonDecode(prefs.getString('hook_equalizer_v1')!)
              as Map<String, dynamic>;
      expect(saved['enabled'], isTrue);
      expect(saved.containsKey('bypass'), isFalse);

      final restored = EqualizerController(backend: _Backend());
      addTearDown(restored.dispose);
      await restored.bind(
        sessionIds: const Stream.empty(),
        initialSessionId: 18,
        writeVolume: (_) async {},
      );
      expect(restored.bypassed, isFalse);
      expect(restored.attenuationDb, -6);

      controller.setBypass(false);
      await controller.flush();
      expect(controller.bypassed, isFalse);
      expect(backend.enabled, isTrue);
      expect(volumes.last, closeTo(0.8 * math.pow(10, -6 / 20), 0.00001));

      controller.setBypass(true);
      controller.setEnabled(false);
      await controller.flush();
      expect(controller.bypassed, isFalse);
      expect(backend.enabled, isFalse);
      expect(controller.attenuationDb, 0);
      expect(volumes.last, 0.8);
    },
  );

  test(
    'band edits clamp to hardware range and persist across controllers',
    () async {
      await bind();
      controller.setEnabled(true);
      controller.setBand(0, 99);
      controller.setBand(99, 5);
      controller.setBass(double.nan);
      await controller.flush();
      expect(backend.gains.first, 15);
      expect(controller.settings.preset, EqualizerPreset.custom);
      final restored = EqualizerController(backend: _Backend());
      await restored.bind(
        sessionIds: const Stream.empty(),
        initialSessionId: 18,
        writeVolume: (_) async {},
      );
      expect(restored.settings.enabled, isTrue);
      expect(restored.bandGains.first, 15);
      restored.dispose();
    },
  );

  test(
    'session replacement reapplies saved curve and failure restores volume',
    () async {
      await bind();
      controller.setEnabled(true);
      controller.setPreset(EqualizerPreset.rock);
      await controller.flush();
      await controller.connect(22);
      expect(backend.sessions, [17, 22]);
      expect(backend.gains.first, 4);
      backend.failApply = true;
      controller.setBass(0.5);
      await controller.flush();
      expect(controller.status, EqualizerStatus.failed);
      expect(backend.enabled, isFalse);
      expect(volumes.last, 1);
      backend.failApply = false;
      await controller.retry();
      expect(controller.status, EqualizerStatus.ready);
    },
  );

  test('unsupported platform and missing session do not stop audio', () async {
    backend.available = false;
    await bind(session: null);
    expect(controller.status, EqualizerStatus.unsupported);
    await controller.setVolume(0.4);
    expect(volumes.last, 0.4);
    expect(backend.sessions, isEmpty);
  });

  test('the listener volume is restored on the next launch', () async {
    await bind();
    await controller.setVolume(0.35);
    await controller.flush();
    expect(volumes.last, 0.35);

    final restoredVolume = <double>[];
    final restored = EqualizerController(backend: _Backend());
    addTearDown(restored.dispose);
    await restored.bind(
      sessionIds: const Stream.empty(),
      initialSessionId: null,
      writeVolume: (value) async => restoredVolume.add(value),
    );
    expect(restored.volume, closeTo(0.35, 0.0001));
    // Restoring the level must also reach the player, not just the field.
    expect(restoredVolume.first, closeTo(0.35, 0.0001));
  });

  test(
    'native channel sends actual dB without millibel scaling in Dart',
    () async {
      const channel = MethodChannel('hook/equalizer');
      MethodCall? sent;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            sent = call;
            if (call.method == 'attach') {
              return {
                'frequencies': [60.0, 230.0],
                'minDb': -15.0,
                'maxDb': 15.0,
                'bassSupported': true,
              };
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );
      final native = AndroidEqualizerBackend();
      final hardware = await native.attach(8);
      expect(hardware.maxDb, 15);
      expect(hardware.bands.first.frequency, 60);
      await native.apply(enabled: true, gains: [6, -2], bass: 0.5);
      expect(sent!.method, 'apply');
      expect(sent!.arguments, {
        'enabled': true,
        'gains': [6.0, -2.0],
        'bass': 0.5,
      });
    },
  );

  Future<void> mount(
    WidgetTester tester,
    Widget child, {
    double width = 390,
    double scale = 1,
  }) async {
    tester.view.physicalSize = Size(width, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final font = FontLoader('Inter')
        ..addFont(
          rootBundle.load('assets/fonts/inter-regular/Inter-Regular.ttf'),
        );
      await font.load();
      final icons = FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
      await icons.load();
      final mingCute = FontLoader('packages/ming_cute_icons/MingCute')
        ..addFont(
          rootBundle.load('packages/ming_cute_icons/lib/fonts/MingCute.ttf'),
        );
      await mingCute.load();
    });
    final theme = _theme();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: theme.toThemeData(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(backgroundColor: theme.colors.background, body: child),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('three-dot playback menu opens equalizer alongside speed/pitch', (
    tester,
  ) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    final theme = HookTheme.fromJson({});
    await mount(
      tester,
      ProviderScope(
        overrides: [
          audioPlayerServiceProvider.overrideWithValue(_Audio(controller)),
          isPlayingProvider.overrideWithValue(false),
          isTrackLoadingProvider.overrideWithValue(false),
          positionStreamProvider.overrideWith(
            (ref) => Stream.value(Duration.zero),
          ),
          durationStreamProvider.overrideWith(
            (ref) => Stream.value(const Duration(minutes: 3)),
          ),
        ],
        child: PlaybackControls(theme: theme),
      ),
    );
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Эквалайзер'), findsOneWidget);
    expect(find.text('Скорость и тональность'), findsOneWidget);
    await tester.tap(find.text('Эквалайзер'));
    await tester.pumpAndSettle();
    expect(find.byType(EqualizerSheet), findsOneWidget);
    await tester.tap(find.byType(Switch).first);
    await controller.flush();
    await tester.pumpAndSettle();
    expect(controller.settings.enabled, isTrue);
    expect(backend.enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0, 768.0]) {
    testWidgets(
      'mixer fits $width px and large text, controls reach native backend',
      (tester) async {
        controller.dispose();
        controller = EqualizerController(backend: backend);
        await bind();
        controller.setEnabled(true);
        controller.setPreset(EqualizerPreset.bass);
        controller.saveUserPreset('Вечер');
        controller.setBass(0.4);
        await controller.flush();
        final theme = _theme();
        final key = GlobalKey();
        await mount(
          tester,
          RepaintBoundary(
            key: key,
            child: Material(
              color: theme.colors.surface,
              child: EqualizerSheet(theme: theme, controller: controller),
            ),
          ),
          width: width,
          scale: width == 320 ? 2 : 1,
        );
        expect(find.text('Эквалайзер'), findsOneWidget);
        expect(find.byType(Slider), findsNWidgets(2));
        expect(
          find.text('Сравнить'),
          width == 320 ? findsNothing : findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('equalizer-preset-custom')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        const screenshots = bool.fromEnvironment('EQ_SCREENSHOTS');
        if (screenshots) {
          await tester.runAsync(() => _capture(key, 'eq-${width.toInt()}'));
        }
        // Start the swipe above the curve card: inside the lanes a vertical
        // drag adjusts a band instead of scrolling the sheet.
        final before = List.of(controller.bandGains);
        final card = tester.getRect(
          find.byKey(const ValueKey('equalizer-curve-card')),
        );
        await tester.dragFrom(
          Offset(card.left + 10, card.top - 20),
          const Offset(0, -500),
        );
        await tester.pumpAndSettle();
        expect(controller.bandGains, before);
        final moved = tester.getRect(
          find.byKey(const ValueKey('equalizer-curve-card')),
        );
        expect(moved.top, lessThan(card.top - 100));
        // Keep swiping the sheet's left gutter until the output block is on
        // screen; the gutter belongs to the scroll view, not to a control.
        final headroom = find.byKey(
          const ValueKey('equalizer-headroom-switch'),
        );
        for (var i = 0; i < 4 && headroom.hitTestable().evaluate().isEmpty; i++) {
          await tester.dragFrom(const Offset(8, 400), const Offset(0, -400));
          await tester.pumpAndSettle();
        }
        expect(controller.bandGains, before);
        expect(
          find.text('Автоматический запас').hitTestable(),
          findsOneWidget,
        );
        expect(headroom.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (screenshots) {
          await tester.runAsync(
            () => _capture(key, 'eq-${width.toInt()}-lower'),
          );
        }
      },
    );
  }

  testWidgets('compare button bypasses processing only while held', (
    tester,
  ) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    controller.setEnabled(true);
    controller.setPreset(EqualizerPreset.bass);
    await controller.flush();
    final theme = _theme();
    await mount(tester, EqualizerSheet(theme: theme, controller: controller));
    final compare = find.byKey(const ValueKey('equalizer-compare-button'));
    expect(compare, findsOneWidget);
    expect(find.text('Сравнить'), findsOneWidget);
    final gesture = await tester.startGesture(tester.getCenter(compare));
    await tester.pump();
    await controller.flush();
    await tester.pump();
    expect(controller.bypassed, isTrue);
    expect(backend.enabled, isFalse);
    expect(controller.attenuationDb, 0);
    expect(volumes.last, 1);
    await gesture.up();
    await tester.pumpAndSettle();
    await controller.flush();
    await tester.pump();
    expect(controller.bypassed, isFalse);
    expect(backend.enabled, isTrue);
    expect(volumes.last, closeTo(math.pow(10, -6 / 20), 0.00001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('curve drags snap to half dB, presets apply and double-tap resets', (
    tester,
  ) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    controller.setEnabled(true);
    controller.setPreset(EqualizerPreset.flat);
    await controller.flush();
    final theme = _theme();
    await mount(tester, EqualizerSheet(theme: theme, controller: controller));

    final band = find.byKey(const ValueKey('equalizer-band-0'));
    expect(band, findsOneWidget);
    // The 20 px the recognizer consumes to win the gesture stays under the
    // finger; the remaining 80 px move the flat node up by 80 / 6.13 = 13.04 dB.
    await tester.drag(band, const Offset(0, -100));
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(controller.settings.gains[60.0], 13.0);
    expect(backend.gains, [13, 0, 0, 0, 0]);

    final rock = find.byKey(const ValueKey('equalizer-preset-rock'));
    await tester.ensureVisible(rock);
    await tester.pumpAndSettle();
    await tester.tap(rock);
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.preset, EqualizerPreset.rock);
    expect(backend.gains, [4, 2, -1, 2, 4]);

    // From rock's +4 dB node the same 80 px push lands past +15 and clamps.
    await tester.drag(band, const Offset(0, -100));
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(controller.settings.gains[60.0], 15.0);
    expect(backend.gains, [15, 2, -1, 2, 4]);

    await tester.tap(band);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tap(band);
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.gains[60.0], 0.0);
    expect(backend.gains, [0, 2, -1, 2, 4]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bands stay editable while processing is off', (tester) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    await controller.flush();
    final theme = _theme();
    await mount(tester, EqualizerSheet(theme: theme, controller: controller));
    expect(
      find.text('Обработка выключена — настройки применятся после включения.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('equalizer-compare-button')), findsNothing);

    await tester.drag(
      find.byKey(const ValueKey('equalizer-band-0')),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(controller.settings.gains[60.0], 13.0);
    expect(backend.enabled, isFalse);
    expect(backend.gains, [13, 0, 0, 0, 0]);
    expect(
      find.byKey(const ValueKey('equalizer-preset-custom')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('save, rename and delete a user preset through dialogs', (
    tester,
  ) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    controller.setEnabled(true);
    controller.setPreset(EqualizerPreset.night);
    await controller.flush();
    final theme = _theme();
    await mount(tester, EqualizerSheet(theme: theme, controller: controller));

    final save = find.byKey(const ValueKey('equalizer-save-preset'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final confirm = find.byKey(const ValueKey('equalizer-preset-save-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(const ValueKey('equalizer-preset-name-field')),
      'Ночной',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.userPresets.single.name, 'Ночной');
    expect(controller.settings.userPresets.single.gains, {
      60.0: 3.0,
      230.0: 2.0,
      910.0: 0.0,
      3600.0: -2.0,
      14000.0: -4.0,
    });

    final chip = find.byKey(const ValueKey('equalizer-user-preset-Ночной'));
    expect(chip, findsOneWidget);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    await tester.longPress(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('equalizer-rename-preset-action')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('equalizer-preset-name-field')),
      'Тихий вечер',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('equalizer-preset-save-confirm')));
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.userPresets.single.name, 'Тихий вечер');
    expect(controller.settings.userPresets.single.gains[14000.0], -4.0);
    expect(chip, findsNothing);

    final renamed = find.byKey(
      const ValueKey('equalizer-user-preset-Тихий вечер'),
    );
    expect(renamed, findsOneWidget);
    await tester.ensureVisible(renamed);
    await tester.pumpAndSettle();
    await tester.longPress(renamed);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('equalizer-delete-preset-action')));
    await tester.pumpAndSettle();
    expect(find.text('Удалить «Тихий вечер»?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('equalizer-delete-preset-confirm')));
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.userPresets, isEmpty);
    expect(renamed, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('curve bands expose adjustable slider semantics', (
    tester,
  ) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    controller.setEnabled(true);
    await controller.flush();
    final theme = _theme();
    final semantics = tester.ensureSemantics();
    await mount(tester, EqualizerSheet(theme: theme, controller: controller));
    final band = find.semantics.byLabel('60 Hz');
    final node = band.evaluate().single;
    expect(node.flagsCollection.isSlider, isTrue);
    expect(node.value, '0.0 dB');
    tester.semantics.increase(band);
    await tester.pumpAndSettle();
    await controller.flush();
    expect(controller.settings.gains[60.0], 0.5);
    expect(backend.gains.first, 0.5);
    expect(find.semantics.byLabel('60 Hz').evaluate().single.value, '+0.5 dB');
    tester.semantics.decrease(find.semantics.byLabel('60 Hz'));
    await tester.pumpAndSettle();
    await controller.flush();
    expect(backend.gains.first, 0.0);
    expect(controller.settings.preset, EqualizerPreset.custom);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('desktop opens the equalizer as a dialog', (tester) async {
    controller.dispose();
    controller = EqualizerController(backend: backend);
    await bind();
    controller.setEnabled(true);
    await controller.flush();
    final theme = _theme();
    await mount(
      tester,
      Builder(
        builder: (context) => Center(
          child: FilledButton(
            onPressed: () => showEqualizerSheet(
              context,
              theme: theme,
              controller: controller,
            ),
            child: const Text('open'),
          ),
        ),
      ),
      width: 1280,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester.widget<EqualizerSheet>(find.byType(EqualizerSheet)).asDialog,
      isTrue,
    );
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Эквалайзер'), findsOneWidget);
    expect(find.byKey(const ValueKey('equalizer-curve')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
