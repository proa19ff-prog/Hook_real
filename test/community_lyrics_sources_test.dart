import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/lyrics/data/community_lyrics_sources.dart';
import 'package:hook/features/lyrics/data/lrclib_client.dart';
import 'package:hook/features/lyrics/data/lyrics_client.dart';
import 'package:hook/features/lyrics/data/lyrics_disk_cache.dart';
import 'package:hook/features/lyrics/data/netease_lyrics_source.dart';

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.routes);
  final Map<RegExp, ResponseBody Function(RequestOptions)> routes;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    for (final entry in routes.entries) {
      if (entry.key.hasMatch(options.uri.toString())) {
        return entry.value(options);
      }
    }
    return ResponseBody.fromString('', 404);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body) => ResponseBody.fromString(
  jsonEncode(body),
  200,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

ResponseBody _html(String body) => ResponseBody.fromString(
  body,
  200,
  headers: {
    Headers.contentTypeHeader: ['text/html; charset=utf-8'],
  },
);

class _MemoryDiskCache extends LyricsDiskCache {
  final Map<String, LyricsResult> store = {};

  @override
  Future<LyricsResult?> read(String key) async => store[key];

  @override
  Future<void> write(String key, LyricsResult result) async {
    if (!result.isEmpty) store[key] = result;
  }
}

void main() {
  group('QQ Music', () {
    test('picks the right artist hit and returns its synced LRC', () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'client_search_cp'): (_) => _json({
            'data': {
              'song': {
                'list': [
                  {
                    'mid': 'wrong',
                    'title': 'Династия',
                    'singer': [
                      {'name': 'Someone Else'},
                    ],
                    'interval': 180,
                  },
                  {
                    'mid': 'right',
                    'title': 'Династия',
                    'singer': [
                      {'name': 'madk1d'},
                      {'name': 'VILLIAN'},
                    ],
                    'interval': 181,
                  },
                ],
              },
            },
          }),
          RegExp(r'fcg_query_lyric_new'): (_) => _json({
            'retcode': 0,
            'lyric': '<p>[00:01.00]QQ line one&apos;s<br>[00:05.00]QQ line two</p>',
          }),
        });
      final adapter = dio.httpClientAdapter as _FakeAdapter;
      final source = QqMusicLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(
        title: 'Династия',
        artist: 'madk1d',
        duration: const Duration(seconds: 181),
      );

      expect(result, isNotNull);
      expect(result!.hasSynced, isTrue);
      expect(result.durationMs, 181000);
      final lyricCall = adapter.requests.firstWhere(
        (r) => r.uri.toString().contains('fcg_query_lyric_new'),
      );
      expect(lyricCall.uri.queryParameters['songmid'], 'right');
    });

    test('rejects a same-titled song by another artist', () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'client_search_cp'): (_) => _json({
            'data': {
              'song': {
                'list': [
                  {
                    'mid': 'm1',
                    'title': 'Династия',
                    'singer': [
                      {'name': 'Wrong Artist'},
                    ],
                    'interval': 181,
                  },
                ],
              },
            },
          }),
          RegExp(r'fcg_query_lyric_new'): (_) => _json({
            'lyric': '[00:01.00]Should never be fetched',
          }),
        });
      final adapter = dio.httpClientAdapter as _FakeAdapter;
      final source = QqMusicLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(
        title: 'Династия',
        artist: 'madk1d',
        duration: const Duration(seconds: 181),
      );

      expect(result, isNull);
      expect(
        adapter.requests.where(
          (r) => r.uri.toString().contains('fcg_query_lyric_new'),
        ),
        isEmpty,
      );
    });

    test('decodes base64 payloads when the API ignores nobase64', () async {
      final encoded = base64.encode(
        utf8.encode('[00:01.00]Base64 line one\n[00:04.00]Base64 line two'),
      );
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'client_search_cp'): (_) => _json({
            'data': {
              'song': {
                'list': [
                  {
                    'songmid': 'm1',
                    'songname': 'Song',
                    'singer': [
                      {'name': 'Artist'},
                    ],
                    'interval': 180,
                  },
                ],
              },
            },
          }),
          RegExp(r'fcg_query_lyric_new'): (_) => _json({'lyric': encoded}),
        });
      final source = QqMusicLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(title: 'Song', artist: 'Artist');
      expect(result, isNotNull);
      expect(result!.synced, contains('Base64 line one'));
    });
  });

  group('Kugou', () {
    test('searches a song, resolves the candidate and decodes LRC', () async {
      final encoded = base64.encode(
        utf8.encode('[00:01.00]Kugou line one\n[00:05.00]Kugou line two'),
      );
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'mobilecdn\.kugou\.com/api/v3/search/song'): (_) => _json({
            'data': {
              'info': [
                {
                  'hash': 'HASH1',
                  'songname': 'Династия',
                  'singername': 'madk1d、VILLIAN',
                  'duration': 180,
                  'album_audio_id': 777,
                },
              ],
            },
          }),
          RegExp(r'krcs\.kugou\.com/search'): (_) => _json({
            'candidates': [
              {'id': 'cid-1', 'accesskey': 'KEY1'},
            ],
          }),
          RegExp(r'krcs\.kugou\.com/download'): (_) => _json({
            'content': encoded,
          }),
        });
      final adapter = dio.httpClientAdapter as _FakeAdapter;
      final source = KugouLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(
        title: 'Династия',
        artist: 'madk1d',
        duration: const Duration(seconds: 180),
      );

      expect(result, isNotNull);
      expect(result!.hasSynced, isTrue);
      expect(result.durationMs, 180000);
      expect(result.synced, contains('Kugou line one'));
      final download = adapter.requests.firstWhere(
        (r) => r.uri.toString().contains('krcs.kugou.com/download'),
      );
      expect(download.uri.queryParameters['id'], 'cid-1');
      expect(download.uri.queryParameters['accesskey'], 'KEY1');
      expect(download.uri.queryParameters['fmt'], 'lrc');
    });

    test('returns null when no lyric candidate exists', () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'kugou\.com/api/v3/search/song'): (_) => _json({
            'data': {
              'info': [
                {
                  'hash': 'HASH1',
                  'songname': 'Song',
                  'singername': 'Artist',
                  'duration': 180,
                },
              ],
            },
          }),
          RegExp(r'krcs\.kugou\.com/search'): (_) => _json({
            'candidates': [],
          }),
        });
      final source = KugouLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(title: 'Song', artist: 'Artist');
      expect(result, isNull);
    });
  });

  group('Genius', () {
    test('extracts plain lyrics from the best matching song page', () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'genius\.com/api/search/multi'): (_) => _json({
            'response': {
              'sections': [
                {
                  'type': 'song',
                  'hits': [
                    {
                      'type': 'song',
                      'result': {
                        'url': '/Wrong-artist-lyrics',
                        'title': 'Династия',
                        'primary_artist': {'name': 'Wrong Artist'},
                      },
                    },
                    {
                      'type': 'song',
                      'result': {
                        'url': '/Madk1d-dinastiya-lyrics',
                        'title': 'Династия',
                        'primary_artist': {'name': 'madk1d'},
                      },
                    },
                  ],
                },
              ],
            },
          }),
          RegExp(r'genius\.com/Madk1d-dinastiya-lyrics'): (_) => _html(
            '<html><body>'
            '<div data-lyrics-container="true" class="Lyrics__Container">'
            '<span>First line<br></span>Second &amp; line &#39;quoted&#39;'
            '<div>Nested verse</div>'
            '</div>'
            '<div data-lyrics-container="true">Second block</div>'
            '</body></html>',
          ),
        });
      final source = GeniusLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(
        title: 'Династия',
        artist: 'madk1d',
      );

      expect(result, isNotNull);
      expect(result!.synced, isNull);
      expect(
        result.plain,
        "First line\nSecond & line 'quoted'\nNested verse\n\nSecond block",
      );
    });

    test('rejects hits by another artist', () async {
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter({
          RegExp(r'genius\.com/api/search/multi'): (_) => _json({
            'response': {
              'sections': [
                {
                  'type': 'song',
                  'hits': [
                    {
                      'type': 'song',
                      'result': {
                        'url': '/Wrong-lyrics',
                        'title': 'Династия',
                        'primary_artist': {'name': 'Wrong Artist'},
                      },
                    },
                  ],
                },
              ],
            },
          }),
          RegExp(r'genius\.com/Wrong-lyrics'): (_) => _html(
            '<div data-lyrics-container="true">Never fetched</div>',
          ),
        });
      final adapter = dio.httpClientAdapter as _FakeAdapter;
      final source = GeniusLyricsSource(dio: dio);
      addTearDown(source.close);

      final result = await source.fetch(title: 'Династия', artist: 'madk1d');
      expect(result, isNull);
      expect(
        adapter.requests.where((r) => r.uri.path.contains('Wrong-lyrics')),
        isEmpty,
      );
    });
  });

  group('LyricsClient integration', () {
    LyricsClient buildClient({_FakeAdapter? qqAdapter, _FakeAdapter? kugouAdapter}) {
      final empty = _FakeAdapter({});
      return LyricsClient(
        netease: NeteaseLyricsSource(dio: Dio()..httpClientAdapter = empty),
        lrclib: LrclibSource(dio: Dio()..httpClientAdapter = empty),
        qqMusic: QqMusicLyricsSource(
          dio: Dio()..httpClientAdapter = qqAdapter ?? _FakeAdapter({}),
        ),
        kugou: KugouLyricsSource(
          dio: Dio()..httpClientAdapter = kugouAdapter ?? _FakeAdapter({}),
        ),
        diskCache: _MemoryDiskCache(),
      );
    }

    test('auto mode uses QQ Music LRC when higher-priority sources miss', () async {
      final qqAdapter = _FakeAdapter({
        RegExp(r'client_search_cp'): (_) => _json({
          'data': {
            'song': {
              'list': [
                {
                  'mid': 'm1',
                  'title': 'Song',
                  'singer': [
                    {'name': 'Artist'},
                  ],
                  'interval': 180,
                },
              ],
            },
          },
        }),
        RegExp(r'fcg_query_lyric_new'): (_) => _json({
          'lyric': '[00:01.00]QQ synced line one\n[00:05.00]QQ synced line two',
        }),
      });
      // Fixtures disable Gemini-style live sources such as Genius by default.
      final client = buildClient(qqAdapter: qqAdapter);
      addTearDown(client.close);

      final result = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:qq-auto',
      );

      expect(result, isNotNull);
      expect(result!.sourceName, 'QQ Music');
      expect(result.isRealSync, isTrue);
      expect(result.lines.first.text, 'QQ synced line one');
    });

    test('explicit Kugou preference returns Kugou LRC only', () async {
      final encoded = base64.encode(utf8.encode('[00:01.00]Kugou explicit line'));
      final kugouAdapter = _FakeAdapter({
        RegExp(r'mobilecdn\.kugou\.com/api/v3/search/song'): (_) => _json({
          'data': {
            'info': [
              {
                'hash': 'H1',
                'songname': 'Song',
                'singername': 'Artist',
                'duration': 180,
              },
            ],
          },
        }),
        RegExp(r'krcs\.kugou\.com/search'): (_) => _json({
          'candidates': [
            {'id': '1', 'accesskey': 'k'},
          ],
        }),
        RegExp(r'krcs\.kugou\.com/download'): (_) => _json({'content': encoded}),
      });
      final client = buildClient(kugouAdapter: kugouAdapter);
      addTearDown(client.close);

      final result = await client.fetchLyrics(
        trackName: 'Song',
        artistName: 'Artist',
        duration: const Duration(seconds: 180),
        trackKey: 'yt:kugou-explicit',
        source: LyricsSourcePreference.kugou,
      );

      expect(result, isNotNull);
      expect(result!.sourceName, 'Kugou');
      expect(result.lines.first.text, 'Kugou explicit line');
    });
  });
}
