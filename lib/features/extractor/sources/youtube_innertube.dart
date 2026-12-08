import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/media_track.dart';

/// One InnerTube client identity: what the `/player` request says it is, and
/// what the media fetch for a URL it minted has to repeat.
///
/// googlevideo bakes the client into each URL as `c=`/`cver=` and compares it
/// against the headers of the request that comes back for the bytes, so the
/// playback request must be dressed as the same client or it is throttled to
/// a crawl or refused with 403. Modeled on BitChord's `PlayerClient`.
class InnertubeClient {
  const InnertubeClient({
    required this.name,
    required this.id,
    required this.version,
    required this.userAgent,
    this.context = const {},
    this.origin,
  });

  /// `clientName` in the request context, e.g. `ANDROID_VR`.
  final String name;

  /// The numeric id sent as `X-YouTube-Client-Name`.
  final int id;
  final String version;
  final String userAgent;

  /// Extra `context.client` fields (device, OS) this client always sends.
  final Map<String, Object> context;

  /// The host a browser-shaped client runs on; native app clients send none.
  final String? origin;

  String get label => '${name}_$version';

  /// Headers the media request must carry for a URL this client minted.
  Map<String, String> mediaHeaders() => {
    'User-Agent': userAgent,
    if (origin != null) 'Origin': origin!,
    if (origin != null) 'Referer': '$origin/',
  };

  /// VisionOS 0.1 client (BitChord / InnerTubeX primary). Serves direct,
  /// unciphered audio formats (AAC M4A and Opus WebM) without PO tokens and
  /// passes sustained byte-range reads past 1 MiB. Must NOT send Origin/Referer.
  static const visionOs01 = InnertubeClient(
    name: 'VISIONOS',
    id: 101,
    version: '0.1',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 14_6) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/17.5 Safari/605.1.15',
    context: {
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice14,1',
      'osName': 'VISION_OS',
      'osVersion': '1.3',
      'platform': 'MOBILE',
    },
  );

  /// VisionOS 1.02 client (BitChord secondary). Also returns direct unciphered
  /// audio URLs without Origin/Referer on media fetches.
  static const visionOs = InnertubeClient(
    name: 'VISIONOS',
    id: 101,
    version: '1.02',
    userAgent:
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
        '(KHTML, like Gecko) Version/26.0 Safari/605.1.15',
    context: {
      'deviceMake': 'Apple',
      'deviceModel': 'RealityDevice17,1',
      'osName': 'visionOS',
      'osVersion': '26.5.23O471',
    },
  );

  /// Oculus Quest app, current build. Kept as a fallback behind VisionOS;
  /// googlevideo frequently 403s its URLs past 1 MiB, which `verifyPlayable`
  /// catches before handing anything to the player.
  static const androidVr = InnertubeClient(
    name: 'ANDROID_VR',
    id: 28,
    version: '1.65.10',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.65.10 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    context: _questContext,
  );

  /// Oculus Quest app, 1.56 (legacy fallback for stream URL header matching).
  static const androidVr156 = InnertubeClient(
    name: 'ANDROID_VR',
    id: 28,
    version: '1.56.21',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.56.21 '
        '(Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip',
    context: _questContext,
  );

  /// Oculus Quest app, 1.43 (legacy fallback for stream URL header matching).
  static const androidVrLegacy = InnertubeClient(
    name: 'ANDROID_VR',
    id: 28,
    version: '1.43.32',
    userAgent:
        'com.google.android.apps.youtube.vr.oculus/1.43.32 '
        '(Linux; U; Android 12; en_US; Quest 3; '
        'Build/SQ3A.220605.009.A1; Cronet/107.0.5284.2)',
    context: _questContext,
  );

  /// The YouTube Android app without `androidSdkVersion`, which keeps it off
  /// the PoToken-gated path.
  static const android = InnertubeClient(
    name: 'ANDROID',
    id: 3,
    version: '20.10.38',
    userAgent: 'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
    context: {'osName': 'Android', 'osVersion': '11'},
  );

  static const _questContext = <String, Object>{
    'deviceMake': 'Oculus',
    'deviceModel': 'Quest 3',
    'osName': 'Android',
    'osVersion': '12L',
    'androidSdkVersion': 32,
  };

  /// The order the clients are asked in; the last winner moves to the front.
  /// VisionOS leads (matching BitChord / InnerTubeX), avoiding the deprecated
  /// ANDROID_VR 1.43/1.56 bot checks and the 1 MiB 403 wall.
  static const catalog = [visionOs01, visionOs, android, androidVr];

  /// The client a googlevideo URL says minted it, so the media fetch can be
  /// dressed as that client whatever produced the URL.
  static InnertubeClient forStreamUrl(String url) {
    final uri = Uri.tryParse(url);
    final name = uri?.queryParameters['c']?.toUpperCase();
    final version = uri?.queryParameters['cver'];
    if (name == 'VISIONOS') {
      return version == visionOs.version ? visionOs : visionOs01;
    }
    if (name == 'ANDROID_VR') {
      for (final client in [androidVr, androidVr156, androidVrLegacy]) {
        if (client.version == version) return client;
      }
      return androidVr;
    }
    if (name == 'ANDROID') return android;
    return visionOs01;
  }

  /// Largest single range googlevideo reliably serves for [url]'s client.
  /// Mirrors BitChord's `PlayerClient.rangeBytesFor`.
  static int rangeBytesFor(String url) {
    final name = Uri.tryParse(url)?.queryParameters['c']?.toUpperCase();
    return name == 'ANDROID_VR' || (name?.startsWith('TVHTML5_SIMPLY') ?? false)
        ? 512 * 1024
        : 1024 * 1024;
  }
}

