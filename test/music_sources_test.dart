import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/soundcloud/soundcloud_extractor.dart';
import 'package:hook/features/extractor/sources/audius_source.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';
import 'package:hook/features/extractor/sources/youtube_music_source.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import 'support/fake_music_sources.dart';

Map<String, dynamic> audiusRecord({
  String id = 'track',
  Map<String, dynamic> extra = const {},
}) => {
  'id': id,
  'title': 'A full song',
  'user': {'name': 'An artist'},
  'duration': 158,
  'is_streamable': true,
  'is_stream_gated': false,
  'access': {'stream': true},
  'artwork': {'480x480': 'https://image.example/cover.jpg'},
  ...extra,
};

void main() {
  test('SoundCloud rejects restricted and preview records', () {
    expect(
      SoundCloudExtractor.isFullTrack({'duration': 158000, 'streamable': true}),
      isTrue,
    );
    for (final data in [
      {'policy': 'SNIP'},
      {'policy': 'BLOCK'},
      {'streamable': false},
      {'monetization_model': 'SUB_HIGH_TIER'},
      {'duration': 30000, 'full_duration': 158000},
    ]) {
      expect(SoundCloudExtractor.isFullTrack(data), isFalse);
    }
  });

  test(
    'a saved SoundCloud track with only preview transcodings resolves to null',
    () async {
      final adapter = FakeHttpAdapter(
        (request) => jsonResponse({
          'duration': 158000,
          'media': {
            'transcodings': [
              {
                'url': 'https://api.example/preview',
                'snipped': true,
                'duration': 30000,
                'format': {
                  'protocol': 'progressive',
                  'mime_type': 'audio/mpeg',
                },
              },
            ],
          },
        }),
      );
      final source = SoundCloudExtractor(
        dio: Dio()..httpClientAdapter = adapter,
      );
      addTearDown(source.close);
      expect(await source.resolveAudioStreamUrl('123'), isNull);
      expect(adapter.requests, hasLength(1));
    },
  );

  test('SoundCloud selects full unencrypted audio instead of an advertised preview', () async {
    final adapter = FakeHttpAdapter((request) {
      if (request.uri.path == '/tracks/123') {
        return jsonResponse({
          'duration': 158000,
          'track_authorization': 'public-track-token',
          'media': {
            'transcodings': [
              {
                'url': 'https://api.example/preview',
                'snipped': true,
                'format': {
                  'protocol': 'progressive',
                  'mime_type': 'audio/mpeg',
                },
              },
              {
                'url': 'https://api.example/locked',
                'format': {
                  'protocol': 'encrypted_hls',
                  'mime_type': 'audio/mpeg',
                },
              },
              {
                'url': 'https://api.example/full',
                'duration': 158000,
                'format': {
                  'protocol': 'progressive',
                  'mime_type': 'audio/mpeg',
                },
              },
            ],
          },
        });
      }
      expect(request.uri.path, '/full');
      expect(
        request.queryParameters['track_authorization'],
        'public-track-token',
      );
      return jsonResponse({'url': 'https://cdn.example/full.mp3'});
    });
    final source = SoundCloudExtractor(dio: Dio()..httpClientAdapter = adapter);
    addTearDown(source.close);
    expect(
      await source.resolveAudioStreamUrl('123'),
      'https://cdn.example/full.mp3',
    );
    expect(adapter.requests, hasLength(2));
  });

  test(
    'Audius filters paid, gated, inaccessible and malformed tracks',
    () async {
      final adapter = FakeHttpAdapter((request) {
        expect(request.queryParameters['query'], 'A song');
        expect(request.queryParameters['app_name'], 'Hook');
        return jsonResponse({
          'data': [
            audiusRecord(),
            audiusRecord(id: 'gated', extra: {'is_stream_gated': true}),
            audiusRecord(
              id: 'blocked',
              extra: {
                'access': {'stream': false},
              },
            ),
            audiusRecord(
              id: 'conditions',
              extra: {
                'stream_conditions': {'usdc_purchase': {}},
              },
            ),
            audiusRecord(id: 'download-only', extra: {'is_streamable': false}),
            audiusRecord(id: 'zero', extra: {'duration': 0}),
            audiusRecord(
              id: 'paid-download-free-stream',
              extra: {'is_download_gated': true},
            ),
          ],
        });
      });
      final source = AudiusSource(dio: Dio()..httpClientAdapter = adapter);
      addTearDown(source.close);
      final results = await source.searchTracks('A song');
      expect(results.map((track) => track.id), [
        'track',
        'paid-download-free-stream',
      ]);
      expect(results.first.duration, const Duration(seconds: 158));
      expect(results.first.source, TrackSource.audius);
    },
  );

  test('Audius rechecks access for a previously saved track', () async {
    final saved = AudiusSource.fromJson(audiusRecord())!;
    final adapter = FakeHttpAdapter((request) {
      expect(request.uri.path, '/v1/tracks/track');
      return jsonResponse({
        'data': [
          audiusRecord(extra: {'is_stream_gated': true}),
        ],
      });
    });
    final source = AudiusSource(dio: Dio()..httpClientAdapter = adapter);
    addTearDown(source.close);
    expect(await source.resolveTrack(saved), isNull);
    expect(adapter.requests, hasLength(1));
  });

  test('Audius returns its public full-stream endpoint only for accessible records', () async {
    final adapter = FakeHttpAdapter(
      (_) => jsonResponse({
        'data': [audiusRecord()],
      }),
    );
    final source = AudiusSource(dio: Dio()..httpClientAdapter = adapter);
    addTearDown(source.close);
    final stream = await source.resolveTrack(
      AudiusSource.fromJson(audiusRecord())!,
    );
    expect(stream?.source, TrackSource.audius);
    expect(Uri.parse(stream!.url).path, '/v1/tracks/track/stream');
    expect(stream.duration, const Duration(seconds: 158));
  });

  test(
    'YouTube upload noise is normalized without erasing version identity',
    () {
      expect(
        YouTubeMusicSource.cleanArtist('Post Malone - Topic'),
        'Post Malone',
      );
      expect(YouTubeMusicSource.cleanArtist('PostMaloneVEVO'), 'PostMalone');
      expect(
        YouTubeMusicSource.cleanTitle(
          'Post Malone - Sunflower (Official Audio)',
          'Post Malone',
        ),
        'Sunflower',
      );
      expect(
        YouTubeMusicSource.cleanTitle(
          'Sunflower (Remix) [Official Video]',
          'Post Malone',
        ),
        'Sunflower (Remix)',
      );
      expect(
        YouTubeMusicSource.cleanTitle('Sunflower (Live)', 'Post Malone'),
        'Sunflower (Live)',
      );
    },
  );

  test(
    'YouTube metadata distinguishes full tracks from livestreams and shorts',
    () {
      Video video({int seconds = 158, bool live = false}) => Video(
        VideoId('abcdefghijk'),
        'Sunflower',
        'Post Malone - Topic',
        ChannelId('UC${List.filled(22, 'a').join()}'),
        null,
        null,
        null,
        '',
        Duration(seconds: seconds),
        const ThumbnailSet('abcdefghijk'),
        const [],
        const Engagement(100, 20, 0),
        live,
      );
      final full = YouTubeMusicSource.fromVideo(video());
      expect(full?.source, TrackSource.youtubeMusic);
      expect(full?.artist, 'Post Malone');
      expect(full?.duration, const Duration(seconds: 158));
      expect(full?.playbackCount, 100);
      expect(YouTubeMusicSource.fromVideo(video(seconds: 30)), isNull);
      expect(YouTubeMusicSource.fromVideo(video(live: true)), isNull);
    },
  );

  test(
    'new source keys round-trip without changing the legacy YouTube migration',
    () {
      for (final source in [TrackSource.youtubeMusic, TrackSource.audius]) {
        final track = MediaTrack(
          id: 'same',
          title: 'Song',
          artist: 'Artist',
          duration: const Duration(seconds: 158),
          artworkUrl: '',
          source: source,
        );
        expect(MediaTrack.fromJson(track.toJson()).source, source);
      }
      expect(
        MediaTrack.fromJson({'source': 'youtube', 'id': 'legacy'}).source,
        TrackSource.spotify,
      );
    },
  );

  test('InnertubeClient.forStreamUrl selects matching VISIONOS and Android clients', () {
    expect(
      InnertubeClient.forStreamUrl(
        'https://rr1---sn.googlevideo.com/videoplayback?c=VISIONOS&cver=0.1',
      ),
      same(InnertubeClient.visionOs01),
    );
    expect(
      InnertubeClient.forStreamUrl(
        'https://rr1---sn.googlevideo.com/videoplayback?c=VISIONOS&cver=1.02',
      ),
      same(InnertubeClient.visionOs),
    );
    expect(
      InnertubeClient.forStreamUrl(
        'https://rr1---sn.googlevideo.com/videoplayback?c=ANDROID&cver=20.10.38',
      ),
      same(InnertubeClient.android),
    );
    expect(
      InnertubeClient.forStreamUrl('https://rr1---sn.googlevideo.com/videoplayback'),
      same(InnertubeClient.visionOs01),
    );
  });

  test('YouTubeInnertube.parseMusicSearch parses WEB_REMIX songs and filters short clips', () {
    final json = {
      'contents': {
        'tabbedSearchResultsRenderer': {
          'tabs': [
            {
              'tabRenderer': {
                'content': {
                  'sectionListRenderer': {
                    'contents': [
                      {
                        'musicShelfRenderer': {
                          'contents': [
                            {
                              'musicResponsiveListItemRenderer': {
                                'playlistItemData': {'videoId': 'dQw4w9WgXcQ'},
                                'thumbnail': {
                                  'musicThumbnailRenderer': {
                                    'thumbnail': {
                                      'thumbnails': [
                                        {
                                          'url':
                                              'https://lh3.googleusercontent.com/abc=w120-h120-l90-rj',
                                        },
                                      ],
                                    },
                                  },
                                },
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Never Gonna Give You Up'},
                                        ],
                                      },
                                    },
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Song'},
                                          {'text': ' • '},
                                          {'text': 'Rick Astley'},
                                          {'text': ' • '},
                                          {'text': 'Whenever You Need Somebody'},
                                          {'text': ' • '},
                                          {'text': '3:33'},
                                        ],
                                      },
                                    },
                                  },
                                ],
                              },
                            },
                            {
                              'musicResponsiveListItemRenderer': {
                                'playlistItemData': {'videoId': 'short123456'},
                                'flexColumns': [
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Short Clip'},
                                        ],
                                      },
                                    },
                                  },
                                  {
                                    'musicResponsiveListItemFlexColumnRenderer': {
                                      'text': {
                                        'runs': [
                                          {'text': 'Someone'},
                                          {'text': ' • '},
                                          {'text': '0:25'},
                                        ],
                                      },
                                    },
                                  },
                                ],
                              },
                            },
                          ],
                        },
                      },
                    ],
                  },
                },
              },
            },
          ],
        },
      },
    };

    final tracks = YouTubeInnertube.parseMusicSearch(json);
    expect(tracks, hasLength(1));
    final track = tracks.first;
    expect(track.id, 'dQw4w9WgXcQ');
    expect(track.title, 'Never Gonna Give You Up');
    expect(track.artist, 'Rick Astley');
    expect(track.album, 'Whenever You Need Somebody');
    expect(track.duration, const Duration(minutes: 3, seconds: 33));
    expect(
      track.artworkUrl,
      'https://lh3.googleusercontent.com/abc=w544-h544-l90-rj',
    );
    expect(track.source, TrackSource.youtubeMusic);
  });

  test('songs-tab search results are catalog evidence even without a type chip', () {
    final json = {
      'contents': {
        'musicShelfRenderer': {
          'contents': [
            {
              'musicResponsiveListItemRenderer': {
                'playlistItemData': {'videoId': 'aaaaaaaaaaa'},
                'flexColumns': [
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {'text': 'Honey Bunny (Numb)'},
                        ],
                      },
                    },
                  },
                  {
                    'musicResponsiveListItemFlexColumnRenderer': {
                      'text': {
                        'runs': [
                          {'text': '9mice'},
                          {'text': ' • '},
                          {'text': 'Honey Bunny (Numb) - Single'},
                          {'text': ' • '},
                          {'text': '2:38'},
                        ],
                      },
                    },
                  },
                ],
              },
            },
          ],
        },
      },
    };

    final tracks = YouTubeInnertube.parseMusicSearch(json);
    expect(tracks, hasLength(1));
    expect(tracks.single.artist, '9mice');
    expect(tracks.single.duration, const Duration(minutes: 2, seconds: 38));
    expect(tracks.single.officialVia, 'ytm');
  });

  test('age-gated YouTube refusals are told apart from generic unavailable ones', () {
    const generic = InnertubeUnplayableException(
      'UNPLAYABLE',
      'This video is unavailable',
    );
    // VISIONOS reports an 18+ video like a deleted one; another client may
    // still name the real reason, so this one is worth retrying.
    expect(generic.isClientSpecific, isTrue);
    expect(generic.isAgeRestricted, isFalse);

    const removed = InnertubeUnplayableException(
      'UNPLAYABLE',
      'This video has been removed by the uploader',
    );
    expect(removed.isClientSpecific, isFalse);

    for (final reason in [
      'This video may be inappropriate for some users.',
      'Sign in to confirm your age',
    ]) {
      const status = 'LOGIN_REQUIRED';
      final refusal = InnertubeUnplayableException(status, reason);
      expect(refusal.isAgeRestricted, isTrue, reason: reason);
      expect(refusal.isClientSpecific, isTrue, reason: reason);
    }
    expect(
      const InnertubeUnplayableException(
        'LOGIN_REQUIRED',
        "Sign in to confirm you're not a bot",
      ).isAgeRestricted,
      isFalse,
    );
  });

  test('SoundCloud refreshes an expired client id from the mobile site', () async {
    const freshId = 'KKzJxmw11tYpCs6T24P4uUYhqmjalG6M';
    final adapter = FakeHttpAdapter((request) {
      if (request.uri.host == 'api-v2.soundcloud.com') {
        if (request.uri.queryParameters['client_id'] != freshId) {
          return jsonResponse({'error': 'unauthorized'}, status: 401);
        }
        return jsonResponse({
          'collection': [
            {
              'id': 2301921164,
              'title': 'так похуй',
              'user': {'username': 'madk1d'},
              'duration': 108000,
              'full_duration': 108088,
              'streamable': true,
              'policy': 'ALLOW',
              'permalink_url': 'https://soundcloud.com/madkiddddd/tak-po',
              'media': {
                'transcodings': [
                  {
                    'url': 'https://api.example/full',
                    'format': {
                      'protocol': 'hls',
                      'mime_type': 'audio/mpeg',
                    },
                  },
                ],
              },
            },
          ],
        });
      }
      if (request.uri.host == 'm.soundcloud.com') {
        return ResponseBody.fromString(
          '<html><script>self.__next_f.push({"runtimeConfig":'
          '{"apiWebHost":"api-mobi.soundcloud.com","clientId":"$freshId"}})'
          '</script></html>',
          200,
          headers: {
            Headers.contentTypeHeader: ['text/html; charset=utf-8'],
          },
        );
      }
      return jsonResponse({'error': 'unexpected'}, status: 404);
    });
    final source = SoundCloudExtractor(
      dio: Dio()..httpClientAdapter = adapter,
      clientId: 'stale0000000000000000000000000000',
    );
    addTearDown(source.close);

    final tracks = await source.searchTracks('madk1d так похуй');
    expect(tracks.single.id, '2301921164');
    expect(tracks.single.artist, 'madk1d');
    expect(source.clientId, freshId);
    expect(adapter.requests.map((r) => r.uri.host).toList(), [
      'api-v2.soundcloud.com',
      'm.soundcloud.com',
      'api-v2.soundcloud.com',
    ]);
  });

  test('a refused client id that cannot be refreshed cools SoundCloud down', () async {
    final adapter = FakeHttpAdapter((request) {
      if (request.uri.host == 'api-v2.soundcloud.com') {
        return jsonResponse({'error': 'unauthorized'}, status: 401);
      }
      return ResponseBody.fromString('blocked', 503);
    });
    final source = SoundCloudExtractor(
      dio: Dio()..httpClientAdapter = adapter,
      clientId: 'stale0000000000000000000000000000',
    );
    addTearDown(source.close);

    expect(await source.searchTracks('first'), isEmpty);
    expect(source.isTemporarilyUnavailable, isTrue);
    final requests = adapter.requests.length;
    expect(await source.searchTracks('second'), isEmpty);
    expect(adapter.requests.length, requests);
  });
}
