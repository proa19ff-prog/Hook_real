import 'package:flutter_test/flutter_test.dart';
import 'package:hook/features/extractor/models/media_track.dart';
import 'package:hook/features/extractor/recording_authenticity.dart';

const _threeMinutes = Duration(minutes: 3);

MediaTrack _t({
  String id = 'id',
  String title = 'Song',
  String artist = 'Artist',
  TrackSource source = TrackSource.soundcloud,
  String? officialVia,
  String? isrc,
  String? album,
  String artwork = '',
  String? releaseDate,
  Duration duration = _threeMinutes,
  int plays = 0,
}) => MediaTrack(
  id: id,
  title: title,
  artist: artist,
  album: album,
  artworkUrl: artwork,
  releaseDate: releaseDate,
  duration: duration,
  source: source,
  officialVia: officialVia,
  isrc: isrc,
  playbackCount: plays,
);

void main() {
  group('originality tiers', () {
    test('official status requires platform evidence, not words in metadata', () {
      final plain = _t(title: 'Song', artist: 'Artist');
      expect(RecordingAuthenticity.tierOf(plain), OriginalityTier.unverified);
      expect(
        RecordingAuthenticity.assess(plain).isOriginalRecording,
        isFalse,
      );

      // "Official" in a title or matching the artist name grants nothing.
      final selfDeclared = _t(
        title: 'Song (Official Audio)',
        artist: 'Artist Official',
      );
      final declared = RecordingAuthenticity.assess(selfDeclared);
      expect(declared.tier, OriginalityTier.unverified);
      expect(declared.isOfficial, isFalse);
      expect(declared.isOriginalRecording, isFalse);
    });

    test('each officialVia maps to its documented tier', () {
      OriginalityTier tier(String? via) =>
          RecordingAuthenticity.tierOf(_t(officialVia: via));

      expect(tier('catalog'), OriginalityTier.officialRelease);
      expect(tier('ytm'), OriginalityTier.ytMusicAudio);
      expect(tier('channel'), OriginalityTier.artistChannel);
      expect(tier('audius'), OriginalityTier.artistChannel);
      expect(tier('soundcloud'), OriginalityTier.soundCloudOfficial);
      expect(tier('backup'), OriginalityTier.backupCopy);
      expect(tier(''), OriginalityTier.unverified);
      expect(tier(null), OriginalityTier.unverified);
      // Unknown provenance strings never promote a track.
      expect(tier('official'), OriginalityTier.unverified);
    });

    test('a matching ISRC confirms a backup copy of the original recording', () {
      final copy = _t(
        source: TrackSource.soundcloud,
        isrc: 'US-S1Z-99-00001',
      );
      expect(
        RecordingAuthenticity.tierOf(copy, isrcOfOriginal: 'uss1z9900001'),
        OriginalityTier.backupCopy,
      );
      expect(
        RecordingAuthenticity.tierOf(copy, isrcOfOriginal: 'GBAAA0000001'),
        OriginalityTier.unverified,
      );
      // Explicit stronger evidence is not downgraded by ISRC matching.
      expect(
        RecordingAuthenticity.tierOf(
          _t(officialVia: 'catalog', isrc: 'US-S1Z-99-00001'),
          isrcOfOriginal: 'USS1Z9900001',
        ),
        OriginalityTier.officialRelease,
      );
    });

    test('tier order and metadata score: official beats popular unverified', () {
      double scoreOf(String? via, {bool rich = false}) =>
          RecordingAuthenticity.assess(
            rich
                ? _t(
                    officialVia: via,
                    album: 'Album',
                    artwork: 'https://art.example/a.jpg',
                    releaseDate: '2024-01-01',
                    isrc: 'US-S1Z-99-00001',
                    plays: 50000000,
                  )
                : _t(officialVia: via, plays: 50000000),
          ).score;

      final release = scoreOf('catalog');
      final ytm = scoreOf('ytm');
      final channel = scoreOf('channel');
      final soundcloud = scoreOf('soundcloud');
      final backup = scoreOf('backup');
      final unverified = scoreOf(null);

      expect(release, greaterThan(ytm));
      expect(ytm, greaterThan(channel));
      expect(channel, greaterThan(soundcloud));
      expect(soundcloud, greaterThan(backup));
      expect(backup, greaterThan(unverified));

      // Rich official metadata only ever raises a tier and stays clamped.
      expect(scoreOf('ytm', rich: true), greaterThan(ytm));
      expect(scoreOf('catalog', rich: true), greaterThanOrEqualTo(release));
      expect(scoreOf('catalog', rich: true), lessThanOrEqualTo(100));
      expect(scoreOf('ytm', rich: true), lessThanOrEqualTo(100));
      expect(unverified, greaterThanOrEqualTo(0));

      // Even 50M plays cannot lift an unverified upload above a bare backup.
      final bareBackup = RecordingAuthenticity.assess(
        _t(officialVia: 'backup'),
      ).score;
      expect(unverified, lessThan(bareBackup));
    });

    test('popularity is bounded and auxiliary', () {
      final none = RecordingAuthenticity.assess(_t()).score;
      final huge = RecordingAuthenticity.assess(_t(plays: 1000000000)).score;
      expect(huge - none, lessThanOrEqualTo(8.0));
      final reasons = RecordingAuthenticity.assess(
        _t(plays: 1000),
      ).reasons;
      expect(reasons, contains('popularity (auxiliary)'));
    });

    test('matchBonus ranks official tiers above any unverified upload', () {
      double bonus(String? via, {bool spam = false, String title = 'Song'}) =>
          RecordingAuthenticity.matchBonus(
            RecordingAuthenticity.assess(
              _t(officialVia: via, title: spam ? '$title скачать' : title),
            ),
          );
      final tiers = [
        bonus('catalog'),
        bonus('ytm'),
        bonus('channel'),
        bonus('soundcloud'),
        bonus('backup'),
        bonus(null),
      ];
      for (var i = 1; i < tiers.length; i++) {
        expect(tiers[i - 1], greaterThan(tiers[i]));
      }
      expect(bonus(null), 0);
    });
  });

  group('variant vocabulary', () {
    test('English forms cover slowed, sped up, nightcore, bass boost, 8D', () {
      for (final title in [
        'Faded (Slowed + Reverb)',
        'Faded - Slowed',
        'Faded (Sped Up)',
        'Faded Speed Up',
        'Faded (Nightcore)',
        'Faded 8D Audio',
        'Faded (Bass Boosted)',
        'Faded (Bassboosted)',
        'Faded (Chopped & Screwed)',
      ]) {
        expect(
          RecordingAuthenticity.variantTags(title),
          contains('speed'),
          reason: title,
        );
      }
    });

    test('Russian forms cover the same version kinds', () {
      expect(
        RecordingAuthenticity.variantTags('Песня (Замедленная)'),
        contains('speed'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Ускоренный)'),
        contains('speed'),
      );
      expect(RecordingAuthenticity.variantTags('Найткор'), contains('speed'));
      expect(
        RecordingAuthenticity.variantTags('Песня (Бассбуст)'),
        contains('speed'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Ремикс)'),
        contains('remix'),
      );
      expect(RecordingAuthenticity.variantTags('Ремикш'), contains('remix'));
      expect(
        RecordingAuthenticity.variantTags('Песня (Кавер)'),
        contains('cover'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Минус)'),
        contains('instrumental'),
      );
      expect(
        RecordingAuthenticity.variantTags('Караоке'),
        contains('instrumental'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Концертная версия)'),
        contains('live'),
      );
      expect(RecordingAuthenticity.variantTags('Вживую'), contains('live'));
      expect(
        RecordingAuthenticity.variantTags('Песня (Мэшап)'),
        contains('mashup'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Акустика)'),
        contains('acoustic'),
      );
      expect(
        RecordingAuthenticity.variantTags('Песня (Расширенная версия)'),
        contains('extended'),
      );
      expect(
        RecordingAuthenticity.variantTags('Отрывок'),
        contains('demo'),
      );
    });

    test('other version kinds are detected in both languages', () {
      expect(
        RecordingAuthenticity.variantTags('Song (Remix)'),
        contains('remix'),
      );
      expect(RecordingAuthenticity.variantTags('Song RMX'), contains('remix'));
      expect(
        RecordingAuthenticity.variantTags('Song (Bootleg)'),
        contains('edit'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Mashup)'),
        contains('mashup'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Cover)'),
        contains('cover'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Live)'),
        contains('live'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Acoustic)'),
        contains('acoustic'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Instrumental)'),
        contains('instrumental'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Extended)'),
        contains('extended'),
      );
      expect(
        RecordingAuthenticity.variantTags('Song (Preview)'),
        contains('demo'),
      );
    });

    test('version words inside ordinary titles or names are not flagged', () {
      for (final title in [
        'Discovery',
        'Covered in Rain',
        'Uncovered',
        'Deliver',
        'Alive',
        'Premix',
        'Bootlegger',
        '',
      ]) {
        expect(
          RecordingAuthenticity.variantTags(title),
          isEmpty,
          reason: title,
        );
      }
    });

    test('junk titles are filler versions, official remixes stay allowed', () {
      for (final title in [
        'Song (Cover)',
        'Song Slowed',
        'Song (Karaoke)',
        'Song (минус)',
        'Song type beat',
        'Song 1 hour loop',
        'Song (Bootleg)',
        'Song re-upload',
        'Song (Mashup)',
      ]) {
        expect(
          RecordingAuthenticity.looksLikeJunkTitle(title),
          isTrue,
          reason: title,
        );
      }
      for (final title in [
        'Song',
        'Song (Remix)',
        'Song (Live)',
        'Song (Acoustic)',
        'Song (Extended)',
        'Song (Edit)',
        'Malo 2.0',
        'вклубе',
        'ты че обиделась',
      ]) {
        expect(
          RecordingAuthenticity.looksLikeJunkTitle(title),
          isFalse,
          reason: title,
        );
      }
    });
  });

  group('spam detection', () {
    test('links, messengers and calls to action are spam in RU and EN', () {
      for (final text in [
        'Song t.me/artistchannel',
        'Song https://vk.com/clip',
        'Song www.example.com',
        'Song (скачать бесплатно)',
        'Скачай в описании',
        'Промокод HOOK',
        'Подпишись на канал',
        'Song (реклама)',
        'Song (регистрация)',
        'Song link in bio',
        'Song subscribe',
        'Song (download)',
        'Song vk.com',
        'Song instagram',
      ]) {
        expect(
          RecordingAuthenticity.isSpamText(text),
          isTrue,
          reason: text,
        );
      }
    });

    test('ordinary titles and artist names are not spam', () {
      for (final text in [
        'вклубе',
        'скидка',
        'Malo 2.0',
        'ты че обиделась',
        'тёмный принц',
        'madk1d & тёмный принц',
        'ЕГОР КРИД',
        'Mission',
        'Reference',
        '',
      ]) {
        expect(
          RecordingAuthenticity.isSpamText(text),
          isFalse,
          reason: text,
        );
      }
    });

    test('spam in the artist field is detected and penalised everywhere', () {
      final track = _t(
        title: 'вклубе',
        artist: 'тёмный принц t.me/spam',
        officialVia: 'catalog',
      );
      final assessment = RecordingAuthenticity.assess(track);
      expect(assessment.spam, isTrue);
      expect(assessment.isOriginalRecording, isFalse);
      expect(assessment.reasons.join(), contains('advertising'));

      final clean = RecordingAuthenticity.assess(
        _t(title: 'вклубе', artist: 'тёмный принц', officialVia: 'catalog'),
      );
      expect(assessment.score, lessThan(clean.score));
      expect(
        RecordingAuthenticity.matchBonus(assessment),
        lessThan(RecordingAuthenticity.matchBonus(clean)),
      );
    });
  });

  group('ISRC helpers', () {
    test('normalizeIsrc strips separators and rejects too short codes', () {
      expect(
        RecordingAuthenticity.normalizeIsrc(' us-s1z-99-00001 '),
        'USS1Z9900001',
      );
      expect(RecordingAuthenticity.normalizeIsrc('short'), isNull);
      expect(RecordingAuthenticity.normalizeIsrc(null), isNull);
      expect(RecordingAuthenticity.normalizeIsrc(''), isNull);
    });

    test('sameIsrc compares normalized codes only when both exist', () {
      expect(
        RecordingAuthenticity.sameIsrc('US-S1Z-99-00001', 'uss1z9900001'),
        isTrue,
      );
      expect(
        RecordingAuthenticity.sameIsrc('USS1Z9900001', 'USS1Z9900002'),
        isFalse,
      );
      expect(RecordingAuthenticity.sameIsrc(null, 'USS1Z9900001'), isFalse);
      expect(RecordingAuthenticity.sameIsrc(null, null), isFalse);
    });
  });

  group('recommendation quality modes', () {
    bool acceptable(
      String title,
      String? via,
      RecommendationQuality quality, {
      bool allowVariant = false,
      String artist = 'Artist',
    }) => RecordingAuthenticity.isAcceptableForRecommendation(
      RecordingAuthenticity.assess(
        _t(title: title, artist: artist, officialVia: via),
      ),
      quality: quality,
      allowVariant: allowVariant,
    );

    test('official original passes every mode', () {
      for (final quality in RecommendationQuality.values) {
        expect(acceptable('Song', 'ytm', quality), isTrue);
      }
    });

    test('official variant is rejected unless the mode allows versions', () {
      for (final quality in RecommendationQuality.values) {
        expect(acceptable('Song (Remix)', 'ytm', quality), quality == RecommendationQuality.allVersions);
        expect(
          acceptable('Song (Live)', 'ytm', quality),
          quality == RecommendationQuality.allVersions,
        );
      }
      // Explicit variant requests / seeds may allow official variants.
      expect(
        acceptable(
          'Song (Remix)',
          'ytm',
          RecommendationQuality.originalsOnly,
          allowVariant: true,
        ),
        isTrue,
      );
      expect(
        acceptable(
          'Song (Remix)',
          'ytm',
          RecommendationQuality.preferOriginals,
          allowVariant: true,
        ),
        isTrue,
      );
    });

    test('unverified copies: dropped in originals only, last resort otherwise', () {
      expect(
        acceptable('Song', null, RecommendationQuality.originalsOnly),
        isFalse,
      );
      expect(
        acceptable('Song', null, RecommendationQuality.preferOriginals),
        isTrue,
      );
      expect(
        acceptable('Song', null, RecommendationQuality.allVersions),
        isTrue,
      );
      // Unverified variants are never auto picks in the first two modes.
      expect(
        acceptable('Song (Slowed)', null, RecommendationQuality.preferOriginals),
        isFalse,
      );
      expect(
        acceptable(
          'Song (Slowed)',
          null,
          RecommendationQuality.preferOriginals,
          allowVariant: true,
        ),
        isTrue,
      );
      expect(
        acceptable('Song (Slowed)', null, RecommendationQuality.allVersions),
        isTrue,
      );
    });

    test('advertising is never acceptable, even from an official tier', () {
      for (final quality in RecommendationQuality.values) {
        expect(
          acceptable('Song скачать бесплатно', 'catalog', quality),
          isFalse,
        );
      }
    });

    test('searchBonus keeps an official release above a popular reupload', () {
      OriginalityAssessment assess(String title, String? via, {int plays = 0}) =>
          RecordingAuthenticity.assess(
            _t(title: title, officialVia: via, plays: plays),
          );

      final official = RecordingAuthenticity.searchBonus(
        assess('Song', 'catalog'),
        quality: RecommendationQuality.preferOriginals,
        queryWantsVariant: false,
      );
      final popularUnverified = RecordingAuthenticity.searchBonus(
        assess('Song', null, plays: 90000000),
        quality: RecommendationQuality.preferOriginals,
        queryWantsVariant: false,
      );
      expect(official, greaterThan(popularUnverified));
      expect(popularUnverified, 0);
      expect(
        RecordingAuthenticity.searchBonus(
          assess('Song', 'soundcloud'),
          quality: RecommendationQuality.preferOriginals,
          queryWantsVariant: false,
        ),
        greaterThan(popularUnverified),
      );

      final slowed = assess('Song (Slowed + Reverb)', 'ytm');
      final slowedForOriginalQuery = RecordingAuthenticity.searchBonus(
        slowed,
        quality: RecommendationQuality.preferOriginals,
        queryWantsVariant: false,
      );
      final slowedForVariantQuery = RecordingAuthenticity.searchBonus(
        slowed,
        quality: RecommendationQuality.preferOriginals,
        queryWantsVariant: true,
      );
      final slowedAllVersions = RecordingAuthenticity.searchBonus(
        slowed,
        quality: RecommendationQuality.allVersions,
        queryWantsVariant: false,
      );
      expect(slowedForVariantQuery, greaterThan(slowedForOriginalQuery));
      expect(slowedAllVersions, greaterThan(slowedForOriginalQuery));
      // A slowed upload scores below an honest unverified upload on a plain
      // query, so it cannot outrank the original even with official metadata.
      expect(slowedForOriginalQuery, lessThan(popularUnverified));

      // Spam is pushed below every clean candidate.
      expect(
        RecordingAuthenticity.searchBonus(
          assess('Song скачать бесплатно', 'catalog'),
          quality: RecommendationQuality.allVersions,
          queryWantsVariant: false,
        ),
        lessThan(0),
      );
    });
  });

  group('explicit variant intent', () {
    test('queries asking for a version are recognised in RU and EN', () {
      for (final query in [
        'Faded slowed',
        'Faded (Slowed + Reverb)',
        'Faded sped up',
        'Faded nightcore',
        'Faded 8D audio',
        'Faded bass boost',
        'Faded remix',
        'Faded rmx',
        'Faded cover',
        'Faded karaoke',
        'Faded instrumental',
        'Faded mashup',
        'Faded acoustic',
        'Faded extended',
        'песня замедленная',
        'песня ускоренная',
        'песня ремикс',
        'песня кавер',
        'песня караоке',
        'песня минус',
        'песня мэшап',
        'песня акустика',
        'песня концерт',
        'песня бутлег',
      ]) {
        expect(
          RecordingAuthenticity.queryAsksForVariant(query),
          isTrue,
          reason: query,
        );
      }
    });

    test('plain queries do not ask for a variant', () {
      for (final query in [
        'Faded',
        'Alan Walker Faded',
        'тёмный принц',
        'тёмный принц вклубе',
        'тёмный принц скидка',
        'madk1d и тёмный принц ты че обиделась',
        'ЕГОР КРИД Malo 2.0',
        'Malo 2.0',
      ]) {
        expect(
          RecordingAuthenticity.queryAsksForVariant(query),
          isFalse,
          reason: query,
        );
      }
    });
  });

  group('real catalogue examples', () {
    test('official releases of the listed artists are clean originals', () {
      final tracks = [
        _t(
          id: '1',
          title: 'вклубе',
          artist: 'тёмный принц',
          source: TrackSource.youtubeMusic,
          officialVia: 'ytm',
          album: 'мрачные треды',
          isrc: 'RUA1D2400001',
          releaseDate: '2024-03-01',
        ),
        _t(
          id: '2',
          title: 'скидка',
          artist: 'тёмный принц',
          source: TrackSource.spotify,
          officialVia: 'catalog',
          isrc: 'RUA1D2400002',
        ),
        _t(
          id: '3',
          title: 'ты че обиделась',
          artist: 'madk1d & тёмный принц',
          source: TrackSource.youtubeMusic,
          officialVia: 'ytm',
        ),
        _t(
          id: '4',
          title: 'Malo 2.0',
          artist: 'ЕГОР КРИД',
          source: TrackSource.spotify,
          officialVia: 'catalog',
          releaseDate: '2024-05-17',
        ),
      ];
      for (final track in tracks) {
        final assessment = RecordingAuthenticity.assess(track);
        expect(
          assessment.isOriginalRecording,
          isTrue,
          reason: '${track.artist} — ${track.title}',
        );
        expect(assessment.variantTags, isEmpty);
        expect(assessment.spam, isFalse);
        expect(assessment.reasons, isNotEmpty);
      }
    });

    test('re-uploads and slowed copies of the same titles are not originals', () {
      final reupload = RecordingAuthenticity.assess(
        _t(title: 'вклубе', artist: 'тёмный принц', plays: 4000000),
      );
      expect(reupload.tier, OriginalityTier.unverified);
      expect(reupload.isOriginalRecording, isFalse);

      final slowed = RecordingAuthenticity.assess(
        _t(
          title: 'вклубе (Slowed + Reverb)',
          artist: 'тёмный принц',
          plays: 900000,
        ),
      );
      expect(slowed.isVariant, isTrue);
      expect(slowed.variantTags, contains('speed'));
      expect(slowed.isOriginalRecording, isFalse);

      final cover = RecordingAuthenticity.assess(
        _t(title: 'скидка (кавер)', artist: 'кавер-группа'),
      );
      expect(cover.variantTags, contains('cover'));
      expect(cover.isOriginalRecording, isFalse);

      // Same artist name is not evidence of authenticity.
      final fake = RecordingAuthenticity.assess(
        _t(
          title: 'Malo 2.0 (Official Audio)',
          artist: 'ЕГОР КРИД',
          plays: 12000000,
        ),
      );
      expect(fake.tier, OriginalityTier.unverified);
      expect(fake.isOriginalRecording, isFalse);
    });
  });

  group('MediaTrack metadata serialization', () {
    test('official provenance fields survive a JSON round trip', () {
      final track = _t(
        id: 'yt-1',
        title: 'вклубе',
        artist: 'тёмный принц',
        source: TrackSource.youtubeMusic,
        officialVia: 'ytm',
        isrc: 'RUA1D2400001',
        releaseDate: '2024-03-01',
        album: 'мрачные треды',
        plays: 1234,
      ).copyWith(artistId: 'UC_artist');
      final restored = MediaTrack.fromJson(track.toJson());
      expect(restored.id, 'yt-1');
      expect(restored.title, 'вклубе');
      expect(restored.artist, 'тёмный принц');
      expect(restored.source, TrackSource.youtubeMusic);
      expect(restored.officialVia, 'ytm');
      expect(restored.isrc, 'RUA1D2400001');
      expect(restored.releaseDate, '2024-03-01');
      expect(restored.album, 'мрачные треды');
      expect(restored.artistId, 'UC_artist');
      expect(restored.playbackCount, 1234);
    });

    test('legacy saved records decode with neutral provenance', () {
      final legacy = MediaTrack.fromJson({
        'id': 'old',
        'title': 'Song',
        'artist': 'Artist',
        'durationMs': 180000,
        'artworkUrl': '',
        'source': 'youtube',
      });
      expect(legacy.source, TrackSource.spotify);
      expect(legacy.officialVia, isNull);
      expect(legacy.isrc, isNull);
      expect(legacy.releaseDate, isNull);
      expect(legacy.playbackCount, 0);
      expect(
        RecordingAuthenticity.assess(legacy).tier,
        OriginalityTier.unverified,
      );
    });
  });
}
