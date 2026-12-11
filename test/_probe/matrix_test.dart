// ignore_for_file: avoid_print
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';

Future<int> rng(HttpClient http, String url, Map<String, String> h, int a, int b) async {
  final req = await http.getUrl(Uri.parse(url));
  h.forEach(req.headers.set);
  req.headers.set('Range', 'bytes=$a-$b');
  final res = await req.close();
  await res.drain<void>();
  return res.statusCode;
}

void main() {
  const android = (InnertubeClient(name: 'ANDROID', id: 3, version: '21.26.364', userAgent: 'com.google.android.youtube/21.26.364 (Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002; Cronet/132.0.6834.79) gzip', context: {'osName': 'Android', 'osVersion': '15', 'deviceMake': 'Google', 'deviceModel': 'Pixel 9 Pro'}));
  const android2010 = (InnertubeClient(name: 'ANDROID', id: 3, version: '20.10.38', userAgent: 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip', context: {'osName': 'Android', 'osVersion': '11'}));
  const music = (InnertubeClient(name: 'ANDROID_MUSIC', id: 21, version: '8.39.42', userAgent: 'com.google.android.apps.youtube.music/8.39.42 (Linux; U; Android 15; en_US; Pixel 9 Pro; Build/AP4A.250205.002) gzip', context: {'osName': 'Android', 'osVersion': '15', 'androidSdkVersion': 35}));
  const vr156 = (InnertubeClient(name: 'ANDROID_VR', id: 28, version: '1.56.21', userAgent: 'com.google.android.apps.youtube.vr.oculus/1.56.21 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip', context: {'deviceMake': 'Oculus', 'deviceModel': 'Quest 3', 'osName': 'Android', 'osVersion': '12L', 'androidSdkVersion': 32}));
  final clients = [InnertubeClient.androidVr, InnertubeClient.androidVrLegacy, vr156, InnertubeClient.visionOs, android, android2010, music];
  for (final id in ['dQw4w9WgXcQ', 'kJQP7kiw5Fk', 'JGwWNGJdvx8', '60ItHLz5WEA']) {
    test(id, () async {
      final http = HttpClient();
      for (final c in clients) {
        try {
          final r = await YouTubeInnertube.player(http, c, id);
          if (r.formats.isEmpty) { print('${c.label} $id NOFORMATS'); continue; }
          final f = r.formats.first; final len = f.contentLength ?? 3000000;
          print('${c.label} $id itag=${f.itag} head=${await rng(http, f.url, c.mediaHeaders(), 0, 100000)} mid=${await rng(http, f.url, c.mediaHeaders(), len ~/ 2, len ~/ 2 + 100000)} full=${await rng(http, f.url, c.mediaHeaders(), 0, len - 1)}');
        } catch (e) { print('${c.label} $id FAIL $e'); }
      }
      http.close(force: true);
    }, timeout: const Timeout(Duration(seconds: 120)));
  }
}
