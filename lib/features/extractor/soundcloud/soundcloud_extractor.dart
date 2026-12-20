import 'package:dio/dio.dart';
import 'package:hook/core/constants/api_constants.dart';

import '../../../core/diagnostics/playback_diagnostics.dart';
import '../models/media_track.dart';

/// A resolved SoundCloud stream URL plus the bitrate of its transcoding.
class ResolvedAudioStream {
  final String url;
  final int? bitrateKbps;

  const ResolvedAudioStream(this.url, {this.bitrateKbps});
}

class SoundCloudExtractor {
  final Dio _dio;
  String _clientId;
  Future<String?>? _refreshingKey;

  /// Media info captured from search responses, so starting a found track
  /// skips the extra `/tracks/{id}` round-trip.
  final Map<String, Map<String, dynamic>> _mediaCache = {};
  final Map<String, int> _playCounts = {};

  /// Play count seen in the last search response (0 when unknown).
  int playbackCount(String trackId) => _playCounts[trackId] ?? 0;

  static const _blockCooldown = Duration(minutes: 2);
  DateTime? _blockedUntil;

  /// True while SoundCloud's API is known to be unreachable from this network
  /// (TLS reset, timeouts): callers skip it instead of paying the timeout on
  /// every search and playback tap.
  bool get isTemporarilyUnavailable {
    final until = _blockedUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _blockForCooldown() {
    _blockedUntil = DateTime.now().add(_blockCooldown);
  }

  SoundCloudExtractor({Dio? dio, String? clientId})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 5),
              receiveTimeout: const Duration(seconds: 8),
            ),
          ),
      _clientId = clientId ?? ApiConstants.soundCloudFallbackClientId;

  static bool isFullTrack(Map<dynamic, dynamic> item) {
    final policy = item['policy']?.toString().toUpperCase();
    final tier = item['monetization_model']?.toString().toUpperCase();
    final duration = (item['duration'] as num?) ?? 0;
    final full = (item['full_duration'] as num?) ?? duration;
    return item['streamable'] != false &&
        policy != 'SNIP' &&
        policy != 'BLOCK' &&
        tier != 'SUB_HIGH_TIER' &&
        !(full > 45000 && duration > 0 && duration <= 35000);
  }

  static String? _nonEmptyText(Object? raw) {
    if (raw is! String) return null;
    final trimmed = raw.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String get clientId => _clientId;

  void updateClientId(String newClientId) {
    _clientId = newClientId;
  }

  /// Concurrent searches share a refresh instead of retrying with the stale ID.
  /// Returns null when no fresh ID could be obtained.
  Future<String?> refreshClientId() => _refreshingKey ??= _refreshClientId()
      .whenComplete(() => _refreshingKey = null);

  static const _mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static final _mobileClientIdPattern = RegExp(
    r'clientId"\s*:\s*"([a-zA-Z0-9]{32})"',
  );
  static final _scriptClientIdPattern = RegExp(
    r'client_id[=:][\s"]*([a-zA-Z0-9]{32})',
  );

  Future<String?> _refreshClientId() async {
    // Desktop soundcloud.com gets its TLS handshake reset on many carrier
    // networks, while the mobile site loads and embeds its live client id in
    // the Next.js runtimeConfig. Try that first; the desktop script scrape
    // stays as a fallback for networks where only the main site loads.
    final fromMobile = await _refreshFromMobileSite();
    if (fromMobile != null) return fromMobile;
    final fromScripts = await _refreshFromDesktopScripts();
    if (fromScripts != null) return fromScripts;
    // Null (never the stale id): callers cool SoundCloud down instead of
    // retrying a refused request on every search.
    return null;
  }

  String? _adoptClientId(RegExp pattern, String body) {
    final match = pattern.firstMatch(body);
    final discovered = match?.group(1);
    if (discovered == null || discovered.isEmpty) return null;
    _clientId = discovered;
    return discovered;
  }

  Future<String?> _refreshFromMobileSite() async {
    try {
      final res = await _dio
          .get<String>(
            'https://m.soundcloud.com/',
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                'User-Agent': _mobileUserAgent,
                'Accept': 'text/html,application/xhtml+xml',
              },
            ),
          )
          .timeout(const Duration(seconds: 10));
      return _adoptClientId(_mobileClientIdPattern, res.data ?? '');
    } catch (_) {
      return null;
    }
  }

  Future<String?> _refreshFromDesktopScripts() async {
    try {
      final res = await _dio
          .get<String>(
            'https://soundcloud.com',
            options: Options(
              responseType: ResponseType.plain,
              headers: {
                'User-Agent': ApiConstants.streamUserAgent,
              },
            ),
          )
          .timeout(const Duration(seconds: 10));

      final body = res.data ?? '';
      final scriptRegex = RegExp(r'<script[^>]+src="([^">]+\.js)"');
      final scriptUrls = scriptRegex
          .allMatches(body)
          .map((m) => m.group(1)!)
          .toList();

      // Check scripts starting from the end where app/vendor bundles typically live
      for (final scriptUrl in scriptUrls.reversed.take(4)) {
        try {
          final sRes = await _dio
              .get<String>(
                scriptUrl,
                options: Options(responseType: ResponseType.plain),
              )
              .timeout(const Duration(seconds: 6));

          final discovered = _adoptClientId(
            _scriptClientIdPattern,
            sRes.data ?? '',
          );
          if (discovered != null) return discovered;
        } catch (_) {}
      }
    } catch (_) {
      // Both hosts unreachable: no refresh is possible right now.
    }
    return null;
  }

  /// Searches tracks on SoundCloud API v2
  Future<List<MediaTrack>> searchTracks(
    String query, {
    int limit = 25,
    bool isRetry = false,
  }) async {
    if (!isRetry && isTemporarilyUnavailable) return [];
    try {
      final response = await _dio
          .get(
            '${ApiConstants.soundCloudApiBaseUrl}/search/tracks',
            queryParameters: {
              'q': query,
              'client_id': _clientId,
              'limit': limit,
            },
          )
          .timeout(const Duration(seconds: 12));

      final data = response.data;
      if (data == null || data['collection'] == null) {
        return [];
      }

      final collection = data['collection'] as List;
      final tracks = <MediaTrack>[];

      for (final item in collection) {
        if (item is! Map<String, dynamic>) continue;

        final id = (item['id'] ?? '').toString();
        final title = item['title'] as String? ?? 'Unknown Title';
        final user = item['user'] as Map<String, dynamic>?;
        // Label uploads carry the real performers in publisher metadata
        // (e.g. uploader "VILLIAN", artist "VILLIAN & madk1d").
        final publisherArtist =
            ((item['publisher_metadata'] as Map?)?['artist'] as String?)
                ?.trim();
        final artist = (publisherArtist != null && publisherArtist.isNotEmpty)
            ? publisherArtist
            : user?['username'] as String? ?? 'Unknown Artist';
        final durationMs = item['duration'] as int? ?? 0;
        final fullDurationMs = item['full_duration'] as int? ?? durationMs;
        if (!isFullTrack(item)) continue;

        var artworkUrl =
            item['artwork_url'] as String? ??
            user?['avatar_url'] as String? ??
            '';

        // Upscale thumbnail to 500x500 high resolution (never blurry)
        if (artworkUrl.contains('-large.')) {
          artworkUrl = artworkUrl.replaceAll('-large.', '-t500x500.');
        } else if (artworkUrl.contains('-t300x300.')) {
          artworkUrl = artworkUrl.replaceAll('-t300x300.', '-t500x500.');
        }

        final media = item['media'];
        if (media is Map &&
            (media['transcodings'] as List?)?.isNotEmpty == true) {
          if (_mediaCache.length > 500) _mediaCache.clear();
          _mediaCache[id] = {
            'media': media,
            'duration': item['duration'],
            'full_duration': item['full_duration'],
            'policy': item['policy'],
            'monetization_model': item['monetization_model'],
            'streamable': item['streamable'],
            'track_authorization': item['track_authorization'],
          };
        }
        _playCounts[id] = (item['playback_count'] as num?)?.toInt() ?? 0;

        // The permalink lets the server-side downloader (yt-dlp) reach this
        // exact upload — the numeric API id is meaningless to it.
        final permalink = item['permalink_url'] as String? ?? '';
        final verified = user?['verified'] == true;
        final publisherMeta = item['publisher_metadata'];
        final publisherMap = publisherMeta is Map ? publisherMeta : null;
        final albumTitle = publisherMap?['album_title']?.toString().trim();
        final releaseDate = _nonEmptyText(publisherMap?['release_date']) ??
            _nonEmptyText(item['display_date']) ??
            _nonEmptyText(item['created_at']);
        final userId = user?['id']?.toString();
        tracks.add(
          MediaTrack(
            id: id,
            title: title,
            artist: artist,
            album: (albumTitle != null && albumTitle.isNotEmpty)
                ? albumTitle
                : null,
            duration: Duration(
              milliseconds: fullDurationMs > 0 ? fullDurationMs : durationMs,
            ),
            artworkUrl: artworkUrl,
            source: TrackSource.soundcloud,
            streamUrl: permalink.isNotEmpty &&
                    permalink.startsWith('https://soundcloud.com/')
                ? permalink
                : null,
            playbackCount: _playCounts[id] ?? 0,
            artistId: verified && userId != null && userId.isNotEmpty
                ? 'sc_$userId'
                : null,
            isrc: _nonEmptyText(publisherMap?['isrc']),
            releaseDate: releaseDate,
            officialVia: verified ? 'soundcloud' : null,
          ),
        );
      }

      return tracks;
    } on DioException catch (dioErr) {
      if (dioErr.response?.statusCode == 401) {
        if (!isRetry) {
          final newKey = await refreshClientId();
          if (newKey != null && newKey.isNotEmpty) {
            return searchTracks(query, limit: limit, isRetry: true);
          }
        }
        // A refused client ID that cannot be refreshed will not start working
        // on the next query: back off instead of paying the timeout each time.
        _blockForCooldown();
      } else if (dioErr.response == null) {
        _blockForCooldown();
      }
      PlaybackDiagnostics.record(
        'soundcloud.search.failed',
        source: TrackSource.soundcloud.name,
        error: dioErr,
      );
      return [];
    } catch (error) {
      _blockForCooldown();
      PlaybackDiagnostics.record(
        'soundcloud.search.failed',
        source: TrackSource.soundcloud.name,
        error: error,
      );
      return [];
    }
  }

  /// Returns SoundCloud's related-track feed for a known track. The stations
  /// endpoint is not available on the current API, so this deliberately uses
  /// the track-specific related endpoint.
  Future<List<MediaTrack>> relatedTracks(
    String trackId, {
    int limit = 20,
    bool isRetry = false,
  }) async {
    if (!isRetry && isTemporarilyUnavailable) return const [];
    try {
      final response = await _dio
          .get(
            '${ApiConstants.soundCloudApiBaseUrl}/tracks/$trackId/related',
            queryParameters: {'client_id': _clientId, 'limit': limit},
          )
          .timeout(const Duration(seconds: 12));
      final collection = response.data is Map
          ? (response.data['collection'] as List? ?? const [])
          : const [];
      final tracks = <MediaTrack>[];
      for (final item in collection) {
        if (item is! Map<String, dynamic> || !isFullTrack(item)) continue;
        final id = item['id']?.toString() ?? '';
        final title = item['title']?.toString() ?? '';
        if (id.isEmpty || title.isEmpty) continue;
        final user = item['user'] is Map ? item['user'] as Map : null;
        final publisher = item['publisher_metadata'] is Map
            ? item['publisher_metadata']['artist']?.toString()
            : null;
        final artist = publisher?.trim().isNotEmpty == true
            ? publisher!.trim()
            : user?['username']?.toString() ?? 'Unknown Artist';
        final duration =
            (item['full_duration'] as num?)?.toInt() ??
            (item['duration'] as num?)?.toInt() ??
            0;
        var artwork =
            item['artwork_url']?.toString() ??
            user?['avatar_url']?.toString() ??
            '';
        artwork = artwork.replaceAll('-large.', '-t500x500.');
        _playCounts[id] = (item['playback_count'] as num?)?.toInt() ?? 0;
        final verified = user?['verified'] == true;
        final publisherMap = item['publisher_metadata'] is Map
            ? item['publisher_metadata'] as Map
            : null;
        final albumTitle = publisherMap?['album_title']?.toString().trim();
        final releaseDate = _nonEmptyText(publisherMap?['release_date']) ??
            _nonEmptyText(item['display_date']) ??
            _nonEmptyText(item['created_at']);
        final userId = user?['id']?.toString();
        final media = item['media'];
        if (media is Map &&
            (media['transcodings'] as List?)?.isNotEmpty == true) {
          _mediaCache[id] = {
            'media': media,
            'duration': item['duration'],
            'full_duration': item['full_duration'],
            'policy': item['policy'],
            'monetization_model': item['monetization_model'],
            'streamable': item['streamable'],
            'track_authorization': item['track_authorization'],
          };
        }
        tracks.add(
          MediaTrack(
            id: id,
            title: title,
            artist: artist,
            album: (albumTitle != null && albumTitle.isNotEmpty)
                ? albumTitle
                : null,
            duration: Duration(milliseconds: duration),
            artworkUrl: artwork,
            source: TrackSource.soundcloud,
            playbackCount: _playCounts[id] ?? 0,
            artistId: verified && userId != null && userId.isNotEmpty
                ? 'sc_$userId'
                : null,
            isrc: _nonEmptyText(publisherMap?['isrc']),
            releaseDate: releaseDate,
            officialVia: verified ? 'soundcloud' : null,
          ),
        );
      }
      return tracks;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        if (!isRetry) {
          final key = await refreshClientId();
          if (key != null && key.isNotEmpty) {
            return relatedTracks(trackId, limit: limit, isRetry: true);
          }
        }
        _blockForCooldown();
      } else if (error.response == null) {
        _blockForCooldown();
      }
      return const [];
    } catch (_) {
      _blockForCooldown();
      return const [];
    }
  }

  /// Resolves the actual streaming URL for a SoundCloud track by track ID.
  Future<String?> resolveAudioStreamUrl(
    String trackId, {
    bool isRetry = false,
  }) async =>
      (await resolveAudioStream(trackId, isRetry: isRetry))?.url;

  /// Same as [resolveAudioStreamUrl] but also reports the bitrate of the
  /// chosen transcoding, so downloads can show the quality they carry. With
  /// [fullFileOnly] only progressive (single-file) transcodings count: an
  /// HLS playlist is streamable by the player yet cannot be saved as one
  /// audio file without demuxing.
  Future<ResolvedAudioStream?> resolveAudioStream(
    String trackId, {
    bool isRetry = false,
    bool fullFileOnly = false,
  }) async {
    // Fast path: transcodings from the search response, one request to start.
    final cached = isRetry ? null : _mediaCache[trackId];
    if (cached != null) {
      try {
        final resolved = await _resolveFromTrackData(
          cached,
          fullFileOnly: fullFileOnly,
        );
        if (resolved != null && resolved.url.isNotEmpty) return resolved;
      } catch (_) {
        // Stale search data; fall through to the full track lookup.
      }
      _mediaCache.remove(trackId);
    }

    try {
      final trackDetailsRes = await _dio
          .get(
            '${ApiConstants.soundCloudApiBaseUrl}/tracks/$trackId',
            queryParameters: {'client_id': _clientId},
          )
          .timeout(const Duration(seconds: 10));

      final trackData = trackDetailsRes.data;
      if (trackData is! Map<String, dynamic>) return null;
      return await _resolveFromTrackData(
        trackData,
        fullFileOnly: fullFileOnly,
      );
    } on DioException catch (dioErr) {
      if (dioErr.response?.statusCode == 401) {
        if (!isRetry) {
          final newKey = await refreshClientId();
          if (newKey != null && newKey.isNotEmpty) {
            return resolveAudioStream(
              trackId,
              isRetry: true,
              fullFileOnly: fullFileOnly,
            );
          }
        }
        _blockForCooldown();
      } else if (dioErr.response == null) {
        _blockForCooldown();
      }
      Error.throwWithStackTrace(
        StateError('SoundCloud stream resolve failed for $trackId: $dioErr'),
        StackTrace.current,
      );
    } catch (e) {
      Error.throwWithStackTrace(
        StateError('SoundCloud stream resolve failed for $trackId: $e'),
        StackTrace.current,
      );
    }
  }

  /// Picks the fastest-starting playable transcoding and resolves its signed
  /// URL. Falls through to the next transcoding when one answers 404 (the
  /// `abr_sq` preset does on most tracks). With [fullFileOnly] HLS playlists
  /// are skipped entirely — see [resolveAudioStream].
  Future<ResolvedAudioStream?> _resolveFromTrackData(
    Map<String, dynamic> trackData, {
    bool fullFileOnly = false,
  }) async {
    if (!isFullTrack(trackData)) return null;
    final media = trackData['media'];
    if (media is! Map) return null;
    final transcodings = media['transcodings'] as List?;
    if (transcodings == null || transcodings.isEmpty) return null;

    final trackDurationMs = (trackData['duration'] as num?) ?? 0;
    final playable = <Map<String, dynamic>>[];
    for (final t in transcodings) {
      if (t is! Map<String, dynamic>) continue;
      final format = t['format'] as Map<String, dynamic>?;
      final protocol = (format?['protocol'] as String? ?? '').toLowerCase();
      final mimeType = (format?['mime_type'] as String? ?? '').toLowerCase();
      // Encrypted/DRM streams can't be played by a standard player.
      if (protocol.contains('encrypted') ||
          protocol.contains('drm') ||
          mimeType.contains('encrypted')) {
        continue;
      }
      playable.add(t);
    }
    if (playable.isEmpty) return null;

    // Separate full tracks from 30s preview snippets (SoundCloud Go+ previews).
    bool isFull(Map<String, dynamic> t) {
      final url = (t['url'] as String? ?? '').toLowerCase();
      final tDur = (t['duration'] as num?) ?? 0;
      final isDurationSnippet =
          trackDurationMs > 40000 && tDur > 0 && tDur <= 35000;
      return t['snipped'] != true &&
          !url.contains('/preview') &&
          !isDurationSnippet;
    }

    final candidates = playable
        .where(isFull)
        .where(
          (t) => !fullFileOnly ||
              ((t['format'] as Map?)?['protocol'] as String? ?? '') ==
                  'progressive',
        )
        .toList();
    // A preview is not a fallback for a full song, including saved Go+ entries.
    if (candidates.isEmpty) return null;

    // Progressive MP3 is one file, so the player starts after a single
    // request — and at 128 kbps it is also the best quality SoundCloud serves
    // without Go+. Plain HLS needs a playlist fetch first. `abr_sq` presets
    // currently answer 404, so they go last.
    int rank(Map<String, dynamic> t) {
      final protocol = (t['format'] as Map?)?['protocol'];
      final preset = (t['preset'] as String? ?? '').toLowerCase();
      if (protocol == 'progressive') return 0;
      if (preset.startsWith('abr')) return 3;
      if (protocol == 'hls') return preset.contains('160') ? 1 : 2;
      return 4;
    }

    int? bitrateOf(Map<String, dynamic> t) {
      final preset = (t['preset'] as String? ?? '').toLowerCase();
      if (preset.contains('160')) return 160;
      if (preset.startsWith('abr')) return 64;
      if ((t['format'] as Map?)?['protocol'] == 'progressive') return 128;
      return null;
    }

    candidates.sort((a, b) => rank(a).compareTo(rank(b)));

    final auth = trackData['track_authorization'] as String?;
    Object? lastError;
    for (final t in candidates) {
      final streamInfoUrl = t['url'] as String?;
      if (streamInfoUrl == null) continue;
      try {
        final res = await _dio
            .get(
              streamInfoUrl,
              queryParameters: {
                'client_id': _clientId,
                if (auth != null && auth.isNotEmpty)
                  'track_authorization': auth,
              },
            )
            .timeout(const Duration(seconds: 8));
        final data = res.data;
        final url = data is Map ? data['url'] as String? : null;
        if (url != null && url.isNotEmpty) {
          return ResolvedAudioStream(url, bitrateKbps: bitrateOf(t));
        }
      } on DioException catch (e) {
        // A 401 means the client_id is stale; let the caller refresh it.
        if (e.response?.statusCode == 401) rethrow;
        lastError = e;
      } catch (e) {
        lastError = e;
      }
    }
    if (lastError != null) throw lastError;
    return null;
  }

  void close() {
    _dio.close(force: true);
  }
}
