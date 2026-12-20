import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum EqualizerStatus { waiting, ready, unsupported, failed }

enum EqualizerPreset {
  flat,
  bass,
  vocal,
  rock,
  electronic,
  soft,
  speech,
  night,
  custom,
}

class EqualizerBand {
  final double frequency;
  const EqualizerBand(this.frequency);
}

class EqualizerUserPreset {
  final String name;
  final Map<double, double> gains;

  const EqualizerUserPreset({required this.name, required this.gains});

  Map<String, dynamic> toJson() => {
    'name': name,
    'gains': gains.map((key, value) => MapEntry(key.toString(), value)),
  };
}

class EqualizerHardware {
  final List<EqualizerBand> bands;
  final double minDb;
  final double maxDb;
  final bool bassSupported;

  const EqualizerHardware({
    required this.bands,
    required this.minDb,
    required this.maxDb,
    required this.bassSupported,
  });
}

/// Gains are stored by frequency, not Android band index. This also lets a
/// saved curve adapt to a different number of bands on another output/device.
class EqualizerSettings {
  static const anchors = [60.0, 230.0, 910.0, 3600.0, 14000.0];
  static const maxUserPresets = 12;
  static const maxPresetNameLength = 24;
  final bool enabled;
  final EqualizerPreset preset;
  final Map<double, double> gains;
  final double bass;
  final double preampDb;
  final bool autoHeadroom;

  /// Curves saved by the listener; anchored to [anchors] so they carry over
  /// to another device's band layout.
  final List<EqualizerUserPreset> userPresets;

  const EqualizerSettings({
    this.enabled = false,
    this.preset = EqualizerPreset.flat,
    this.gains = const {},
    this.bass = 0,
    this.preampDb = 0,
    this.autoHeadroom = true,
    this.userPresets = const [],
  });

  EqualizerSettings copyWith({
    bool? enabled,
    EqualizerPreset? preset,
    Map<double, double>? gains,
    double? bass,
    double? preampDb,
    bool? autoHeadroom,
    List<EqualizerUserPreset>? userPresets,
  }) => EqualizerSettings(
    enabled: enabled ?? this.enabled,
    preset: preset ?? this.preset,
    gains: Map.unmodifiable(gains ?? this.gains),
    bass: bass ?? this.bass,
    preampDb: preampDb ?? this.preampDb,
    autoHeadroom: autoHeadroom ?? this.autoHeadroom,
    userPresets: List.unmodifiable(userPresets ?? this.userPresets),
  );

  static List<double> curveFor(EqualizerPreset value) => switch (value) {
    EqualizerPreset.bass => [6.0, 3.0, 0.0, -1.0, 0.0],
    EqualizerPreset.vocal => [-2.0, -1.0, 3.0, 2.0, 0.0],
    EqualizerPreset.rock => [4.0, 2.0, -1.0, 2.0, 4.0],
    EqualizerPreset.electronic => [5.0, 2.0, -2.0, 2.0, 4.0],
    EqualizerPreset.soft => [2.0, 1.0, 0.0, -2.0, -3.0],
    EqualizerPreset.speech => [-4.0, -2.0, 1.0, 3.0, 2.0],
    EqualizerPreset.night => [3.0, 2.0, 0.0, -2.0, -4.0],
    _ => [0.0, 0.0, 0.0, 0.0, 0.0],
  };

  EqualizerSettings withPreset(EqualizerPreset value) {
    if (value == EqualizerPreset.custom) return copyWith(preset: value);
    return copyWith(
      preset: value,
      gains: Map.fromIterables(anchors, curveFor(value)),
    );
  }