/// The player said no for a reason no other client will change.
class InnertubeUnplayableException implements Exception {
  const InnertubeUnplayableException(this.status, this.reason);
  final String status;
  final String reason;

  /// A refusal another client may not repeat ("confirm you're not a bot",
  /// login-gated variants). A content claim or a removed video is final.
  bool get isClientSpecific {
    final text = reason.toLowerCase();
    return status == 'LOGIN_REQUIRED' ||
        text.contains('bot') ||
        text.contains('sign in') ||
        text.contains('refresh');
  }

  @override
  String toString() => 'YouTube $status: $reason';
}

/// One audio-only format the player offered with a direct URL.
class InnertubeAudioFormat {
  const InnertubeAudioFormat({
    required this.itag,
    required this.url,
    required this.mimeType,
    required this.bitrate,
    this.contentLength,
  });

  final int itag;
  final String url;
  final String mimeType;
  final int bitrate;
  final int? contentLength;

  bool get isMp4 => mimeType.startsWith('audio/mp4');
  int get kbps => (bitrate / 1000).round();
  String get fileExtension => isMp4 ? 'm4a' : 'webm';
}

/// What one client's `/player` answer gave: the formats, newest-best first.
class InnertubePlayerResult {
  const InnertubePlayerResult({
    required this.client,
    required this.formats,
    this.duration,
    this.loudnessDb,
  });

  final InnertubeClient client;
  final List<InnertubeAudioFormat> formats;
  final Duration? duration;
  final double? loudnessDb;
}

/// Direct, server-less YouTube stream extraction in the BitChord manner:
/// ask InnerTube's `/player` as a native app client that is handed plain
/// (unciphered) googlevideo URLs, then dress the media fetch as that client.
///
/// Nothing here goes through an intermediate resolver: the device asks
/// YouTube itself, and the URL it gets back is played as is.
class YouTubeInnertube {
  YouTubeInnertube._();

  static const _playerUrl =
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false';
  static const _visitorUrl = 'https://www.youtube.com/sw.js_data';
  static const _visitorTtl = Duration(hours: 6);

  static String? _visitorData;
  static DateTime? _visitorAt;
  static Future<String?>? _visitorInFlight;

  /// Forget the visitor identity, e.g. after a run of bot checks: the next
  /// request mints a fresh one.
  static void resetVisitor() {
    _visitorData = null;
    _visitorAt = null;
  }

  /// The anonymous visitor id InnerTube expects alongside native clients.
  /// Without one, the VR and iOS clients are far quicker to answer "Sign in
  /// to confirm you're not a bot".
  static Future<String?> visitorData(HttpClient http) {
    final cached = _visitorData;
    final at = _visitorAt;
    if (cached != null &&
        at != null &&
        DateTime.now().difference(at) < _visitorTtl) {
      return Future.value(cached);
    }
    return _visitorInFlight ??= _fetchVisitor(http).whenComplete(
      () => _visitorInFlight = null,
    );
  }

  static final _visitorPattern = RegExp(r'^Cg[A-Za-z0-9_%-]{40,}$');

