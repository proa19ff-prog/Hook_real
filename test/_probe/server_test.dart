// ignore_for_file: avoid_print
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/sources/remote_resolver_source.dart';

void main() {
  test('server', () async {
    final sw = Stopwatch()..start();
    try {
      final s = await RemoteResolverSource().resolveTrack(MediaTrack(id: 'kJQP7kiw5Fk', title: 't', artist: 'a', source: TrackSource.youtubeMusic, duration: const Duration(minutes: 3), artworkUrl: ''));
      print('OK ${sw.elapsedMilliseconds}ms ${s?.url.substring(0, 80)} enabled=${RemoteResolverSource.enabled}');
    } catch (e) { print('FAIL ${sw.elapsedMilliseconds}ms $e'); }
  }, timeout: const Timeout(Duration(seconds: 60)));
}
