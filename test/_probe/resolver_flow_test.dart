// ignore_for_file: avoid_print
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/stream_resolver.dart';

void main() {
  for (final id in ['dQw4w9WgXcQ', 'kJQP7kiw5Fk']) {
    test('flow $id', () async {
      final r = StreamResolver();
      final sw = Stopwatch()..start();
      try {
        final s = await r.resolveStream(MediaTrack(id: id, title: 't', artist: 'a', source: TrackSource.youtubeMusic, duration: const Duration(minutes: 3), artworkUrl: ''));
        print('OK $id ${sw.elapsedMilliseconds}ms host=${Uri.parse(s!.url).host} source=${s.source}');
      } catch (e) { print('FAIL $id ${sw.elapsedMilliseconds}ms ${e.toString().split('\n').first}'); }
    }, timeout: const Timeout(Duration(seconds: 90)));
  }
}