  static String? _findVisitorData(Object? node) {
    if (node is String) {
      return _visitorPattern.hasMatch(node) ? node : null;
    }
    if (node is List) {
      for (final item in node) {
        final found = _findVisitorData(item);
        if (found != null) return found;
      }
    }
    return null;
  }

  static Future<String?> _fetchVisitor(HttpClient http) async {
    try {
      final request = await http
          .getUrl(Uri.parse(_visitorUrl))
          .timeout(const Duration(seconds: 5));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        InnertubeClient.visionOs01.userAgent,
      );
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      var body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;
      if (body.startsWith(")]}'")) body = body.substring(4);
      final data = jsonDecode(body);
      final value = _findVisitorData(data);
      if (value != null && value.isNotEmpty) {
        _visitorData = value;
        _visitorAt = DateTime.now();
        return value;
      }
    } catch (_) {
      // A missing visitor id only makes a bot check likelier; carry on.
    }
    return null;
  }

  /// Ask [client] for [videoId]'s audio formats.
  static Future<InnertubePlayerResult> player(
    HttpClient http,
    InnertubeClient client,
    String videoId, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final visitor = await visitorData(http);
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': client.name,
          'clientVersion': client.version,
          'userAgent': client.userAgent,
          'hl': 'en',
          'gl': 'US',
          'timeZone': 'UTC',
          'utcOffsetMinutes': 0,
          ...client.context,
          'visitorData': ?visitor,
        },
      },
      'videoId': videoId,
      'contentCheckOk': true,
      'racyCheckOk': true,
    });
    final request = await http.postUrl(Uri.parse(_playerUrl)).timeout(timeout);
    request.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set(HttpHeaders.userAgentHeader, client.userAgent)
      ..set('X-YouTube-Client-Name', '${client.id}')
      ..set('X-YouTube-Client-Version', client.version);
    if (visitor != null) request.headers.set('X-Goog-Visitor-Id', visitor);
    if (client.origin != null) request.headers.set('Origin', client.origin!);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(timeout);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw HttpException('player HTTP ${response.statusCode}');
    }
    return parsePlayer(client, jsonDecode(text) as Map<String, dynamic>);
  }

  static const _musicSearchUrl =
      'https://music.youtube.com/youtubei/v1/search?prettyPrint=false';
  static const _webRemixVersion = '1.20260707.12.00';
  static const _webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';
  // YouTube Music "Songs" filter parameter (BitChord SearchFilter.SONGS).
  static const _musicSongsParams = 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D';

  /// Searches YouTube Music directly via `WEB_REMIX` (`music.youtube.com`),
  /// returning clean audio tracks (title, artist, album, duration, cover)
  /// without scraping regular YouTube video results.
  static Future<List<MediaTrack>> searchMusic(
    HttpClient http,
    String query, {
    int limit = 20,
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || limit <= 0) return const [];
    final visitor = await visitorData(http);
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': _webRemixVersion,
          'hl': 'en',
          'gl': 'US',
          'visitorData': ?visitor,
        },
      },
      'query': trimmed,
      'params': _musicSongsParams,
    });
    final request = await http
        .postUrl(Uri.parse(_musicSearchUrl))
        .timeout(timeout);
    request.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set(HttpHeaders.userAgentHeader, _webRemixUserAgent)
      ..set('Origin', 'https://music.youtube.com')
      ..set('Referer', 'https://music.youtube.com/')
      ..set('X-YouTube-Client-Name', '67')
      ..set('X-YouTube-Client-Version', _webRemixVersion);
    if (visitor != null) request.headers.set('X-Goog-Visitor-Id', visitor);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(timeout);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(timeout);
    if (response.statusCode != 200) {
      throw HttpException('ytmusic search HTTP ${response.statusCode}');
    }
    return parseMusicSearch(
      jsonDecode(text) as Map<String, dynamic>,
      limit: limit,
    );
  }

  /// Pure parser for a `music.youtube.com/youtubei/v1/search` answer.
  static List<MediaTrack> parseMusicSearch(
    Map<String, dynamic> json, {
    int limit = 20,
  }) {
    final results = <MediaTrack>[];
    final seen = <String>{};

    void visit(Object? node) {
      if (results.length >= limit) return;
      if (node is List) {
        for (final item in node) {
          visit(item);
          if (results.length >= limit) return;
        }
        return;
      }
      if (node is! Map) return;
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map) {
        final track = _parseMusicItem(renderer);
        if (track != null && seen.add(track.id)) {
          results.add(track);
        }
      }
      for (final value in node.values) {
        visit(value);
        if (results.length >= limit) return;
      }
    }

    visit(json['contents']);
    return results;
  }

  static Object? _at(Object? node, String key) => node is Map ? node[key] : null;

  static MediaTrack? _parseMusicItem(Map renderer) {
    final playlistItemData = _at(renderer, 'playlistItemData');
    var videoId = _at(playlistItemData, 'videoId') as String?;
    if (videoId == null || !RegExp(r'^[\w-]{11}$').hasMatch(videoId)) {
      final overlay = _at(renderer, 'overlay');
      final thumbOverlay = _at(overlay, 'musicItemThumbnailOverlayRenderer');
      final playButton = _at(_at(thumbOverlay, 'content'), 'musicPlayButtonRenderer');
      final watchEndpoint = _at(
        _at(playButton, 'playNavigationEndpoint'),
        'watchEndpoint',
      );
      videoId = _at(watchEndpoint, 'videoId') as String?;
    }
    if (videoId == null || !RegExp(r'^[\w-]{11}$').hasMatch(videoId)) {
      return null;
    }

    final cols = renderer['flexColumns'];
    if (cols is! List || cols.isEmpty) return null;
    final titleRuns = _at(
      _at(_at(cols[0], 'musicResponsiveListItemFlexColumnRenderer'), 'text'),
      'runs',
    );
    final title = _joinRuns(titleRuns).trim();
    if (title.isEmpty) return null;

    final subRuns = cols.length > 1
        ? _at(
            _at(_at(cols[1], 'musicResponsiveListItemFlexColumnRenderer'), 'text'),
            'runs',
          )
        : null;
    final subParts = _splitRuns(subRuns);
    // Typical runs: ["Artist", "Album", "3:22"] or ["Song", "Artist", "Album", "3:22"]
    Duration duration = Duration.zero;
    if (subParts.isNotEmpty) {
      final parsed = _parseDurationText(subParts.last);
      if (parsed != null) {
        duration = parsed;
        subParts.removeLast();
      }
    }
    if (duration > Duration.zero && duration.inSeconds < 45) return null;
    if (subParts.isNotEmpty &&
        const {'song', 'video', 'single', 'ep', 'трек', 'видео'}
            .contains(subParts.first.toLowerCase())) {
      subParts.removeAt(0);
    }
    final artist = subParts.isNotEmpty ? subParts.first : '';
    if (artist.isEmpty) return null;
    final album = subParts.length > 1 ? subParts[1] : null;

    var artworkUrl = '';
    final thumbs = _at(
      _at(
        _at(_at(renderer, 'thumbnail'), 'musicThumbnailRenderer'),
        'thumbnail',
      ),
      'thumbnails',
    );
    if (thumbs is List && thumbs.isNotEmpty) {
      final last = thumbs.last;
      if (last is Map && last['url'] is String) {
        artworkUrl = (last['url'] as String).replaceFirst(
          RegExp(r'=w\d+-h\d+[^\s]*$'),
          '=w544-h544-l90-rj',
        );
      }
    }

    return MediaTrack(
      id: videoId,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      artworkUrl: artworkUrl,
      source: TrackSource.youtubeMusic,
    );
  }

  static String _joinRuns(Object? runs) {
    if (runs is! List) return '';
    final buffer = StringBuffer();
    for (final run in runs) {
      if (run is Map && run['text'] is String) {
        buffer.write(run['text']);
      }
    }
    return buffer.toString();
  }

  static List<String> _splitRuns(Object? runs) {
    if (runs is! List) return <String>[];
    final full = _joinRuns(runs);
    return full
        .split(RegExp(r'\s*[•·]\s*'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  static Duration? _parseDurationText(String text) {
    final match = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})$').firstMatch(text);
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '') ?? 0;
    return Duration(hours: hours, minutes: minutes, seconds: seconds);
  }

  /// Proves [url] will play to the end, not just start: a small range at the
  /// head and another past the 1 MiB authorization boundary (or at the middle)
  /// must both come back.
  ///
  /// Some client builds are handed URLs that googlevideo serves only for the
  /// first ~1 MB and refuses with 403 after that, so a probe of the first bytes
  /// passes while the song dies half a minute in. Nothing is handed to the
  /// player until both ranges answered (BitChord's "nothing is handed to the
  /// player until bytes have been fetched").
  static Future<void> verifyPlayable(
    HttpClient http,
    String url,
    Map<String, String> headers, {
    int? contentLength,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final total =
        contentLength ?? int.tryParse(Uri.parse(url).queryParameters['clen'] ?? '');
    final ranges = <(int, int)>[(0, 16 * 1024 - 1)];
    if (total != null && total > 3 * 1024 * 1024) {
      final middle = total ~/ 2;
      ranges.add((middle, middle + 16 * 1024 - 1));
    } else if (total != null && total > 1024 * 1024 + 32 * 1024) {
      const boundary = 1024 * 1024 + 16 * 1024;
      ranges.add((boundary, boundary + 16 * 1024 - 1));
    } else if (total != null && total > 64 * 1024) {
      ranges.add((total - 32 * 1024, total - 1));
    }
    await Future.wait([
      for (final (start, end) in ranges)
        _fetchRange(http, url, headers, start, end).timeout(timeout),
    ]);
  }

  static Future<void> _fetchRange(
    HttpClient http,
    String url,
    Map<String, String> headers,
    int start,
    int end,
  ) async {
    final request = await http.getUrl(Uri.parse(url));
    headers.forEach(request.headers.set);
    request.headers
      ..set(HttpHeaders.rangeHeader, 'bytes=$start-$end')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity');
    final response = await request.close();
    if (response.statusCode != HttpStatus.partialContent &&
        response.statusCode != HttpStatus.ok) {
      await response.listen(null).cancel();
      throw HttpException('googlevideo ${response.statusCode} at byte $start');
    }
    try {
      await response.firstWhere((chunk) => chunk.isNotEmpty);
    } on StateError {
      throw HttpException('googlevideo empty at byte $start');
    }
  }

  /// Pure parser for a `/player` answer, separated for tests.
  static InnertubePlayerResult parsePlayer(
    InnertubeClient client,
    Map<String, dynamic> json,
  ) {
    final playability = json['playabilityStatus'];
    final status = playability is Map ? '${playability['status']}' : 'UNKNOWN';
    if (status != 'OK') {
      final reason = playability is Map
          ? '${playability['reason'] ?? playability['messages']?.toString() ?? ''}'
          : '';
      throw InnertubeUnplayableException(status, reason);
    }
    final streaming = json['streamingData'];
    final adaptive = streaming is Map ? streaming['adaptiveFormats'] : null;
    final formats = <InnertubeAudioFormat>[];
    if (adaptive is List) {
      for (final entry in adaptive) {
        if (entry is! Map) continue;
        final mime = '${entry['mimeType'] ?? ''}';
        final url = entry['url'];
        // Ciphered entries (signatureCipher) need the web player's JS; the
        // native clients asked here never send them, so skip any that slip in.
        if (!mime.startsWith('audio/') || url is! String || url.isEmpty) {
          continue;
        }
        if (entry['isDrc'] == true || url.contains('xtags=drc')) continue;
        final track = entry['audioTrack'];
        if (track is Map && track['audioIsDefault'] == false) continue;
        formats.add(
          InnertubeAudioFormat(
            itag: (entry['itag'] as num?)?.toInt() ?? 0,
            url: url,
            mimeType: mime,
            bitrate:
                (entry['averageBitrate'] as num?)?.toInt() ??
                (entry['bitrate'] as num?)?.toInt() ??
                0,
            contentLength: int.tryParse('${entry['contentLength'] ?? ''}'),
          ),
        );
      }
    }
    // AAC in MP4 first: it plays on every platform Hook ships to, Windows'
    // Media Foundation included, where WebM/Opus does not. Then bitrate.
    formats.sort((a, b) {
      final container = (b.isMp4 ? 1 : 0).compareTo(a.isMp4 ? 1 : 0);
      return container != 0 ? container : b.bitrate.compareTo(a.bitrate);
    });
    final details = json['videoDetails'];
    final seconds = details is Map
        ? int.tryParse('${details['lengthSeconds'] ?? ''}')
        : null;
    final config = json['playerConfig'];
    final audioConfig = config is Map ? config['audioConfig'] : null;
    return InnertubePlayerResult(
      client: client,
      formats: formats,
      duration: seconds == null ? null : Duration(seconds: seconds),
      loudnessDb: audioConfig is Map
          ? (audioConfig['loudnessDb'] as num?)?.toDouble()
          : null,
    );
  }
}