  double gainAt(double frequency) {
    if (gains.isEmpty) return 0;
    final frequencies = gains.keys.toList()..sort();
    if (frequency <= frequencies.first) return gains[frequencies.first]!;
    if (frequency >= frequencies.last) return gains[frequencies.last]!;
    for (var i = 1; i < frequencies.length; i++) {
      if (frequency <= frequencies[i]) {
        final low = frequencies[i - 1];
        final high = frequencies[i];
        final mix = math.log(frequency / low) / math.log(high / low);
        return gains[low]! + (gains[high]! - gains[low]!) * mix;
      }
    }
    return 0;
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'preset': preset.name,
    'gains': gains.map((key, value) => MapEntry(key.toString(), value)),
    'bass': bass,
    'preampDb': preampDb,
    'autoHeadroom': autoHeadroom,
    'userPresets': [for (final preset in userPresets) preset.toJson()],
  };

  static double _bounded(
    Object? value,
    double min,
    double max,
    double fallback,
  ) => value is num && value.isFinite
      ? value.toDouble().clamp(min, max)
      : fallback;

  static Map<double, double> _parseGains(Object? raw) {
    final gains = <double, double>{};
    if (raw is Map) {
      for (final entry in raw.entries.take(32)) {
        final frequency = double.tryParse(entry.key.toString());
        if (frequency != null &&
            frequency.isFinite &&
            frequency > 0 &&
            frequency <= 24000) {
          gains[frequency] = _bounded(entry.value, -15, 15, 0);
        }
      }
    }
    return gains;
  }

  static List<EqualizerUserPreset> _parseUserPresets(Object? raw) {
    final presets = <EqualizerUserPreset>[];
    if (raw is! List) return presets;
    final seen = <String>{};
    for (final item in raw) {
      if (presets.length >= maxUserPresets) break;
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      if (name.isEmpty ||
          name.length > maxPresetNameLength ||
          !seen.add(name)) {
        continue;
      }
      final curve = _parseGains(item['gains']);
      if (curve.isEmpty) continue;
      presets.add(
        EqualizerUserPreset(name: name, gains: Map.unmodifiable(curve)),
      );
    }
    return presets;
  }

  factory EqualizerSettings.fromJson(Map<String, dynamic> json) {
    return EqualizerSettings(
      enabled: json['enabled'] == true,
      preset: EqualizerPreset.values.firstWhere(
        (value) => value.name == json['preset'],
        orElse: () => EqualizerPreset.custom,
      ),
      gains: Map.unmodifiable(_parseGains(json['gains'])),
      bass: _bounded(json['bass'], 0, 1, 0),
      preampDb: _bounded(json['preampDb'], -12, 0, 0),
      autoHeadroom: json['autoHeadroom'] != false,
      userPresets: _parseUserPresets(json['userPresets']),
    );
  }
}

abstract class EqualizerBackend {
  bool get supported;
  Future<EqualizerHardware> attach(int sessionId);
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    required double bass,
  });
  Future<void> release();
}

/// Native Android uses millibels (100 per dB), with the real hardware limits.
/// A separate channel avoids just_audio 0.9's EQ millibel scaling mismatch.
class AndroidEqualizerBackend implements EqualizerBackend {
  static const _channel = MethodChannel('hook/equalizer');
  @override
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<EqualizerHardware> attach(int sessionId) async {
    final data = await _channel.invokeMapMethod<String, dynamic>('attach', {
      'sessionId': sessionId,
    });
    if (data == null) throw StateError('Missing equalizer parameters');
    final frequencies = (data['frequencies'] as List).cast<num>();
    final min = (data['minDb'] as num).toDouble();
    final max = (data['maxDb'] as num).toDouble();
    if (frequencies.isEmpty ||
        !min.isFinite ||
        !max.isFinite ||
        min >= max ||
        frequencies.any((f) => !f.isFinite || f <= 0)) {
      throw StateError('Invalid equalizer parameters');
    }
    return EqualizerHardware(
      bands: frequencies
          .map((f) => EqualizerBand(f.toDouble()))
          .toList(growable: false),
      minDb: min,
      maxDb: max,
      bassSupported: data['bassSupported'] == true,
    );
  }

  @override
  Future<void> apply({
    required bool enabled,
    required List<double> gains,
    required double bass,
  }) => _channel.invokeMethod<void>('apply', {
    'enabled': enabled,
    'gains': gains,
    'bass': bass,
  });

