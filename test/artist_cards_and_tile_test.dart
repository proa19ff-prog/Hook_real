import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hook/core/storage/audio_cache_manager.dart';
import 'package:hook/core/storage/local_storage_service.dart';
import 'package:hook/features/audio_player/data/audio_player_service.dart';
import 'package:hook/features/audio_player/presentation/player_state_provider.dart';
import 'package:hook/features/audio_player/presentation/spotify_track_tile.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/sources/youtube_innertube.dart';
import 'package:hook/features/extractor/stream_resolver.dart';
import 'package:hook/features/library/presentation/library_provider.dart';
import 'package:hook/features/search/presentation/artist_screen.dart';
import 'package:hook/features/theme_engine/domain/hook_theme.dart';
import 'package:hook/features/theme_engine/presentation/track_artwork.dart';
import 'package:hook/l10n/generated/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Audio extends Fake implements AudioPlayerService {
  @override
  List<MediaTrack> get trackQueue => const [];
  @override
  Stream<int> get queueChanges => const Stream.empty();
  @override
  void prefetch(Iterable<MediaTrack> tracks, {int deep = 1}) {}
}

class _Cache extends Fake implements AudioCacheManager {
  @override
  Future<List<CachedTrack>> getCachedTracks() async => const [];
}

class _Resolver extends Fake implements StreamResolver {
  _Resolver(this.tracks);
  final List<MediaTrack> tracks;

  @override
  MediaTrack artistSong(MediaTrack song, Iterable<MediaTrack> releases) => song;

  @override
  Future<List<MediaTrack>> artistTracks(
    String artistName, {
    int limit = 50,
    String? browseId,
  }) async => tracks;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final theme = HookTheme.fromJson({});
  const track = MediaTrack(
    id: 't1',
    title: 'Never Gonna Give You Up',
    artist: 'Rick Astley',
    duration: Duration(minutes: 3, seconds: 33),
    artworkUrl: '',
    source: TrackSource.youtubeMusic,
  );

