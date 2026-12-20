import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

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
        text.contains('refresh') ||
        // VISIONOS and embedded clients report an age-gated video as a plain
        // "This video is unavailable"; another client still names the real
        // reason (LOGIN_REQUIRED / "inappropriate for some users").
        _isGenericUnavailable;
  }

  bool get _isGenericUnavailable {
    final text = reason.toLowerCase();
    return status == 'UNPLAYABLE' &&
        (text.isEmpty || text.contains('video is unavailable'));
  }

  /// YouTube asks for a signed-in account because the video is age-gated.
  bool get isAgeRestricted {
    if (status != 'LOGIN_REQUIRED' &&
        status != 'UNPLAYABLE' &&
        status != 'ERROR') {
      return false;
    }
    final text = reason.toLowerCase();
    return RegExp(
      r'\bage\b|age[- ]?(?:gate|restrict|verif|check)|inappropriate',
    ).hasMatch(text);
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

/// Matching artist hit from a YouTube Music artist search.
class InnertubeArtistSearchHit {
  const InnertubeArtistSearchHit({
    required this.browseId,
    required this.name,
    required this.avatarUrl,
    this.subscriberText = '',
  });

  final String browseId;
  final String name;
  final String avatarUrl;
  final String subscriberText;
}

/// An album or single/EP entry on an artist's discography shelf.
class InnertubeArtistRelease {
  const InnertubeArtistRelease({
    required this.title,
    required this.browseId,
    required this.artworkUrl,
    this.subtitle = '',
    this.isSingle = false,
  });

  final String title;
  final String browseId;
  final String artworkUrl;
  final String subtitle;
  final bool isSingle;
}

/// A related artist card parsed from YouTube Music's similar artists shelf.
class InnertubeRelatedArtist {
  const InnertubeRelatedArtist({
    required this.name,
    required this.browseId,
    required this.avatarUrl,
    this.subtitle = '',
  });

  final String name;
  final String browseId;
  final String avatarUrl;
  final String subtitle;
}

/// Rich artist profile pulled from YouTube Music's `browse` endpoint.
class InnertubeArtistProfile {
  const InnertubeArtistProfile({
    required this.name,
    required this.browseId,
    this.bannerUrl = '',
    this.avatarUrl = '',
    this.subscriberText = '',
    this.description = '',
    this.topSongs = const [],
    this.albums = const [],
    this.singles = const [],
    this.similarArtists = const [],
  });

  final String name;
  final String browseId;
  final String bannerUrl;
  final String avatarUrl;
  final String subscriberText;
  final String description;
  final List<MediaTrack> topSongs;
  final List<InnertubeArtistRelease> albums;
  final List<InnertubeArtistRelease> singles;
  final List<InnertubeRelatedArtist> similarArtists;

  /// Best visual for the top full-bleed hero and palette extraction.
  String get bestArtworkUrl =>
      bannerUrl.isNotEmpty ? bannerUrl : avatarUrl;

  /// Most recent featured release (latest album first, otherwise latest single).
  InnertubeArtistRelease? get featuredRelease =>
      albums.firstOrNull ?? singles.firstOrNull;
}

/// Tracklist and header metadata for a YouTube Music album or single.
class InnertubeAlbumDetails {
  const InnertubeAlbumDetails({
    required this.title,
    required this.artist,
    required this.subtitle,
    required this.artworkUrl,
    required this.browseId,
    required this.tracks,
  });

  final String title;
  final String artist;
  final String subtitle;
  final String artworkUrl;
  final String browseId;
  final List<MediaTrack> tracks;
}

/// One shared deadline for a multi-leg request, so stacked network legs can
/// never add up past the caller's timeout.
class _Deadline {
  _Deadline(Duration budget) : _end = DateTime.now().add(budget);

  final DateTime _end;

  Duration get remaining {
    final left = _end.difference(DateTime.now());
    return left < const Duration(milliseconds: 250)
        ? const Duration(milliseconds: 250)
        : left;
  }

  Duration capped(Duration cap) {
    final left = remaining;
    return left < cap ? left : cap;
  }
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
  static const _visitorRetryAfter = Duration(minutes: 2);

  static String? _visitorData;
  static DateTime? _visitorAt;
  static DateTime? _visitorFailedAt;
  static Future<String?>? _visitorInFlight;

  /// Forget the visitor identity, e.g. after a run of bot checks: the next
  /// request mints a fresh one.
  static void resetVisitor() {
    _visitorData = null;
    _visitorAt = null;
    _visitorFailedAt = null;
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
    final failedAt = _visitorFailedAt;
    if (failedAt != null &&
        DateTime.now().difference(failedAt) < _visitorRetryAfter) {
      return Future.value(null);
    }
    final inFlight = _visitorInFlight;
    if (inFlight != null) return inFlight;
    final future = _fetchVisitor(http);
    _visitorInFlight = future;
    future.whenComplete(() {
      if (identical(_visitorInFlight, future)) _visitorInFlight = null;
    });
    return future;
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
    final deadline = _Deadline(const Duration(seconds: 4));
    try {
      final request = await http
          .getUrl(Uri.parse(_visitorUrl))
          .timeout(deadline.remaining);
      request.headers.set(
        HttpHeaders.userAgentHeader,
        InnertubeClient.visionOs01.userAgent,
      );
      final response = await request.close().timeout(deadline.remaining);
      var body = await response
          .transform(utf8.decoder)
          .join()
          .timeout(deadline.remaining);
      if (response.statusCode != 200) {
        _visitorFailedAt = DateTime.now();
        return null;
      }
      if (body.startsWith(")]}'")) body = body.substring(4);
      final data = jsonDecode(body);
      final value = _findVisitorData(data);
      if (value != null && value.isNotEmpty) {
        _visitorData = value;
        _visitorAt = DateTime.now();
        _visitorFailedAt = null;
        return value;
      }
    } catch (_) {
      // A missing visitor id only makes a bot check likelier; carry on.
    }
    // Remember the miss briefly: without it every search and player call
    // pays the full visitor timeout again.
    _visitorFailedAt = DateTime.now();
    return null;
  }

  /// Ask [client] for [videoId]'s audio formats.
  static Future<InnertubePlayerResult> player(
    HttpClient http,
    InnertubeClient client,
    String videoId, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final deadline = _Deadline(timeout);
    final visitor = await visitorData(http).timeout(
      deadline.capped(const Duration(milliseconds: 1500)),
      onTimeout: () => null,
    );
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
    final request = await http
        .postUrl(Uri.parse(_playerUrl))
        .timeout(deadline.remaining);
    request.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set(HttpHeaders.userAgentHeader, client.userAgent)
      ..set('X-YouTube-Client-Name', '${client.id}')
      ..set('X-YouTube-Client-Version', client.version);
    if (visitor != null) request.headers.set('X-Goog-Visitor-Id', visitor);
    if (client.origin != null) request.headers.set('Origin', client.origin!);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(deadline.remaining);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(deadline.remaining);
    if (response.statusCode != 200) {
      throw HttpException('player HTTP ${response.statusCode}');
    }
    return parsePlayer(client, jsonDecode(text) as Map<String, dynamic>);
  }

  static const _musicBaseUrl = 'https://music.youtube.com/youtubei/v1';
  static const _webRemixVersion = '1.20260707.12.00';
  static const _webRemixUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36';
  // YouTube Music "Songs" filter parameter (BitChord SearchFilter.SONGS).
  static const _musicSongsParams = 'EgWKAQIIAWoKEAMQBBAJEAoQBQ%3D%3D';
  // YouTube Music "Artists" filter parameter.
  static const _musicArtistsParams = 'EgWKAQIgAWoKEAMQBBAJEAoQBQ%3D%3D';

  static final Map<String, InnertubeArtistSearchHit?> _artistHitCache = {};
  static final Map<String, InnertubeArtistProfile> _artistProfileCache = {};
  static final Map<String, Future<InnertubeArtistProfile?>> _profileInFlight =
      {};
  static final Map<String, InnertubeAlbumDetails> _albumCache = {};
  static final Map<String, Future<String?>> _avatarInFlight = {};

  /// Test seam: when set, replaces the network profile request.
  @visibleForTesting
  static Future<InnertubeArtistProfile?> Function(
    String artistName, {
    String? browseId,
    String hl,
    String gl,
    Duration timeout,
  })? profileFetcherOverride;

  /// Test seam: when set, replaces the network avatar request.
  @visibleForTesting
  static Future<String?> Function(String artistName)? avatarFetcherOverride;

  static String? cachedArtistAvatar(String artistName) {
    final key = artistName.trim().toLowerCase();
    if (key.isEmpty) return null;
    final profile = _artistProfileCache[key];
    if (profile != null && profile.bestArtworkUrl.isNotEmpty) {
      return profile.bestArtworkUrl;
    }
    final hit = _artistHitCache[key];
    if (hit != null && hit.avatarUrl.isNotEmpty) {
      return hit.avatarUrl;
    }
    return null;
  }

  static Future<Map<String, dynamic>> _postWebRemix(
    HttpClient http,
    String endpoint,
    Map<String, Object?> payload, {
    String hl = 'en',
    String gl = 'US',
    Duration timeout = const Duration(seconds: 7),
  }) async {
    final deadline = _Deadline(timeout);
    final visitor = await visitorData(http).timeout(
      deadline.capped(const Duration(milliseconds: 1500)),
      onTimeout: () => null,
    );
    final body = jsonEncode({
      'context': {
        'client': {
          'clientName': 'WEB_REMIX',
          'clientVersion': _webRemixVersion,
          'hl': hl,
          'gl': gl,
          'visitorData': ?visitor,
        },
      },
      ...payload,
    });
    final request = await http
        .postUrl(Uri.parse('$_musicBaseUrl/$endpoint?prettyPrint=false'))
        .timeout(deadline.remaining);
    request.headers
      ..set(HttpHeaders.contentTypeHeader, 'application/json')
      ..set(HttpHeaders.userAgentHeader, _webRemixUserAgent)
      ..set('Origin', 'https://music.youtube.com')
      ..set('Referer', 'https://music.youtube.com/')
      ..set('X-YouTube-Client-Name', '67')
      ..set('X-YouTube-Client-Version', _webRemixVersion);
    if (visitor != null) request.headers.set('X-Goog-Visitor-Id', visitor);
    request.add(utf8.encode(body));
    final response = await request.close().timeout(deadline.remaining);
    final text = await response
        .transform(utf8.decoder)
        .join()
        .timeout(deadline.remaining);
    if (response.statusCode != 200) {
      throw HttpException('ytmusic $endpoint HTTP ${response.statusCode}');
    }
    return jsonDecode(text) as Map<String, dynamic>;
  }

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
    final json = await _postWebRemix(
      http,
      'search',
      {'query': trimmed, 'params': _musicSongsParams},
      timeout: timeout,
    );
    return parseMusicSearch(json, limit: limit);
  }

  /// Finds the best matching YouTube Music artist channel (`UC...` browseId)
  /// and portrait thumbnail for [artistName].
  static Future<InnertubeArtistSearchHit?> searchArtist(
    HttpClient http,
    String artistName, {
    String hl = 'ru',
    String gl = 'RU',
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final trimmed = artistName.trim();
    if (trimmed.isEmpty) return null;
    final cacheKey = trimmed.toLowerCase();
    if (_artistHitCache.containsKey(cacheKey)) {
      return _artistHitCache[cacheKey];
    }
    try {
      final json = await _postWebRemix(
        http,
        'search',
        {'query': trimmed, 'params': _musicArtistsParams},
        hl: hl,
        gl: gl,
        timeout: timeout,
      );
      final hit = parseArtistSearch(json, preferredName: trimmed);
      if (_artistHitCache.length >= 120) {
        _artistHitCache.remove(_artistHitCache.keys.first);
      }
      _artistHitCache[cacheKey] = hit;
      return hit;
    } catch (_) {
      return null;
    }
  }

  /// Fetches and caches the full YouTube Music artist profile (hero banner,
  /// top songs, albums, singles, similar artists, bio) for [artistName] or an
  /// explicit [browseId].
  static Future<InnertubeArtistProfile?> fetchArtistProfile(
    String artistName, {
    String? browseId,
    String hl = 'ru',
    String gl = 'RU',
    Duration timeout = const Duration(seconds: 8),
  }) {
    final trimmed = artistName.trim();
    if (trimmed.isEmpty && (browseId == null || browseId.isEmpty)) {
      return Future.value(null);
    }
    final cacheKey = (browseId != null && browseId.isNotEmpty)
        ? 'id:${browseId.trim()}|$hl'
        : 'name:${trimmed.toLowerCase()}|$hl';
    final cached = _artistProfileCache[cacheKey];
    if (cached != null) return Future.value(cached);
    // The screen and the resolver ask for the same artist at the same time;
    // share one request instead of hitting YouTube Music twice.
    final inFlight = _profileInFlight[cacheKey];
    if (inFlight != null) return inFlight;
    final future = _fetchArtistProfileUncached(
      trimmed,
      browseId: browseId,
      hl: hl,
      gl: gl,
      timeout: timeout,
    ).timeout(
      timeout * 2 + const Duration(seconds: 1),
      onTimeout: () => null,
    ).whenComplete(() {
      // Must stay void: returning Map.remove's result would hand back this
      // very future and whenComplete would wait on itself forever.
      _profileInFlight.remove(cacheKey);
    });
    _profileInFlight[cacheKey] = future;
    return future;
  }

  static Future<InnertubeArtistProfile?> _fetchArtistProfileUncached(
    String trimmed, {
    String? browseId,
    String hl = 'ru',
    String gl = 'RU',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final override = profileFetcherOverride;
    if (override != null) {
      return override(
        trimmed,
        browseId: browseId,
        hl: hl,
        gl: gl,
        timeout: timeout,
      );
    }
    final cacheKey = (browseId != null && browseId.isNotEmpty)
        ? 'id:${browseId.trim()}|$hl'
        : 'name:${trimmed.toLowerCase()}|$hl';
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'DIRECT';
    try {
      var targetId = browseId?.trim();
      InnertubeArtistSearchHit? hit;
      if (targetId == null || targetId.isEmpty) {
        hit = await searchArtist(
          http,
          trimmed,
          hl: hl,
          gl: gl,
          timeout: timeout,
        );
        targetId = hit?.browseId;
      }
      if (targetId == null || targetId.isEmpty) return null;

      final json = await _postWebRemix(
        http,
        'browse',
        {'browseId': targetId},
        hl: hl,
        gl: gl,
        timeout: timeout,
      );
      final profile = parseArtistBrowse(
        json,
        browseId: targetId,
        fallbackName: trimmed,
        fallbackAvatarUrl: hit?.avatarUrl ?? '',
        fallbackSubscribers: hit?.subscriberText ?? '',
      );
      if (profile != null) {
        if (_artistProfileCache.length >= 60) {
          _artistProfileCache.remove(_artistProfileCache.keys.first);
        }
        _artistProfileCache[cacheKey] = profile;
        if (trimmed.isNotEmpty) {
          _artistProfileCache['name:${trimmed.toLowerCase()}|$hl'] = profile;
          if (profile.bestArtworkUrl.isNotEmpty) {
            _artistHitCache[trimmed.toLowerCase()] = InnertubeArtistSearchHit(
              browseId: targetId,
              name: profile.name,
              avatarUrl: profile.avatarUrl.isNotEmpty
                  ? profile.avatarUrl
                  : profile.bannerUrl,
              subscriberText: profile.subscriberText,
            );
          }
        }
      }
      return profile;
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  /// Fetches tracks and header metadata for an album/single (`MPREb_...`).
  static Future<InnertubeAlbumDetails?> fetchAlbumDetails(
    String browseId, {
    String fallbackArtist = '',
    String fallbackTitle = '',
    String fallbackArtworkUrl = '',
    String hl = 'ru',
    String gl = 'RU',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final id = browseId.trim();
    if (id.isEmpty) return null;
    final cacheKey = '$id|$hl';
    final cached = _albumCache[cacheKey];
    if (cached != null) return cached;

    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'DIRECT';
    try {
      final json = await _postWebRemix(
        http,
        'browse',
        {'browseId': id},
        hl: hl,
        gl: gl,
        timeout: timeout,
      );
      final details = parseAlbumBrowse(
        json,
        browseId: id,
        fallbackArtist: fallbackArtist,
        fallbackTitle: fallbackTitle,
        fallbackArtworkUrl: fallbackArtworkUrl,
      );
      if (details != null) {
        if (_albumCache.length >= 60) {
          _albumCache.remove(_albumCache.keys.first);
        }
        _albumCache[cacheKey] = details;
      }
      return details;
    } catch (_) {
      return null;
    } finally {
      http.close(force: true);
    }
  }

  /// Resolves a crisp portrait/avatar URL for [artistName] via YouTube Music
  /// first, falling back to Deezer's public artist search when needed.
  static Future<String?> resolveArtistAvatar(String artistName) {
    final trimmed = artistName.trim();
    if (trimmed.isEmpty) return Future.value(null);
    final cached = cachedArtistAvatar(trimmed);
    if (cached != null && cached.isNotEmpty) return Future.value(cached);
    final key = trimmed.toLowerCase();
    final existing = _avatarInFlight[key];
    if (existing != null) return existing;
    final future = _resolveArtistAvatarUncached(trimmed)
        .timeout(const Duration(seconds: 9), onTimeout: () => null)
        .whenComplete(() {
      // Void callback on purpose: returning the removed future deadlocks.
      _avatarInFlight.remove(key);
    });
    _avatarInFlight[key] = future;
    return future;
  }

  static Future<String?> _resolveArtistAvatarUncached(String artistName) async {
    final override = avatarFetcherOverride;
    if (override != null) return override(artistName);
    final http = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..idleTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'DIRECT';
    try {
      final hit = await searchArtist(http, artistName);
      if (hit != null && hit.avatarUrl.isNotEmpty) return hit.avatarUrl;

      // Secondary public fallback: Deezer artist portraits (`picture_xl`).
      final uri = Uri.https('api.deezer.com', '/search/artist', {
        'q': artistName,
        'limit': '3',
      });
      final req = await http.getUrl(uri).timeout(const Duration(seconds: 4));
      final res = await req.close().timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final text = await res
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 4));
        final decoded = jsonDecode(text);
        final list = decoded is Map ? decoded['data'] : null;
        if (list is List && list.isNotEmpty) {
          final wanted = artistName.toLowerCase();
          Map? chosen;
          for (final item in list) {
            if (item is! Map) continue;
            final name = '${item['name'] ?? ''}'.trim().toLowerCase();
            if (name == wanted) {
              chosen = item;
              break;
            }
          }
          // An inexact Deezer hit has the same problem as a wrong YouTube
          // channel: "madkid" would wear the Japanese band's portrait.
          if (chosen == null) return null;
          final pic = (chosen['picture_xl'] ??
                  chosen['picture_big'] ??
                  chosen['picture_medium'])
              ?.toString()
              .trim();
          if (pic != null && pic.isNotEmpty && !pic.contains('/artist//')) {
            _artistHitCache[wanted] = InnertubeArtistSearchHit(
              browseId: '',
              name: '${chosen['name'] ?? artistName}',
              avatarUrl: pic,
              subscriberText: '',
            );
            return pic;
          }
        }
      }
    } catch (_) {
      // Fall back cleanly to track artwork on failure.
    } finally {
      http.close(force: true);
    }
    return null;
  }

  /// Pure parser for a YouTube Music artist search answer.
  static InnertubeArtistSearchHit? parseArtistSearch(
    Map<String, dynamic> json, {
    String preferredName = '',
  }) {
    final hits = <InnertubeArtistSearchHit>[];
    void visit(Object? node) {
      if (node is List) {
        for (final item in node) {
          visit(item);
        }
        return;
      }
      if (node is! Map) return;
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map) {
        final browseEndpoint = _at(
          _at(renderer, 'navigationEndpoint'),
          'browseEndpoint',
        );
        final browseId = _at(browseEndpoint, 'browseId') as String?;
        final pageType = _at(
          _at(
            _at(browseEndpoint, 'browseEndpointContextSupportedConfigs'),
            'browseEndpointContextMusicConfig',
          ),
          'pageType',
        );
        if (browseId != null &&
            browseId.isNotEmpty &&
            (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
                browseId.startsWith('UC'))) {
          final cols = renderer['flexColumns'];
          final name = cols is List && cols.isNotEmpty
              ? _joinRuns(
                  _at(
                    _at(
                      _at(cols[0], 'musicResponsiveListItemFlexColumnRenderer'),
                      'text',
                    ),
                    'runs',
                  ),
                ).trim()
              : '';
          final sub = cols is List && cols.length > 1
              ? _joinRuns(
                  _at(
                    _at(
                      _at(cols[1], 'musicResponsiveListItemFlexColumnRenderer'),
                      'text',
                    ),
                    'runs',
                  ),
                ).trim()
              : '';
          final avatar = _extractBestThumbnailUrl(
            _at(renderer, 'thumbnail'),
            preferSquare: true,
          );
          if (name.isNotEmpty) {
            hits.add(
              InnertubeArtistSearchHit(
                browseId: browseId,
                name: name,
                avatarUrl: avatar,
                subscriberText: sub,
              ),
            );
          }
        }
      }
      for (final v in node.values) {
        visit(v);
      }
    }

    visit(json['contents']);
    if (hits.isEmpty) return null;
    final wanted = preferredName.trim().toLowerCase();
    if (wanted.isNotEmpty) {
      for (final hit in hits) {
        if (hit.name.trim().toLowerCase() == wanted) return hit;
      }
      // A "close enough" first hit is how "madkid" ends up on the Japanese
      // band MADKID's page. YouTube ranks by popularity, not by exact
      // spelling; a first result that doesn't even spell the query right is
      // worse than no profile at all.
      return null;
    }
    return hits.first;
  }

  /// Pure parser for a YouTube Music artist `/browse` answer.
  static InnertubeArtistProfile? parseArtistBrowse(
    Map<String, dynamic> json, {
    required String browseId,
    String fallbackName = '',
    String fallbackAvatarUrl = '',
    String fallbackSubscribers = '',
  }) {
    final headerMap = _at(json, 'header');
    final immersive = _at(headerMap, 'musicImmersiveHeaderRenderer');
    final visual = _at(headerMap, 'musicVisualHeaderRenderer');
    final header = (immersive is Map ? immersive : null) ??
        (visual is Map ? visual : null);

    var name = _joinRuns(_at(_at(header, 'title'), 'runs')).trim();
    if (name.isEmpty) name = fallbackName.trim();
    if (name.isEmpty) return null;

    final bannerThumbs = _at(header, 'thumbnail') ??
        _at(header, 'foregroundThumbnail');
    final bannerUrl = _extractBestThumbnailUrl(bannerThumbs, preferSquare: false);
    final headerSquareUrl = _extractBestThumbnailUrl(
      _at(header, 'foregroundThumbnail') ?? _at(header, 'thumbnail'),
      preferSquare: true,
    );
    final avatarUrl = fallbackAvatarUrl.isNotEmpty
        ? fallbackAvatarUrl
        : headerSquareUrl;

    var subscribers = _joinRuns(
      _at(
        _at(
          _at(
            _at(header, 'subscriptionButton'),
            'subscribeButtonRenderer',
          ),
          'subscriberCountText',
        ),
        'runs',
      ),
    ).trim();
    if (subscribers.isEmpty) subscribers = fallbackSubscribers;

    var description = _cleanBioDescription(
      _joinRuns(_at(_at(header, 'description'), 'runs')),
    );

    final topSongs = <MediaTrack>[];
    final seenSongs = <String>{};
    final albums = <InnertubeArtistRelease>[];
    final singles = <InnertubeArtistRelease>[];
    final similarArtists = <InnertubeRelatedArtist>[];

    void visit(Object? node) {
      if (node is List) {
        for (final item in node) {
          visit(item);
        }
        return;
      }
      if (node is! Map) return;

      final shelf = node['musicShelfRenderer'];
      if (shelf is Map && shelf['contents'] is List) {
        for (final entry in shelf['contents'] as List) {
          final renderer = _at(entry, 'musicResponsiveListItemRenderer');
          if (renderer is Map) {
            final track = _parseMusicItem(
              renderer,
              fallbackArtist: name,
              fallbackArtistId: browseId,
              defaultOfficialVia: 'channel',
            );
            if (track != null && seenSongs.add(track.id)) {
              topSongs.add(track);
            }
          }
        }
      }

      final carousel = node['musicCarouselShelfRenderer'];
      if (carousel is Map && carousel['contents'] is List) {
        final carouselTitle = _joinRuns(
          _at(
            _at(
              _at(_at(carousel, 'header'), 'musicCarouselShelfBasicHeaderRenderer'),
              'title',
            ),
            'runs',
          ),
        ).trim().toLowerCase();
        final isSinglesSection = carouselTitle.contains('сингл') ||
            carouselTitle.contains('single') ||
            carouselTitle.contains('ep');

        for (final entry in carousel['contents'] as List) {
          final twoRow = _at(entry, 'musicTwoRowItemRenderer');
          if (twoRow is! Map) continue;
          final aspect = '${twoRow['aspectRatio'] ?? ''}';
          if (aspect.contains('RECTANGLE')) continue; // skip 16:9 music videos

          final titleNav = _at(
            (_at(_at(twoRow, 'title'), 'runs') as List?)?.firstOrNull,
            'navigationEndpoint',
          );
          final navEndpoint = titleNav ?? _at(twoRow, 'navigationEndpoint');
          final browseEndpoint = _at(navEndpoint, 'browseEndpoint');
          final itemBrowseId = _at(browseEndpoint, 'browseId') as String? ?? '';
          final pageType = _at(
            _at(
              _at(browseEndpoint, 'browseEndpointContextSupportedConfigs'),
              'browseEndpointContextMusicConfig',
            ),
            'pageType',
          )?.toString() ?? '';

          final itemTitle =
              _joinRuns(_at(_at(twoRow, 'title'), 'runs')).trim();
          if (itemTitle.isEmpty) continue;
          final subtitle =
              _joinRuns(_at(_at(twoRow, 'subtitle'), 'runs')).trim();
          final thumbUrl = _extractBestThumbnailUrl(
            _at(twoRow, 'thumbnailRenderer'),
            preferSquare: true,
          );

          if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' ||
              itemBrowseId.startsWith('UC')) {
            similarArtists.add(
              InnertubeRelatedArtist(
                name: itemTitle,
                browseId: itemBrowseId,
                avatarUrl: thumbUrl,
                subtitle: subtitle,
              ),
            );
          } else if (pageType == 'MUSIC_PAGE_TYPE_ALBUM' ||
              itemBrowseId.startsWith('MPREb_')) {
            final lowerSub = subtitle.toLowerCase();
            final looksSingle = isSinglesSection ||
                lowerSub.contains('сингл') ||
                lowerSub.contains('single') ||
                lowerSub.contains('мини-альбом') ||
                lowerSub.contains('ep');
            final release = InnertubeArtistRelease(
              title: itemTitle,
              browseId: itemBrowseId,
              artworkUrl: thumbUrl,
              subtitle: subtitle,
              isSingle: looksSingle,
            );
            if (looksSingle) {
              singles.add(release);
            } else {
              albums.add(release);
            }
          }
        }
      }

      if (description.isEmpty) {
        final descShelf = node['musicDescriptionShelfRenderer'];
        if (descShelf is Map) {
          description = _cleanBioDescription(
            _joinRuns(_at(_at(descShelf, 'description'), 'runs')),
          );
        }
      }

      for (final value in node.values) {
        visit(value);
      }
    }

    visit(json['contents']);

    return InnertubeArtistProfile(
      name: name,
      browseId: browseId,
      bannerUrl: bannerUrl,
      avatarUrl: avatarUrl,
      subscriberText: subscribers,
      description: description,
      topSongs: List.unmodifiable(topSongs),
      albums: List.unmodifiable(albums),
      singles: List.unmodifiable(singles),
      similarArtists: List.unmodifiable(similarArtists),
    );
  }

  /// Pure parser for a YouTube Music album/single `/browse` answer.
  static InnertubeAlbumDetails? parseAlbumBrowse(
    Map<String, dynamic> json, {
    required String browseId,
    String fallbackArtist = '',
    String fallbackTitle = '',
    String fallbackArtworkUrl = '',
  }) {
    var title = fallbackTitle.trim();
    var subtitle = '';
    var artist = fallbackArtist.trim();
    var artworkUrl = fallbackArtworkUrl;
    final tracks = <MediaTrack>[];
    final seen = <String>{};

    void findMeta(Object? node) {
      if (node is List) {
        for (final item in node) {
          findMeta(item);
        }
        return;
      }
      if (node is! Map) return;
      final respHeader = node['musicResponsiveHeaderRenderer'];
      if (respHeader is Map) {
        final headerTitle =
            _joinRuns(_at(_at(respHeader, 'title'), 'runs')).trim();
        if (headerTitle.isNotEmpty) title = headerTitle;
        final headerSub =
            _joinRuns(_at(_at(respHeader, 'subtitle'), 'runs')).trim();
        if (headerSub.isNotEmpty) subtitle = headerSub;
        final strap =
            _joinRuns(_at(_at(respHeader, 'straplineTextOne'), 'runs')).trim();
        if (strap.isNotEmpty) artist = strap;
        final thumb = _extractBestThumbnailUrl(
          _at(respHeader, 'thumbnail'),
          preferSquare: true,
        );
        if (thumb.isNotEmpty) artworkUrl = thumb;
      }
      for (final v in node.values) {
        findMeta(v);
      }
    }

    findMeta(json['header'] ?? json['contents']);

    void visitTracks(Object? node) {
      if (node is List) {
        for (final item in node) {
          visitTracks(item);
        }
        return;
      }
      if (node is! Map) return;
      final renderer = node['musicResponsiveListItemRenderer'];
      if (renderer is Map) {
        final track = _parseMusicItem(
          renderer,
          fallbackArtist: artist,
          fallbackAlbum: title,
          fallbackArtworkUrl: artworkUrl,
          defaultOfficialVia: 'ytm',
        );
        if (track != null && seen.add(track.id)) {
          tracks.add(track);
        }
      }
      for (final v in node.values) {
        visitTracks(v);
      }
    }

    visitTracks(json['contents']);
    if (tracks.isEmpty && title.isEmpty) return null;

    return InnertubeAlbumDetails(
      title: title.isNotEmpty ? title : (tracks.firstOrNull?.album ?? ''),
      artist: artist,
      subtitle: subtitle,
      artworkUrl: artworkUrl,
      browseId: browseId,
      tracks: List.unmodifiable(tracks),
    );
  }

  static String _cleanBioDescription(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';
    // Drop trailing Wikipedia license boilerplate cleanly.
    final wikiIndex = text.indexOf(RegExp(r'\n\s*(?:Источник|Source):\s*Wikipedia', caseSensitive: false));
    if (wikiIndex > 0) {
      text = text.substring(0, wikiIndex).trim();
    }
    return text;
  }

  static String _extractBestThumbnailUrl(
    Object? thumbnailContainer, {
    required bool preferSquare,
  }) {
    final thumbs = _at(
      _at(
        _at(thumbnailContainer, 'musicThumbnailRenderer'),
        'thumbnail',
      ),
      'thumbnails',
    );
    if (thumbs is! List || thumbs.isEmpty) return '';
    final last = thumbs.last;
    if (last is! Map || last['url'] is! String) return '';
    var url = last['url'] as String;
    if (preferSquare &&
        (url.contains('googleusercontent.com') || url.contains('ggpht.com'))) {
      url = url.replaceFirst(RegExp(r'=w\d+-h\d+[^\s]*$'), '=w544-h544-l90-rj');
    }
    return url;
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
        // Everything the songs tab returns is YouTube Music's own catalog
        // entry; its subtitle does not always repeat the "Song" type chip, so
        // the shelf itself is the platform evidence.
        final track = _parseMusicItem(renderer, defaultOfficialVia: 'ytm');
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

  static const _itemTypeMarkers = {
    'song',
    'video',
    'single',
    'ep',
    'трек',
    'видео',
    'песня',
    'клип',
  };

  /// Extracts the artist's YouTube channel id (`UC...`) from the subtitle
  /// runs. YouTube Music attaches the artist's browse endpoint to the artist
  /// runs before the first `•` separator, so two performers sharing a name
  /// can still be told apart by channel.
  static String? _artistBrowseIdFromRuns(Object? runs) {
    if (runs is! List) return null;
    final separator = RegExp(r'[•·]');
    var started = false;
    for (final run in runs) {
      if (run is! Map) continue;
      final text = run['text'];
      if (text is String && separator.hasMatch(text)) {
        if (started) break;
        continue;
      }
      final label = (text is String ? text : '').trim().toLowerCase();
      if (!started && _itemTypeMarkers.contains(label)) continue;
      started = true;
      final browse = _at(_at(run, 'navigationEndpoint'), 'browseEndpoint');
      final id = _at(browse, 'browseId');
      if (id is! String || id.isEmpty) continue;
      final pageType = _at(
        _at(
          _at(browse, 'browseEndpointContextSupportedConfigs'),
          'browseEndpointContextMusicConfig',
        ),
        'pageType',
      );
      if (pageType == 'MUSIC_PAGE_TYPE_ARTIST' || id.startsWith('UC')) {
        return id;
      }
    }
    return null;
  }

  static MediaTrack? _parseMusicItem(
    Map renderer, {
    String? fallbackArtist,
    String? fallbackArtistId,
    String? fallbackAlbum,
    String? fallbackArtworkUrl,
    String? defaultOfficialVia,
  }) {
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
    if (duration == Duration.zero) {
      final fixedCols = renderer['fixedColumns'];
      if (fixedCols is List && fixedCols.isNotEmpty) {
        final fixedText = _joinRuns(
          _at(
            _at(
              _at(fixedCols[0], 'musicResponsiveListItemFixedColumnRenderer'),
              'text',
            ),
            'runs',
          ),
        ).trim();
        final parsed = _parseDurationText(fixedText);
        if (parsed != null) duration = parsed;
      }
    }
    if (duration > Duration.zero && duration.inSeconds < 45) return null;
    final itemType = subParts.isNotEmpty ? subParts.first.toLowerCase() : '';
    if (subParts.isNotEmpty && _itemTypeMarkers.contains(itemType)) {
      subParts.removeAt(0);
    }
    final artist = subParts.isNotEmpty
        ? subParts.first
        : (fallbackArtist?.trim() ?? '');
    if (artist.isEmpty) return null;
    final artistId = _artistBrowseIdFromRuns(subRuns) ?? fallbackArtistId;
    var album = subParts.length > 1 ? subParts[1] : null;
    if (album == null && cols.length > 3) {
      final col3 = _joinRuns(
        _at(
          _at(_at(cols[3], 'musicResponsiveListItemFlexColumnRenderer'), 'text'),
          'runs',
        ),
      ).trim();
      if (col3.isNotEmpty && _parseDurationText(col3) == null) {
        album = col3;
      }
    }
    album ??= (fallbackAlbum != null && fallbackAlbum.isNotEmpty)
        ? fallbackAlbum
        : null;

    // Columns after the subtitle can carry the global popularity counter
    // ("30 млн прослушиваний"), which ranks popular uploads above covers.
    var playbackCount = 0;
    for (var i = 2; i < cols.length; i++) {
      final runs = _at(
        _at(_at(cols[i], 'musicResponsiveListItemFlexColumnRenderer'), 'text'),
        'runs',
      );
      playbackCount = _parsePlayCount(runs);
      if (playbackCount > 0) break;
    }

    var artworkUrl = _extractBestThumbnailUrl(
      _at(renderer, 'thumbnail'),
      preferSquare: true,
    );
    if (artworkUrl.isEmpty && fallbackArtworkUrl != null) {
      artworkUrl = fallbackArtworkUrl;
    }

    final cleanArtistId = (artistId != null && artistId.isNotEmpty)
        ? artistId
        : null;
    // Official evidence comes from the item type YouTube Music itself labels
    // (Song/Single/EP/Album on the Songs tab, Video on an artist channel) or
    // from the artist shelf the item was read from. Plain text search hits
    // carry nothing and stay unverified uploads.
    String? officialVia;
    if (itemType == 'song' ||
        itemType == 'трек' ||
        itemType == 'песня' ||
        itemType == 'single' ||
        itemType == 'ep' ||
        itemType == 'album') {
      officialVia = 'ytm';
    } else if (itemType == 'video' ||
        itemType == 'видео' ||
        itemType == 'клип') {
      officialVia =
          (cleanArtistId != null && cleanArtistId.startsWith('UC'))
          ? 'channel'
          : null;
    } else if (itemType.isEmpty &&
        cleanArtistId != null &&
        cleanArtistId.startsWith('UC') &&
        album != null &&
        album.isNotEmpty) {
      officialVia = 'ytm';
    }
    officialVia ??= defaultOfficialVia;

    return MediaTrack(
      id: videoId,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      artworkUrl: artworkUrl,
      source: TrackSource.youtubeMusic,
      artistId: cleanArtistId,
      playbackCount: playbackCount,
      officialVia: officialVia,
    );
  }

  static final _playCountLabel = RegExp(
    r'прослушиван|слушател|play|view|listen',
    caseSensitive: false,
  );

  // The trailing lookahead keeps a bare unit letter ("30M", "5k") from
  // matching the start of an unrelated word.
  static final _playCountValue = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(миллиард\w*|млрд|миллион\w*|млн|тысяч\w*|тыс|billion|million|thousand|bn|[kmb])(?![a-zа-яё])',
    caseSensitive: false,
    unicode: true,
  );

  /// Parses a YouTube Music counter like "30 млн прослушиваний" into an
  /// integer; returns 0 when [runs] hold no play count.
  static int _parsePlayCount(Object? runs) {
    final text = _joinRuns(runs).replaceAll('\u00a0', ' ').trim();
    if (text.isEmpty || !_playCountLabel.hasMatch(text)) return 0;
    final match = _playCountValue.firstMatch(text);
    double? value;
    if (match != null) {
      final base = double.tryParse(match.group(1)!.replaceAll(',', '.'));
      final unit = match.group(2)!.toLowerCase();
      final multiplier = unit.startsWith('миллиард') ||
              unit.startsWith('млрд') ||
              unit.startsWith('billion') ||
              unit == 'bn' ||
              unit == 'b'
          ? 1000000000.0
          : unit.startsWith('миллион') ||
                  unit.startsWith('млн') ||
                  unit.startsWith('million') ||
                  unit == 'm'
              ? 1000000.0
              : unit.startsWith('тысяч') ||
                      unit.startsWith('тыс') ||
                      unit.startsWith('thousand') ||
                      unit == 'k'
                  ? 1000.0
                  : 1.0;
      value = base == null ? null : base * multiplier;
    } else {
      value = double.tryParse(
        RegExp(r'\d+').firstMatch(text)?.group(0) ?? '',
      );
    }
    if (value == null || value.isNaN || value.isInfinite || value <= 0) {
      return 0;
    }
    return value.round();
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
    // Both ranges must pass. If one is refused, try the next format now
    // instead of waiting for the other range's network timeout.
    await Future.wait([
      for (final (start, end) in ranges)
        _fetchRange(http, url, headers, start, end).timeout(timeout),
    ], eagerError: true);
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