  @override
  Future<void> release() => _channel.invokeMethod<void>('release');
}

class EqualizerController extends ChangeNotifier {
  static const _key = 'hook_equalizer_v1';

  /// The listener's own level. It lives beside the curve rather than inside it:
  /// the curve is a sound profile, the level is a preference.
  static const _volumeKey = 'hook_app_volume';
  final EqualizerBackend _backend;
  EqualizerController({EqualizerBackend? backend})
    : _backend = backend ?? AndroidEqualizerBackend();

  EqualizerSettings _settings = const EqualizerSettings();
  EqualizerSettings get settings => _settings;
  EqualizerHardware? _hardware;
  EqualizerHardware? get hardware => _hardware;
  EqualizerStatus _status = EqualizerStatus.waiting;
  EqualizerStatus get status => _status;
  bool _disposed = false;
  bool _loaded = false;
  int? _sessionId;
  int _sessionVersion = 0;
  double _volume = 1;

  /// The listener's own volume (0..1), separate from fade automation.
  double get volume => _volume;
  Future<void> Function(double)? _writeVolume;
  StreamSubscription<int?>? _sessionSubscription;
  SharedPreferences? _prefs;
  Future<void> _operations = Future.value();
  Future<void> _writes = Future.value();
  Timer? _saveTimer;
  Timer? _volumeTimer;

  List<double> get bandGains =>
      _hardware?.bands
          .map(
            (band) => _settings
                .gainAt(band.frequency)
                .clamp(_hardware!.minDb, _hardware!.maxDb),
          )
          .toList() ??
      const [];

  /// A conservative output reduction, not a hard limiter or a loudness boost.
  ///
  /// [projectedAttenuationDb] is what the curve would take off the output once
  /// processing is on; [attenuationDb] is what is actually applied right now
  /// (zero while disabled or while the A/B bypass is held).
  double get projectedAttenuationDb {
    final peak = bandGains.fold<double>(0, math.max);
    final bassAllowance = _hardware?.bassSupported == true
        ? _settings.bass * 6
        : 0.0;
    // Only positive boosts need room; cutting bands must never raise the
    // level above what the listener set.
    final reduction = _settings.autoHeadroom
        ? math.max(0.0, peak + bassAllowance)
        : 0.0;
    return _settings.preampDb - reduction;
  }

  double get attenuationDb {
    if (!_settings.enabled ||
        _bypassed ||
        _status != EqualizerStatus.ready) {
      return 0;
    }
    return projectedAttenuationDb;
  }

  bool _bypassed = false;

  /// Temporary A/B bypass while the compare control is held; never persisted.
  bool get bypassed => _bypassed;

  void setBypass(bool value) {
    if (_disposed || _bypassed == value) return;
    _bypassed = value;
    notifyListeners();
    unawaited(_enqueue(_apply));
  }

  Future<void> attachPlayer(AudioPlayer player) => bind(
    sessionIds: player.androidAudioSessionIdStream,
    initialSessionId: player.androidAudioSessionId,
    initialVolume: player.volume,
    writeVolume: player.setVolume,
  );

  /// Injectable binding also allows tests without an Android audio session.
  Future<void> bind({
    required Stream<int?> sessionIds,
    int? initialSessionId,
    double initialVolume = 1,
    required Future<void> Function(double) writeVolume,
  }) async {
    _writeVolume = writeVolume;
    _volume = initialVolume;
    try {
      _prefs = await SharedPreferences.getInstance();
      final saved = _prefs!.getString(_key);
      if (saved != null) {
        _settings = EqualizerSettings.fromJson(
          jsonDecode(saved) as Map<String, dynamic>,
        );
      }
      // The chosen output level is a preference, so it must outlive the
      // process; otherwise the slider silently snaps back to 100% every
      // launch and the quiet listener has to fix it each time.
      final savedVolume = _prefs!.getDouble(_volumeKey);
      if (savedVolume != null && savedVolume.isFinite) {
        _volume = savedVolume.clamp(0.0, 1.0);
      }
    } catch (_) {
      // Corrupt or unavailable preferences must not break audio playback.
    }
    if (_disposed) return;
    _loaded = true;
    // Push the restored level to the player before any curve is applied, so a
    // quiet listener never hears the first second at full volume.
    try {
      await _updateVolume();
    } catch (_) {}
    if (!_backend.supported) {
      _status = EqualizerStatus.unsupported;
      notifyListeners();
      return;
    }
    _sessionSubscription = sessionIds.distinct().listen((id) {
      if (id != _sessionId) unawaited(connect(id));
    });
    if (initialSessionId != null) await connect(initialSessionId);
    if (!_disposed) notifyListeners();
  }

