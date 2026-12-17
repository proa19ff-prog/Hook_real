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
  'status': 'success',
  'result': {'artist': track.artist, 'title': track.title, 'timecode': '00:57'},
})!;

class _Recognition extends Fake implements MusicRecognition {
  int starts = 0;
  final clip = Completer<Uint8List>();
  int uploads = 0;

  @override
  Future<Uint8List> sample() {
    starts++;
    return clip.future;
  }

  @override
  void cancel() {}

  @override
  Future<IdentifiedSong?> identify(Uint8List bytes) async {
    uploads++;
    return song;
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
    expect(IdentifiedSong.parse({'status': 'success', 'result': null}), isNull);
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
}
