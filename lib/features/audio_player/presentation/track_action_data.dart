import '../../artwork/artwork_service.dart';
import '../../extractor/artist_identity.dart';
import '../../extractor/models/media_track.dart';
import '../../extractor/sources/youtube_innertube.dart';
import '../../extractor/stream_resolver.dart';
import '../../recommendations/recommendation_service.dart';
import '../../recommendations/track_wave_service.dart';

String momentTime(int seconds) =>
    '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

/// Only public watch pages or canonical SoundCloud permalinks may leave Hook.
/// Never share a stream URL, a proxy host, a local path or signed parameters.
Uri? publicSongLink(MediaTrack song, {int seconds = 0}) {
  if (song.source == TrackSource.youtubeMusic &&
      RegExp(r'^[\w-]{11}$').hasMatch(song.id)) {
    return Uri.https('www.youtube.com', '/watch', {
      'v': song.id,
      if (seconds > 0) 't': '${seconds}s',
    });
  }
  if (song.source == TrackSource.soundcloud) {
    final url = Uri.tryParse(song.streamUrl ?? '');
    if (url == null ||
        url.host != 'soundcloud.com' ||
        url.pathSegments.length != 2 ||
        !url.pathSegments.every((s) => RegExp(r'^[\w-]+$').hasMatch(s))) {
      return null;
    }
    return Uri.https(
      'soundcloud.com',
      url.path,
    ).replace(fragment: seconds > 0 ? 't=${momentTime(seconds)}' : null);
  }
  return null;
}

enum SongList { album, related, versions }

class TrackDiscovery {
  const TrackDiscovery(this.resolver);
  final StreamResolver resolver;

  Future<List<MediaTrack>> load(
    SongList list,
    MediaTrack song,
    Set<String> hidden,
  ) async {
    final artist =
        ArtworkService.splitArtists(song.artist).firstOrNull ?? song.artist;
    final album = song.album?.trim() ?? '';
    switch (list) {
      case SongList.related:
        final batch = await TrackWaveService(resolver).nextBatch(song);
        final key = RecommendationService.songKey(song);
        return batch.where((track) {
          final candidate = RecommendationService.songKey(track);
          return candidate != key && !hidden.contains(candidate);
        }).toList();
      case SongList.album:
        if (album.isEmpty) return [];
        try {
          final profile = await resolver.loadArtistProfile(artist);
          if (profile != null) {
            for (final release in [...profile.albums, ...profile.singles]) {
              if (release.title.trim().toLowerCase() != album.toLowerCase() ||
                  release.browseId.isEmpty) {
                continue;
              }
              final details = await YouTubeInnertube.fetchAlbumDetails(
                release.browseId,
                fallbackArtist: artist,
                fallbackTitle: album,
                fallbackArtworkUrl: song.artworkUrl,
              );
              if (details != null && details.tracks.isNotEmpty) {
                return details.tracks;
              }
              break;
            }
          }
        } catch (_) {
          // A catalog can still have this release if the channel is offline.
        }
        final songs = await resolver.artistTracks(artist, limit: 100);
        return songs
            .where((s) => s.album?.trim().toLowerCase() == album.toLowerCase())
            .toList();
      case SongList.versions:
        final title = ArtistIdentity.titleKey(song.title);
        final results = await resolver.search(
          query: '$artist $title',
          sources: {
            TrackSource.youtubeMusic,
            TrackSource.soundcloud,
            TrackSource.spotify,
          },
        );
        return results.where((candidate) {
          if (candidate.source == song.source && candidate.id == song.id) {
            return false;
          }
          final name = ArtistIdentity.titleKey(candidate.title);
          if (title.isEmpty || !' $name '.contains(' $title ')) return false;
          if (!ArtistIdentity.creditsArtist(candidate.artist, artist) &&
              !' $name '.contains(' ${ArtistIdentity.titleKey(artist)} ')) {
            return false;
          }
          return !StreamResolver.isPlayableMatch(song, candidate);
        }).toList();
    }
  }
}