  Future<void> connect(int? sessionId) {
    _sessionId = sessionId;
    final version = ++_sessionVersion;
    return _enqueue(() async {
      if (version != _sessionVersion) return;
      if (sessionId == null || sessionId <= 0) {
        await _backend.release();
        _hardware = null;
        _status = EqualizerStatus.waiting;
        await _updateVolume();
      } else {
        _hardware = await _backend.attach(sessionId);
        if (_disposed || version != _sessionVersion) return;
        _status = EqualizerStatus.ready;
        await _apply();
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> retry() => connect(_sessionId);

  Future<void> _enqueue(Future<void> Function() action) {
    _operations = _operations.then((_) async {
      if (_disposed) return;
      try {
        await action();
      } catch (_) {
        if (_disposed) return;
        _status = EqualizerStatus.failed;
        try {
          await _backend.release();
        } catch (_) {}
        try {
          await _updateVolume();
        } catch (_) {}
        if (!_disposed) notifyListeners();
      }
    });
    return _operations;
  }

  Future<void> _updateVolume() async {
    final gain = math.pow(10, attenuationDb / 20).toDouble();
    await _writeVolume?.call((_volume * gain).clamp(0.0, 1.0));
  }

  Future<void> _apply() async {
    if (_status != EqualizerStatus.ready) return;
    final enabled = _settings.enabled && !_bypassed;
    if (enabled) await _updateVolume();
    await _backend.apply(
      enabled: enabled,
      gains: bandGains,
      bass: _hardware!.bassSupported ? _settings.bass : 0,
    );
    if (!enabled) await _updateVolume();
  }

  void _change(EqualizerSettings value) {
    if (_disposed || !_loaded) return;
    _settings = value;
    notifyListeners();
    unawaited(_enqueue(_apply));
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 250), _save);
  }

  void setEnabled(bool value) {
    if (!value) _bypassed = false;
    _change(_settings.copyWith(enabled: value));
  }
  void setPreset(EqualizerPreset value) => _change(_settings.withPreset(value));
  void setBass(double value) {
    if (value.isFinite) {
      _change(
        _settings.copyWith(
          bass: value.clamp(0, 1),
          preset: EqualizerPreset.custom,
        ),
      );
    }
  }

  void setPreamp(double value) {
    if (value.isFinite) {
      _change(_settings.copyWith(preampDb: value.clamp(-12, 0)));
    }
  }

  void setAutoHeadroom(bool value) =>
      _change(_settings.copyWith(autoHeadroom: value));
  void setBand(int index, double value) {
    final hardware = _hardware;
    if (hardware == null ||
        index < 0 ||
        index >= hardware.bands.length ||
        !value.isFinite) {
      return;
    }
    // Materialize the interpolated curve on this device before one-band edits.
    final gains = <double, double>{
      for (final band in hardware.bands)
        band.frequency: _settings
            .gainAt(band.frequency)
            .clamp(hardware.minDb, hardware.maxDb),
    };
    gains[hardware.bands[index].frequency] = value.clamp(
      hardware.minDb,
      hardware.maxDb,
    );
    _change(_settings.copyWith(gains: gains, preset: EqualizerPreset.custom));
  }

  void reset() => _change(EqualizerSettings(enabled: _settings.enabled));

  /// Current curve sampled at the canonical anchors, so the preset works on
  /// any device regardless of its hardware band layout.
  Map<double, double> _curveAtAnchors() => {
    for (final anchor in EqualizerSettings.anchors)
      anchor: ((_settings.gainAt(anchor) * 2).round() / 2).clamp(-15.0, 15.0),
  };

  /// Saves the current curve as a user preset; an existing preset with the
  /// same name is replaced in place.
  void saveUserPreset(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > EqualizerSettings.maxPresetNameLength) {
      return;
    }
    final entry = EqualizerUserPreset(name: clean, gains: _curveAtAnchors());
    final presets = [..._settings.userPresets];
    final index = presets.indexWhere((preset) => preset.name == clean);
    if (index >= 0) {
      presets[index] = entry;
    } else {
      if (presets.length >= EqualizerSettings.maxUserPresets) return;
      presets.add(entry);
    }
    _change(_settings.copyWith(userPresets: presets));
  }

  void applyUserPreset(EqualizerUserPreset preset) {
    _change(
      _settings.copyWith(
        preset: EqualizerPreset.custom,
        gains: Map.of(preset.gains),
      ),
    );
  }

  void deleteUserPreset(String name) {
    final presets = _settings.userPresets
        .where((preset) => preset.name != name)
        .toList(growable: false);
    if (presets.length == _settings.userPresets.length) return;
    _change(_settings.copyWith(userPresets: presets));
  }

  void renameUserPreset(String oldName, String newName) {
    final clean = newName.trim();
    if (clean.isEmpty || clean.length > EqualizerSettings.maxPresetNameLength) {
      return;
    }
    final presets = [..._settings.userPresets];
    final index = presets.indexWhere((preset) => preset.name == oldName);
    if (index < 0) return;
    if (clean != oldName && presets.any((preset) => preset.name == clean)) {
      return;
    }
    presets[index] = EqualizerUserPreset(
      name: clean,
      gains: presets[index].gains,
    );
    _change(_settings.copyWith(userPresets: presets));
  }

  bool isUserPresetActive(EqualizerUserPreset preset) {
    if (_settings.preset != EqualizerPreset.custom) return false;
    final gains = _settings.gains;
    if (gains.length != preset.gains.length) return false;
    for (final entry in preset.gains.entries) {
      final value = gains[entry.key];
      if (value == null || (value - entry.value).abs() > 1e-6) return false;
    }
    return true;
  }

  Future<void> setVolume(double value) {
    if (!value.isFinite) return Future.value();
    _volume = value.clamp(0, 1);
    _queueVolumeSave();
    return _enqueue(_updateVolume);
  }

  /// A slider drag emits dozens of values per second; only the value the user
  /// settles on has to reach the disk.
  void _queueVolumeSave() {
    if (_prefs == null) return;
    _volumeTimer?.cancel();
    _volumeTimer = Timer(const Duration(milliseconds: 250), _saveVolume);
  }

  void _saveVolume() {
    final prefs = _prefs;
    if (prefs == null) return;
    final value = _volume;
    _writes = _writes.then((_) async {
      try {
        await prefs.setDouble(_volumeKey, value);
      } catch (_) {}
    });
  }

  void _save() {
    final prefs = _prefs;
    if (prefs == null) return;
    final json = jsonEncode(_settings.toJson());
    _writes = _writes.then((_) async {
      try {
        await prefs.setString(_key, json);
      } catch (_) {}
    });
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _volumeTimer?.cancel();
    _save();
    _saveVolume();
    await _writes;
    await _operations;
  }

  @override
  void dispose() {
    if (_disposed) return;
    _saveTimer?.cancel();
    _volumeTimer?.cancel();
    _save();
    _saveVolume();
    _disposed = true;
    unawaited(_sessionSubscription?.cancel());
    // Drain an in-flight native call before releasing its effects.
    unawaited(
      _operations.then((_) async {
        try {
          await _backend.release();
        } catch (_) {}
      }),
    );
    super.dispose();
  }
}