  late LocalStorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = LocalStorageService(await SharedPreferences.getInstance());
  });

  Widget wrap(Widget child, {List<Override> overrides = const []}) =>
      ProviderScope(
        overrides: [
          localStorageServiceProvider.overrideWithValue(storage),
          audioPlayerServiceProvider.overrideWithValue(_Audio()),
          audioCacheManagerProvider.overrideWithValue(_Cache()),
          currentTrackProvider.overrideWithValue(null),
          ...overrides,
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: theme.toThemeData(),
          home: Scaffold(body: child),
        ),
      );

  testWidgets('SpotifyTrackTile plays song when tapping artist label by default', (
    tester,
  ) async {
    var tapped = 0;
    await tester.pumpWidget(
      wrap(
        SpotifyTrackTile(
          theme: theme,
          track: track,
          onTap: () => tapped++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Rick Astley'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
    expect(find.byType(InteractiveArtistText), findsNothing);
  });

  testWidgets('HookArtistCard renders both regular and compact pill styles', (
    tester,
  ) async {
    var cardTaps = 0;
    var pillTaps = 0;
    await tester.pumpWidget(
      wrap(
        Column(
          children: [
            HookArtistCard(
              theme: theme,
              name: 'Rick Astley',
              onTap: () => cardTaps++,
            ),
            HookArtistCard(
              theme: theme,
              name: 'Daft Punk',
              compact: true,
              onTap: () => pillTaps++,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Rick Astley'));
    await tester.tap(find.text('Daft Punk'));
    expect(cardTaps, 1);
    expect(pillTaps, 1);
  });

  testWidgets('ArtistScreen renders minimalist header and tracks', (
    tester,
  ) async {
    await tester.pumpWidget(
      wrap(
        ArtistScreen(
          theme: theme,
          artistName: 'Rick Astley',
          profileLoader: (_, {browseId}) async => null,
        ),
        overrides: [
          streamResolverProvider.overrideWithValue(_Resolver(const [track])),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Rick Astley'), findsAtLeastNWidgets(1));
    expect(find.text('Never Gonna Give You Up'), findsOneWidget);
    expect(find.text('Волна от артиста'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ArtistScreen renders BitChord hero sections, releases, similar artists, bio', (
    tester,
  ) async {
    const richTracks = [
      MediaTrack(id: 'v1', title: 'Track 1', artist: 'VILLIAN', duration: Duration(minutes: 2, seconds: 10), artworkUrl: '', source: TrackSource.youtubeMusic),
      MediaTrack(id: 'v2', title: 'Track 2', artist: 'VILLIAN', duration: Duration(minutes: 2, seconds: 20), artworkUrl: '', source: TrackSource.youtubeMusic),
      MediaTrack(id: 'v3', title: 'Track 3', artist: 'VILLIAN', duration: Duration(minutes: 2, seconds: 30), artworkUrl: '', source: TrackSource.youtubeMusic),
      MediaTrack(id: 'v4', title: 'Track 4', artist: 'VILLIAN', duration: Duration(minutes: 2, seconds: 40), artworkUrl: '', source: TrackSource.youtubeMusic),
      MediaTrack(id: 'v5', title: 'Track 5', artist: 'VILLIAN', duration: Duration(minutes: 2, seconds: 50), artworkUrl: '', source: TrackSource.youtubeMusic),
      MediaTrack(id: 'v6', title: 'Track 6', artist: 'VILLIAN', duration: Duration(minutes: 3, seconds: 00), artworkUrl: '', source: TrackSource.youtubeMusic),
    ];
    final profile = InnertubeArtistProfile(
      name: 'VILLIAN',
      browseId: 'UCtestArtist',
      subscriberText: '5,02 тыс. подписчиков',
      description: 'Российский исполнитель.',
      topSongs: richTracks,
      albums: const [
        InnertubeArtistRelease(
          title: 'Красивое Зло',
          browseId: 'MPREb_testAlbum',
          artworkUrl: '',
          subtitle: '2026',
        ),
      ],
      singles: const [
        InnertubeArtistRelease(
          title: '101 причина',
          browseId: 'MPREb_testSingle',
          artworkUrl: '',
          subtitle: 'Сингл • 2026',
          isSingle: true,
        ),
      ],
      similarArtists: const [
        InnertubeRelatedArtist(
          name: 'Heronwater',
          browseId: 'UCtestRel',
          avatarUrl: '',
          subtitle: '424 тыс. слушателей',
        ),
      ],
    );

    await tester.pumpWidget(
      wrap(
        ArtistScreen(
          theme: theme,
          artistName: 'VILLIAN',
          profileLoader: (_, {browseId}) async => profile,
        ),
        overrides: [
          streamResolverProvider.overrideWithValue(_Resolver(richTracks)),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('VILLIAN'), findsAtLeastNWidgets(1));
    expect(find.text('Красивое Зло'), findsAtLeastNWidgets(1));
    expect(find.text('Недавний альбом'), findsOneWidget);
    expect(find.text('Показать все'), findsOneWidget);
    expect(find.text('Track 1'), findsOneWidget);
    expect(find.text('Track 6'), findsNothing);

    final mainScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Track 5'),
      150,
      scrollable: mainScroll,
    );
    expect(find.text('Track 5'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Показать все'),
      -150,
      scrollable: mainScroll,
    );
    await tester.tap(find.text('Показать все'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Track 6'),
      200,
      scrollable: mainScroll,
    );
    expect(find.text('Track 6'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Похожие исполнители'),
      300,
      scrollable: mainScroll,
    );
    expect(find.text('Heronwater'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Об исполнителе'),
      300,
      scrollable: mainScroll,
    );
    expect(find.text('Российский исполнитель.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('YouTubeInnertube parses artist search, browse, and album JSON', () {
    final hit = YouTubeInnertube.parseArtistSearch({
      'contents': [
        {
          'musicResponsiveListItemRenderer': {
            'navigationEndpoint': {
              'browseEndpoint': {
                'browseId': 'UCbj2MycOiMP2yffFYW0t8lA',
                'browseEndpointContextSupportedConfigs': {
                  'browseEndpointContextMusicConfig': {
                    'pageType': 'MUSIC_PAGE_TYPE_ARTIST',
                  },
                },
              },
            },
            'thumbnail': {
              'musicThumbnailRenderer': {
                'thumbnail': {
                  'thumbnails': [
                    {'url': 'https://yt3.googleusercontent.com/abc=w120-h120-p-l90-rj'},
                  ],
                },
              },
            },
            'flexColumns': [
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {'runs': [{'text': 'VILLIAN'}]},
                },
              },
              {
                'musicResponsiveListItemFlexColumnRenderer': {
                  'text': {'runs': [{'text': 'Исполнитель • 5,02 тыс. подписчиков'}]},
                },
              },
            ],
          },
        },
      ],
    }, preferredName: 'VILLIAN');

    expect(hit, isNotNull);
    expect(hit!.browseId, 'UCbj2MycOiMP2yffFYW0t8lA');
    expect(hit.avatarUrl, contains('=w544-h544-l90-rj'));

    final profile = YouTubeInnertube.parseArtistBrowse({
      'header': {
        'musicImmersiveHeaderRenderer': {
          'title': {'runs': [{'text': 'VILLIAN'}]},
          'thumbnail': {
            'musicThumbnailRenderer': {
              'thumbnail': {
                'thumbnails': [
                  {'url': 'https://yt3.googleusercontent.com/hero=w1142-h475-p-l90-rj'},
                ],
              },
            },
          },
          'subscriptionButton': {
            'subscribeButtonRenderer': {
              'subscriberCountText': {'runs': [{'text': '5,02 тыс.'}]},
            },
          },
          'description': {
            'runs': [
              {'text': 'Артист.\n\nИсточник: Wikipedia (https://ru.wikipedia.org/wiki/Villian)'},
            ],
          },
        },
      },
      'contents': {
        'items': [
          {
            'musicShelfRenderer': {
              'contents': [
                {
                  'musicResponsiveListItemRenderer': {
                    'playlistItemData': {'videoId': 'p-LBiCtzXu0'},
                    'thumbnail': {
                      'musicThumbnailRenderer': {
                        'thumbnail': {
                          'thumbnails': [
                            {'url': 'https://yt3.googleusercontent.com/t=w120-h120-l90-rj'},
                          ],
                        },
                      },
                    },
                    'flexColumns': [
                      {
                        'musicResponsiveListItemFlexColumnRenderer': {
                          'text': {'runs': [{'text': 'ДИНАСТИЯ'}]},
                        },
                      },
                      {
                        'musicResponsiveListItemFlexColumnRenderer': {
                          'text': {'runs': [{'text': 'VILLIAN и madk1d'}]},
                        },
                      },
                      {
                        'musicResponsiveListItemFlexColumnRenderer': {
                          'text': {'runs': [{'text': '28 млн прослушиваний'}]},
                        },
                      },
                      {
                        'musicResponsiveListItemFlexColumnRenderer': {
                          'text': {'runs': [{'text': 'Красивое Зло'}]},
                        },
                      },
                    ],
                  },
                },
              ],
            },
          },
          {
            'musicCarouselShelfRenderer': {
              'header': {
                'musicCarouselShelfBasicHeaderRenderer': {
                  'title': {'runs': [{'text': 'Альбомы'}]},
                },
              },
              'contents': [
                {
                  'musicTwoRowItemRenderer': {
                    'aspectRatio': 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_SQUARE',
                    'title': {
                      'runs': [
                        {
                          'text': 'Красивое Зло',
                          'navigationEndpoint': {
                            'browseEndpoint': {
                              'browseId': 'MPREb_AN4xLXbFiXv',
                              'browseEndpointContextSupportedConfigs': {
                                'browseEndpointContextMusicConfig': {
                                  'pageType': 'MUSIC_PAGE_TYPE_ALBUM',
                                },
                              },
                            },
                          },
                        },
                      ],
                    },
                    'subtitle': {'runs': [{'text': '2026'}]},
                    'thumbnailRenderer': {
                      'musicThumbnailRenderer': {
                        'thumbnail': {
                          'thumbnails': [
                            {'url': 'https://yt3.googleusercontent.com/alb=w226-h226-l90-rj'},
                          ],
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
          {
            'musicCarouselShelfRenderer': {
              'header': {
                'musicCarouselShelfBasicHeaderRenderer': {
                  'title': {'runs': [{'text': 'Похожие исполнители'}]},
                },
              },
              'contents': [
                {
                  'musicTwoRowItemRenderer': {
                    'aspectRatio': 'MUSIC_TWO_ROW_ITEM_THUMBNAIL_ASPECT_RATIO_SQUARE',
                    'title': {
                      'runs': [
                        {
                          'text': 'Heronwater',
                          'navigationEndpoint': {
                            'browseEndpoint': {
                              'browseId': 'UCCWcHKZN2cnl4yzoqWLwCMg',
                              'browseEndpointContextSupportedConfigs': {
                                'browseEndpointContextMusicConfig': {
                                  'pageType': 'MUSIC_PAGE_TYPE_ARTIST',
                                },
                              },
                            },
                          },
                        },
                      ],
                    },
                    'subtitle': {'runs': [{'text': '424 тыс. слушателей'}]},
                    'thumbnailRenderer': {
                      'musicThumbnailRenderer': {
                        'thumbnail': {
                          'thumbnails': [
                            {'url': 'https://yt3.googleusercontent.com/rel=w226-h226-l90-rj'},
                          ],
                        },
                      },
                    },
                  },
                },
              ],
            },
          },
        ],
      },
    }, browseId: 'UCbj2MycOiMP2yffFYW0t8lA');

    expect(profile, isNotNull);
    expect(profile!.bannerUrl, 'https://yt3.googleusercontent.com/hero=w1142-h475-p-l90-rj');
    expect(profile.description, 'Артист.');
    expect(profile.topSongs.single.title, 'ДИНАСТИЯ');
    expect(profile.topSongs.single.album, 'Красивое Зло');
    expect(profile.albums.single.browseId, 'MPREb_AN4xLXbFiXv');
    expect(profile.similarArtists.single.name, 'Heronwater');

    expect(
      TrackArtwork.getHighResUrl('https://yt3.googleusercontent.com/a=w60-h60-l90-rj'),
      'https://yt3.googleusercontent.com/a=w544-h544-l90-rj',
    );
    expect(
      TrackArtwork.getHighResUrl('https://yt3.googleusercontent.com/b=w1142-h475-p-l90-rj'),
      'https://yt3.googleusercontent.com/b=w1142-h475-p-l90-rj',
    );
  });
}
