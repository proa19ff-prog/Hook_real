import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/local_storage_service.dart';
import '../../../core/ui/hook_haptics.dart';
import '../../../core/ui/hook_tokens.dart';
import '../../audio_player/data/audio_player_service.dart';
import '../../extractor/recording_authenticity.dart';
import '../../library/presentation/library_provider.dart';

class LyricsAutoHideNotifier extends StateNotifier<bool> {
  LyricsAutoHideNotifier(this._storage) : super(_storage.getLyricsAutoHide());

  final LocalStorageService _storage;

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    await _storage.saveLyricsAutoHide(enabled);
  }
}

final lyricsAutoHideProvider =
    StateNotifierProvider<LyricsAutoHideNotifier, bool>(
      (ref) => LyricsAutoHideNotifier(ref.watch(localStorageServiceProvider)),
    );

final lyricsShowPerformersProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getLyricsShowPerformers(),
        (s, v) => s.saveLyricsShowPerformers(v),
        (_) {},
      );
    });

final lyricsShowSectionsProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getLyricsShowSections(),
        (s, v) => s.saveLyricsShowSections(v),
        (_) {},
      );
    });

final lyricsAutoIntroOffsetProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getLyricsAutoIntroOffset(),
        (s, v) => s.saveLyricsAutoIntroOffset(v),
        (_) {},
      );
    });

/// Shared shape for the three playback switches below: the value lives in
/// storage, and each listener also mirrors it into the static the playback
/// path reads (which runs far from the widget tree).
class _ToggleNotifier extends StateNotifier<bool> {
  _ToggleNotifier(this._storage, this._initial, this._persist, this._mirror)
    : super(_initial) {
    _mirror(_initial);
  }

  final LocalStorageService _storage;
  final bool _initial;
  final Future<void> Function(LocalStorageService storage, bool value)
  _persist;
  final void Function(bool value) _mirror;

  Future<void> setEnabled(bool enabled) async {
    state = enabled;
    _mirror(enabled);
    await _persist(_storage, enabled);
  }
}

final hapticsEnabledProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getHapticsEnabled(),
        (s, v) => s.saveHapticsEnabled(v),
        (v) => HookHaptics.enabled = v,
      );
    });

final reduceMotionProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getReduceMotion(),
        (s, v) => s.saveReduceMotion(v),
        (_) {},
      );
    });

final backgroundPrefetchProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getBackgroundPrefetch(),
        (s, v) => s.saveBackgroundPrefetch(v),
        (v) => AudioPlayerService.prefetchEnabled = v,
      );
    });

final compactListsProvider =
    StateNotifierProvider<_ToggleNotifier, bool>((ref) {
      final storage = ref.watch(localStorageServiceProvider);
      return _ToggleNotifier(
        storage,
        storage.getCompactLists(),
        (s, v) => s.saveCompactLists(v),
        (v) => HookDensity.compactListenable.value = v,
      );
    });

/// "Качество рекомендаций": originals only / prefer originals (default) /
/// all versions. Persists across launches and mirrors the choice into the
/// static read by the resolver, search and recommendation code.
class RecommendationQualityNotifier
    extends StateNotifier<RecommendationQuality> {
  RecommendationQualityNotifier(LocalStorageService storage)
    : _storage = storage,
      super(
        RecommendationQuality.tryParse(storage.getRecommendationQuality()) ??
            RecommendationQuality.preferOriginals,
      ) {
    RecommendationQuality.current = state;
  }

  final LocalStorageService _storage;

  Future<void> setQuality(RecommendationQuality quality) async {
    if (quality == state) return;
    state = quality;
    RecommendationQuality.current = quality;
    await _storage.saveRecommendationQuality(quality.name);
  }
}

final recommendationQualityProvider =
    StateNotifierProvider<
      RecommendationQualityNotifier,
      RecommendationQuality
    >(
      (ref) =>
          RecommendationQualityNotifier(ref.watch(localStorageServiceProvider)),
    );
