import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/recognition/music_recognition.dart';
import 'package:hook/features/recognition/recognition_screen.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

const track = MediaTrack(
  id: 'song',
  title: 'Everybody Wants To Rule The World',
  artist: 'Tears For Fears',
  duration: Duration(minutes: 4),
  artworkUrl: '',
  source: TrackSource.soundcloud,
);
final song = IdentifiedSong.parse({
  'matches': [
    {'offset': 57.0},
  ],
  'track': {'subtitle': track.artist, 'title': track.title},
})!;

class _Recognition extends Fake implements MusicRecognition {
  int starts = 0;
  final clip = Completer<Uint8List>();
  int uploads = 0;
  int partialUploads = 0;
  int stopCalls = 0;
  IdentifiedSong? partialSong = song;
  void Function(Uint8List)? onPartialSample;

  @override
  Future<Uint8List> sample({
    void Function(double)? onLevel,
    void Function(Uint8List)? onPartialSample,
  }) {
    starts++;
    this.onPartialSample = onPartialSample;
    return clip.future;
  }

  @override
  void cancel() {}

  @override
  void cancelRequests() {}

  @override
  void stopSampling() => stopCalls++;

  @override
  Future<IdentifiedSong?> identify(Uint8List bytes) async {
    uploads++;
    return song;
  }

  @override
  Future<IdentifiedSong?> identifyShazam(Uint8List bytes) async {
    partialUploads++;
    return partialSong;
  }
}

class _Player extends Fake implements AudioPlayerService {
  @override
  MediaTrack? currentTrack;
  Duration? start;

  @override
  Future<void> playIdentified(MediaTrack track, Duration position) async {
    currentTrack = track;
    start = position;
  }
}

void main() {
  test('fingerprints PCM locally and rejects silence', () {
    final pcm = Uint8List(32000);
    expect(MusicRecognition.fingerprint(pcm), isEmpty);
    for (var i = 0; i < pcm.length; i += 8) {
      pcm[i + 1] = 4;
    }
    final signature = MusicRecognition.fingerprint(pcm.asUnmodifiableView());
    expect(signature, startsWith('data:audio/vnd.shazam.sig;base64,'));
    expect(signature.length, lessThan(pcm.length));
  });

  test('supports fractional and negative match offsets', () {
    IdentifiedSong parse(double offset) => IdentifiedSong.parse({
      'matches': [
        {'offset': offset},
      ],
      'track': {'subtitle': track.artist, 'title': track.title},
    })!;
    expect(parse(50.8844).position, const Duration(milliseconds: 50884));
    expect(parse(-1.5).position, Duration.zero);
  });

  test('matches joint credits and keeps the original version', () {
    const found = IdentifiedSong('VILLIAN & madk1d', 'ДИНАСТИЯ', Duration.zero);
    final catalog = track.copyWith(
      artist: 'VILLIAN и madk1d',
      title: 'ДИНАСТИЯ',
    );
    expect(found.match([catalog.copyWith(artist: 'VILLIAN')]), isNull);
    expect(found.match([catalog.copyWith(title: 'ДИНАСТИЯ (Live)')]), isNull);
    expect(found.match([catalog]), catalog);
    expect(
      song.match([track.copyWith(artist: '${track.artist} feat. Guest')]),
      isNotNull,
    );
  });

  test('matches only the right song and checks the timecode', () {
    expect(
      song.match([
        track.copyWith(artist: 'Tribute Band'),
        track.copyWith(title: '${track.title} (Remix)'),
        track.copyWith(duration: const Duration(seconds: 30)),
      ]),
      isNull,
    );
    expect(song.match([track]), track);
    expect(song.startPosition(track), const Duration(seconds: 57));
    expect(
      song.startPosition(track.copyWith(duration: const Duration(seconds: 55))),
      Duration.zero,
    );
    expect(IdentifiedSong.parse({'matches': []}), isNull);
    expect(
      () => IdentifiedSong.parse({'status': 'error'}),
      throwsFormatException,
    );
  });

  for (final cancel in [false, true]) {
    testWidgets(
      'recognition requires a tap and respects cancellation = $cancel',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final storage = LocalStorageService(
          await SharedPreferences.getInstance(),
        );
        await storage.toggleFavorite(track);
        final player = _Player();
        final service = _Recognition();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              localStorageServiceProvider.overrideWithValue(storage),
              recognitionProvider.overrideWithValue(service),
              audioPlayerServiceProvider.overrideWithValue(player),
            ],
            child: const MaterialApp(
              locale: Locale('ru'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: RecognitionScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(service.starts, 0);
        final button = find.byKey(const ValueKey('recognition-listen'));
        await tester.tap(button);
        await tester.pump();
        expect(service.starts, 1);
        if (cancel) await tester.tap(button);
        service.clip.complete(Uint8List(20));
        await tester.pumpAndSettle();
        expect(service.uploads, cancel ? 0 : 1);
        expect(player.start, cancel ? null : const Duration(seconds: 57));
        expect(player.currentTrack?.id, cancel ? null : track.id);
      },
    );
  }

  testWidgets('plays an early Shazam match without waiting for the full clip', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    await storage.toggleFavorite(track);
    final player = _Player();
    final service = _Recognition();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          recognitionProvider.overrideWithValue(service),
          audioPlayerServiceProvider.overrideWithValue(player),
        ],
        child: const MaterialApp(
          locale: Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecognitionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recognition-listen')));
    await tester.pump();
    service.onPartialSample?.call(Uint8List(20));
    await tester.pumpAndSettle();
    expect(service.partialUploads, 1);
    expect(service.stopCalls, 1);
    expect(service.uploads, 0);
    expect(player.currentTrack?.id, track.id);
  });

  testWidgets('retries the full sample when the early Shazam request misses', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final storage = LocalStorageService(await SharedPreferences.getInstance());
    await storage.toggleFavorite(track);
    final player = _Player();
    final service = _Recognition()..partialSong = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          recognitionProvider.overrideWithValue(service),
          audioPlayerServiceProvider.overrideWithValue(player),
        ],
        child: const MaterialApp(
          locale: Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: RecognitionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recognition-listen')));
    await tester.pump();
    service.onPartialSample?.call(Uint8List(20));
    await tester.pump();
    service.clip.complete(Uint8List(40));
    await tester.pumpAndSettle();
    expect(service.partialUploads, 1);
    expect(service.uploads, 1);
    expect(player.currentTrack?.id, track.id);
  });
}
