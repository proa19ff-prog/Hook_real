import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'youtube_innertube.dart';
import 'youtube_proxy.dart';

/// A loopback server that hands the player a googlevideo stream fetched as a
/// run of bounded ranges instead of one open-ended read.
///
/// googlevideo paces a continuous response down to roughly playback speed
/// (measured: ~32 KB/s for an unbounded GET), while the same bytes asked for
/// as bounded ranges arrive at line rate (~1 MB/s, same track, same route).
/// That is the difference between a player that builds a buffer and one that
/// can only just keep up. Some clients' URLs also refuse any range wider than
/// [InnertubeClient.rangeBytesFor]. BitChord solves both with its
/// `ChunkedDataSource`; this is the same idea for just_audio, which only
/// takes a URL: the player reads `http://127.0.0.1:<port>/s/<id>` and this
/// server answers it range by range, dressed as the client that minted the
/// URL.
class GoogleVideoChunkProxy {
  GoogleVideoChunkProxy._();

  static HttpServer? _server;
  static Future<HttpServer>? _starting;
  static final Map<String, _Entry> _entries = {};
  static int _sequence = 0;
  static const _maxEntries = 64;

  /// Whether [url] is a googlevideo stream this proxy can serve: progressive,
  /// with its total size (`clen`) in the URL so every range can be bounded.
  static bool handles(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return (host == 'googlevideo.com' || host.endsWith('.googlevideo.com')) &&
        int.tryParse(uri.queryParameters['clen'] ?? '') != null;
  }

  /// A loopback URL that serves [url] in bounded ranges with [headers].
  /// Returns [url] unchanged when it is not a googlevideo stream.
  static Future<String> wrap(String url, Map<String, String> headers) async {
    if (!handles(url)) return url;
    final server = await _ensureServer();
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    if (_entries.length >= _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    final total = int.parse(Uri.parse(url).queryParameters['clen']!);
    _entries[id] = _Entry(url, headers, total);
    final mime = Uri.parse(url).queryParameters['mime'] ?? 'audio/mp4';
    final ext = mime.contains('webm') ? 'webm' : 'm4a';
    return 'http://127.0.0.1:${server.port}/s/$id.$ext';
  }

  static Future<HttpServer> _ensureServer() {
    final running = _server;
    if (running != null) return Future.value(running);
    return _starting ??= () async {
      try {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.autoCompress = false;
        server.listen(_handle, onError: (_) {});
        _server = server;
        return server;
      } finally {
        _starting = null;
      }
    }();
  }

  static Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final segment = request.uri.pathSegments.length == 2
          ? request.uri.pathSegments[1].split('.').first
          : null;
      final entry = segment == null ? null : _entries[segment];
      if (entry == null ||
          (request.method != 'GET' && request.method != 'HEAD')) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      final total = entry.total;
      var start = 0;
      var end = total - 1;
      final range = RegExp(
        r'bytes=(\d*)-(\d*)',
      ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? '');
      final ranged = range != null;
      if (range != null) {
        final a = range.group(1)!;
        final b = range.group(2)!;
        if (a.isEmpty && b.isNotEmpty) {
          start = math.max(0, total - int.parse(b));
        } else {
          start = int.tryParse(a) ?? 0;
          if (b.isNotEmpty) end = math.min(total - 1, int.parse(b));
        }
      }
      if (start >= total || start > end) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$total');
        await response.close();
        return;
      }
      final mime =
          Uri.parse(entry.url).queryParameters['mime'] ?? 'audio/mp4';
      response.statusCode = ranged ? HttpStatus.partialContent : HttpStatus.ok;
      response.headers
        ..contentType = ContentType.parse(mime)
        ..contentLength = end - start + 1
        ..set(HttpHeaders.acceptRangesHeader, 'bytes');
      if (ranged) {
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$total',
        );
      }
      if (request.method == 'HEAD') {
        await response.close();
        return;
      }
      await _pipeRanges(entry, start, end, response);
      await response.close();
    } catch (_) {
      // The player hung up (a seek or a skip) or the CDN refused a range;
      // either way this response is finished.
      try {
        await response.close();
      } catch (_) {}
    }
  }

  /// Streams bytes [start]..[end] of [entry] into [sink], one bounded
  /// upstream range at a time. A range that ends early is re-asked for the
  /// part that did not arrive; a refusal is retried once before giving up.
  static Future<void> _pipeRanges(
    _Entry entry,
    int start,
    int end,
    IOSink sink,
  ) async {
    final chunk = InnertubeClient.rangeBytesFor(entry.url);
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 8)
      ..idleTimeout = const Duration(seconds: 15)
      ..autoUncompress = false
      ..findProxy = (_) {
        final proxy = YouTubeProxyRegistry.address;
        return proxy == null ? 'DIRECT' : 'PROXY $proxy';
      };
    try {
      var position = start;
      var failures = 0;
      while (position <= end) {
        final last = math.min(end, position + chunk - 1);
        try {
          final request = await http
              .getUrl(Uri.parse(entry.url))
              .timeout(const Duration(seconds: 10));
          entry.headers.forEach(request.headers.set);
          request.headers
            ..set(HttpHeaders.rangeHeader, 'bytes=$position-$last')
            ..set(HttpHeaders.acceptEncodingHeader, 'identity');
          final response = await request.close().timeout(
            const Duration(seconds: 10),
          );
          final whole = response.statusCode == HttpStatus.ok;
          if (response.statusCode != HttpStatus.partialContent &&
              !(whole && position == 0)) {
            await response.listen(null).cancel();
            throw HttpException('range refused: ${response.statusCode}');
          }
          // A 200 is the whole file from byte 0: take only what was asked.
          final wanted = (whole ? end : last) - position + 1;
          var received = 0;
          await for (final data in response.timeout(
            const Duration(seconds: 15),
          )) {
            final room = wanted - received;
            if (room <= 0) break;
            sink.add(data.length <= room ? data : data.sublist(0, room));
            received += math.min(room, data.length);
          }
          if (received == 0) throw const HttpException('empty range');
          position += received;
          failures = 0;
        } catch (error) {
          if (++failures > 2) rethrow;
          await Future<void>.delayed(Duration(milliseconds: 300 * failures));
        }
      }
    } finally {
      http.close(force: true);
    }
  }
}

class _Entry {
  _Entry(this.url, this.headers, this.total);
  final String url;
  final Map<String, String> headers;
  final int total;
}
