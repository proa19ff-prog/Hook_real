// ignore_for_file: avoid_print
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/sources/googlevideo_chunk_proxy.dart';
import 'package:hook/features/extractor/sources/youtube_music_source.dart';

void main() {
  for (final id in ['dQw4w9WgXcQ', 'kJQP7kiw5Fk', '9bZkp7q19f0', 'hTWKbfoikeg', 'fJ9rUzIMcZQ']) {
    test('direct $id', () async {
      final src = YouTubeMusicSource();
      final sw = Stopwatch()..start();
      try {
        final r = await src.resolveTrack(MediaTrack(id: id, title: 't', artist: 'a', source: TrackSource.youtubeMusic, duration: const Duration(minutes: 3), artworkUrl: ''));
        final t1 = sw.elapsedMilliseconds;
        final c = Uri.parse(r!.url).queryParameters['c'];
        final local = await GoogleVideoChunkProxy.wrap(r.url, r.headers);
        final http = HttpClient();
        final req = await http.getUrl(Uri.parse(local));
        req.headers.set('Range', 'bytes=0-');
        final res = await req.close();
        var n = 0; final s2 = Stopwatch()..start();
        await for (final d in res) { n += d.length; }
        print('OK $id resolve=${t1}ms c=$c ${r.bitrateKbps}kbps proxy=${res.statusCode} ${res.headers.value('content-range')} read ${n}B in ${s2.elapsedMilliseconds}ms');
        http.close(force: true);
      } catch (e) {
        print('FAIL $id ${sw.elapsedMilliseconds}ms: ${e.toString().split('\n').first}');
      } finally { src.close(); }
    }, timeout: const Timeout(Duration(seconds: 120)));
  }
}
