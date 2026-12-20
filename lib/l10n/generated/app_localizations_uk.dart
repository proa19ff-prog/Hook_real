// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Ukrainian (`uk`).
class AppLocalizationsUk extends AppLocalizations {
  AppLocalizationsUk([String locale = 'uk']) : super(locale);

  @override
  String get quickPlaylist => 'У плейліст';

  @override
  String get trackShare => 'Поділитися';

  @override
  String get saveMoment => 'Момент';

  @override
  String get savedMoments => 'Мої моменти';

  @override
  String get trackAlbum => 'Відкрити альбом';

  @override
  String get trackVersions => 'Інші версії';

  @override
  String get switchSource => 'Змінити джерело';

  @override
  String get trackDetails => 'Про трек';

  @override
  String get hideSong => 'Не радити трек';

  @override
  String get restoreSong => 'Знову радити';

  @override
  String get reportSong => 'Повідомити про проблему';

  @override
  String get wrongSong => 'Грає інший трек';

  @override
  String get poorAudio => 'Низька якість звуку';

  @override
  String get cannotPlay => 'Не відтворюється';

  @override
  String get shareFrom => 'З моменту';

  @override
  String get audioProvider => 'Джерело';

  @override
  String get audioFormat => 'Формат';

  @override
  String get audioBitrate => 'Бітрейт';

  @override
  String get trackDuration => 'Тривалість';

  @override
  String get noOtherSource => 'Запис не знайдено';

  @override
  String get audioControls => 'Налаштування звуку';

  @override
  String get recognizeMusic => 'Розпізнати трек';

  @override
  String get recognitionHint =>
      'Натисніть на мікрофон. Hook слухатиме 11 секунд, надішле в Shazam лише аудіовідбиток і ввімкне трек зі знайденого моменту.';

  @override
  String get recognitionSilent =>
      'Майже нічого не чути. Перевірте мікрофон і піднесіть телефон ближче до музики.';

  @override
  String get recognitionRecording => 'Слухаю музику…';

  @override
  String get recognitionLooking => 'Шукаю збіг…';

  @override
  String get recognitionMissing =>
      'Не вдалося розпізнати трек. Піднесіть телефон ближче до музики.';

  @override
  String get recognitionMic =>
      'Мікрофон недоступний. Перевірте дозволи Android.';

  @override
  String get recognitionError =>
      'Пошук не вдався. Перевірте з\'єднання та спробуйте ще раз.';

  @override
  String get recognitionNoStream =>
      'Трек знайдено, але відповідний запис недоступний.';

  @override
  String get recognitionSuccess => 'Трек знайдено';

  @override
  String get settingsLyrics => 'Тексти пісень';

  @override
  String get waveName => 'Ваша хвиля';

  @override
  String get appTitle => 'Hook';

  @override
  String get settings => 'Налаштування';

  @override
  String get settingsCaption => 'Зміни зберігаються на цьому пристрої.';

  @override
  String get playerSettings => 'Програвач';

  @override
  String get lyricsAutoHide => 'Ховати керування під час читання тексту';

  @override
  String get lyricsAutoHideDescription =>
      'Через 10 секунд без взаємодії панелі програвача з\'їдуть з екрана. Смахніть текст угору або скористайтеся кнопкою відновлення, щоб повернути їх.';

  @override
  String get showPlayerControls => 'Показувати керування програвачем';

  @override
  String get equalizer => 'Еквалайзер';

  @override
  String get equalizerEnabled => 'Обробка звуку';

  @override
  String get equalizerPresets => 'Звуковий профіль';

  @override
  String get equalizerFlat => 'Оригінал';

  @override
  String get equalizerBass => 'Глибокий бас';

  @override
  String get equalizerVocal => 'Вокал';

  @override
  String get equalizerRock => 'Рок';

  @override
  String get equalizerElectronic => 'Електронна';

  @override
  String get equalizerSoft => 'М\'який';

  @override
  String get equalizerCustom => 'Власний';

  @override
  String get equalizerBands => 'Смуги частот';

  @override
  String get equalizerBassBoost => 'Підсилення басів';

  @override
  String get equalizerBassUnsupported =>
      'Додаткове підсилення басів не підтримується. Використовуйте низькочастотні смуги.';

  @override
  String get equalizerPreamp => 'Попереднє підсилення';

  @override
  String get equalizerHeadroom => 'Автоматичний запас';

  @override
  String get equalizerHeadroomDescription =>
      'Знижує рівень виходу при підсиленні частот, щоб залишити місце для піків. Це не лімітер.';

  @override
  String get equalizerWaiting =>
      'Запустіть трек, щоб з\'єднати еквалайзер із його аудіосесією.';

  @override
  String get equalizerUnsupported =>
      'Обробка звуку наразі доступна лише на Android.';

  @override
  String get equalizerFailed =>
      'Цей пристрій не зміг увімкнути звукові ефекти. Музика гратиме й без них.';

  @override
  String get equalizerRetry => 'Перепідключити ефекти';

  @override
  String get equalizerLive =>
      'Зміни застосовуються миттєво та зберігаються на цьому пристрої.';

  @override
  String get equalizerCompare => 'Порівняти';

  @override
  String get equalizerCompareHint => 'Утримуй, щоб почути оригінал';

  @override
  String get equalizerSpeech => 'Мовлення';

  @override
  String get equalizerNight => 'Ніч';

  @override
  String get equalizerCurveHint =>
      'Перетягуй точки, щоб налаштувати смуги; подвійний дотик скидає смугу';

  @override
  String get equalizerOutput => 'Підсилення та запас';

  @override
  String equalizerReduction(String db) {
    return 'Зниження гучності: $db';
  }

  @override
  String get equalizerDisabledHint =>
      'Обробку вимкнено — налаштування застосуються після ввімкнення.';

  @override
  String get equalizerMyPresets => 'Мої пресети';

  @override
  String get equalizerSavePreset => 'Зберегти пресет';

  @override
  String get equalizerPresetName => 'Назва пресету';

  @override
  String get equalizerPresetNameDuplicate =>
      'Пресет із такою назвою вже є — збереження замінить його.';

  @override
  String equalizerPresetLimit(int count) {
    return 'Можна зберегти до $count пресетів.';
  }

  @override
  String get equalizerRenamePreset => 'Перейменувати';

  @override
  String equalizerDeletePresetQuestion(String name) {
    return 'Видалити «$name»?';
  }

  @override
  String get youtubeAccount => 'YouTube-акаунт';

  @override
  String get youtubeAccountReadOnly =>
      'Доступ лише для читання до плейлистів. Вхід не гарантує доступності аудіо.';

  @override
  String get youtubeAccountCompatibility => 'Сумісність і приватність';

  @override
  String get youtubeAccountSubtitle =>
      'Підключення облікового запису та імпорт плейлистів';

  @override
  String get youtubeAccountPrivacy =>
      'Hook просить доступ до YouTube лише для читання. Пароль уводьте лише в системному вікні Google, ніколи в самому Hook. Токен не надсилається на жоден сервер Hook і зберігається лише в пам\'яті. Після перезапуску програми підключіться знову.';

  @override
  String get youtubeAccountPlaybackNotice =>
      'Вхід дає доступ до даних облікового запису, а не до аудіопотоків. Це не гарантує виправлення HTTP 403. Імпорт зберігає записи YouTube, не підмінюючи їх іншим джерелом.';

  @override
  String get youtubeAccountConnect => 'Підключити обліковий запис';

  @override
  String get youtubeAccountDisconnect => 'Відключити в Hook';

  @override
  String get youtubeAccountDisconnected =>
      'Немає підключеного облікового запису';

  @override
  String get youtubeAccountDisconnectNotice =>
      'Відключити цей запис лише в Hook? Збережені плейлисти залишаться. Облікові записи Google та MicroG на телефоні не вийдуть.';

  @override
  String get youtubeAccountSystem => 'Системні API Google';

  @override
  String get youtubeAccountServicesMissing =>
      'Сумісні системні API Google недоступні. Окрема інсталяція ReVanced GmsCore не замінює їх для входу Hook.';

  @override
  String get youtubeAccountMicrogNotice =>
      'Виявлено окрему інсталяцію ReVanced GmsCore. Hook не використовує облікові записи чи токени ReVanced. Системний MicroG може надавати сумісні API Google, але сумісність із цим методом входу не гарантована.';

  @override
  String get youtubeAccountRevancedFound =>
      'YouTube Music ReVanced установлено';

  @override
  String get youtubeAccountPlaylists => 'Плейлисти облікового запису';

  @override
  String get youtubeAccountNoPlaylists =>
      'Немає доступних плейлистів. Деякі автоматичні збірки YouTube Music недоступні через YouTube Data API.';

  @override
  String get youtubeAccountMore => 'Завантажити ще';

  @override
  String get youtubeAccountPreview => 'Підготувати імпорт';

  @override
  String youtubeAccountProgress(int count) {
    return 'Отримано треків: $count';
  }

  @override
  String youtubeAccountUnavailableTracks(int count) {
    return 'Пропущено недоступних записів: $count. Вони не замінюються іншими треками.';
  }

  @override
  String get youtubeAccountSetup => 'Налаштування входу';

  @override
  String get youtubeAccountSetupBody =>
      'Розробник має увімкнути YouTube Data API v3 у Google Cloud, зареєструвати OAuth-клієнт Android для com.hook.music та SHA-1 підпису встановленої збірки й налаштувати екран згоди. У тестовому режимі додайте дозволених користувачів. Дивіться docs/YOUTUBE_ACCOUNT_SETUP.md. Ніколи не додавайте паролі, секрети клієнтів чи токени інших програм.';

  @override
  String get youtubeAccountConfigError =>
      'Вхід не налаштовано для цієї збірки. Перевірте в Google Cloud OAuth-клієнт Android, назву пакета, SHA-1 і дозволених тестових користувачів.';

  @override
  String get youtubeAccountPermissionError =>
      'Доступ на читання даних YouTube не надано.';

  @override
  String get youtubeAccountExpired =>
      'Ваша сесія минула. Підключіть обліковий запис знову.';

  @override
  String get youtubeAccountNoChannel =>
      'У вибраного облікового запису немає доступного каналу YouTube.';

  @override
  String get youtubeAccountQuota =>
      'Квоту API YouTube вичерпано. Спробуйте пізніше.';

  @override
  String get youtubeAccountFailed =>
      'Не вдалося отримати дані YouTube. Перевірте з\'єднання та спробуйте ще раз.';

  @override
  String get youtubeAccountUnsupported =>
      'Підключення облікового запису потребує Android із сумісними системними API Google.';

  @override
  String get importedFromYouTube => 'Імпортовано з облікового запису YouTube';

  @override
  String get translateLyrics => 'Перекласти текст';

  @override
  String get hideTranslation => 'Сховати переклад';

  @override
  String get cancelTranslation => 'Скасувати переклад';

  @override
  String get translationLoading => 'Підготовка перекладу…';

  @override
  String get translationAttribution =>
      'Автоматично перекладено через Google Перекладач';

  @override
  String get translationNotice =>
      'Переклад може не точно передавати зміст пісні. Підсвічування слів стосується лише оригіналу.';

  @override
  String get translationModelTitle => 'Завантажити мовні моделі?';

  @override
  String get translationModelBody =>
      'Переклад працює на вашому телефоні: текст не надсилається на жоден сервер. Для першого перекладу потрібні моделі Google ML Kit — десятки мегабайт. Завантаження використовує поточне з\'єднання, зокрема мобільний інтернет. Скасування ховає результат, але вже розпочате завантаження моделі може завершитися у фоні.';

  @override
  String get translationDownload => 'Завантажити та перекласти';

  @override
  String get translationUnavailable =>
      'Переклад не вдався. Перевірте доступ до завантаження моделей і спробуйте ще раз.';

  @override
  String get translationUnsupported =>
      'Переклад на пристрої наразі доступний лише на Android.';

  @override
  String get translationUnknownLanguage =>
      'Не вдалося визначити підтримувану мову цієї пісні.';

  @override
  String get translationSameLanguage => 'Текст уже мовою вибору.';

  @override
  String get translationTooLarge =>
      'Цей текст завеликий для перекладу на пристрої.';

  @override
  String get translationRussian => 'Російською';

  @override
  String get translationEnglish => 'Англійською';

  @override
  String get translationTarget => 'Мова перекладу';

  @override
  String get retry => 'Повторити';

  @override
  String get home => 'Головна';

  @override
  String get search => 'Пошук';

  @override
  String get library => 'Бібліотека';

  @override
  String get youtubeUnavailableTitle => 'YouTube зараз недоступний';

  @override
  String get youtubeUnavailableBody =>
      'Не вдалося отримати аудіопотік. Перевірте мережу та маршрут VPN: YouTube може відхиляти запити навіть із VPN.';

  @override
  String get checkAgain => 'Перевірити ще раз';

  @override
  String get dismiss => 'Закрити';

  @override
  String get goodNight => 'Доброї ночі';

  @override
  String get goodMorning => 'Доброго ранку';

  @override
  String get goodAfternoon => 'Доброго дня';

  @override
  String get goodEvening => 'Доброго вечора';

  @override
  String get themeSettings => 'Налаштування вигляду';

  @override
  String get onYourAir => 'На вашій хвилі';

  @override
  String recentSignals(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count нещодавнього сигналу',
      many: '$count нещодавніх сигналів',
      few: '$count нещодавні сигнали',
      one: '1 нещодавній сигнал',
      zero: 'Немає нещодавніх сигналів',
    );
    return '$_temp0';
  }

  @override
  String get collectionWaiting => 'Ваша колекція чекає';

  @override
  String get saved => 'Збережено';

  @override
  String get collectionEmptyDetail =>
      'Музика, до якої ви захочете повернутися, залишеться тут';

  @override
  String tracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треків',
      few: '$count треки',
      one: '1 трек',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchHint => 'Трек, виконавець або текст';

  @override
  String get mixes => 'Мікси';

  @override
  String get mixesDetail => 'Підібрано під ваш смак';

  @override
  String get mixSupermix => 'Супермікс';

  @override
  String get mixWeekly => 'Мікс тижня';

  @override
  String get mixThrowback => 'Ностальгія';

  @override
  String get mixEnergy => 'Енергія';

  @override
  String get mixNight => 'Нічний драйв';

  @override
  String get mixChill => 'Чіл';

  @override
  String get mixSupermixDetail => 'Ваш смак в одному потоці';

  @override
  String get mixWeeklyDetail => 'Найкраще за тиждень';

  @override
  String get mixThrowbackDetail => 'Хіти 2010-х';

  @override
  String get mixEnergyDetail => 'Для руху та залу';

  @override
  String get mixNightDetail => 'Фонк і нічні траси';

  @override
  String get mixChillDetail => 'Лоу-фай і спокій';

  @override
  String get mixPlay => 'Слухати';

  @override
  String get mixNowPlaying => 'Грає';

  @override
  String get mixLoading => 'Підбираємо треки…';

  @override
  String get mixFailed => 'Не вдалося зібрати мікс. Спробуйте ще раз.';

  @override
  String get mixRefresh => 'Зібрати заново';

  @override
  String get mixTracksTooltip => 'Треки міксу';

  @override
  String get searchUpper => 'ПОШУК';

  @override
  String get findFirstTrack => 'Знайдіть свій перший трек';

  @override
  String continuationAfter(String artist) {
    return 'Більше музики після $artist';
  }

  @override
  String get chooseTrackWaveDetail =>
      'Оберіть трек, і ми збудуємо навколо його настрою хвилю.';

  @override
  String get continueWaveLabel => 'ПРОДОВЖИТИ / 01';

  @override
  String get yourWaveLabel => 'ВАША ХВИЛЯ / 01';

  @override
  String get continueWave => 'Продовжити хвилю';

  @override
  String get chooseTrack => 'Оберіть трек';

  @override
  String get firstTrace => 'Залишіть тут свій перший слід';

  @override
  String get favoriteWaveHint =>
      'Зберігайте улюблене, і ваша хвиля стане точнішою.';

  @override
  String get openSearch => 'Відкрити пошук';

  @override
  String get findYourMusic => 'Знайдіть свій звук.';

  @override
  String get importMusic => 'Імпортувати музику';

  @override
  String get rememberedLyricsHint => 'Слова, які ви пам\'ятаєте…';

  @override
  String get trackArtistHint => 'Трек або виконавець — будь-якою мовою';

  @override
  String get clear => 'Очистити';

  @override
  String get music => 'Музика';

  @override
  String get byLyrics => 'За текстом';

  @override
  String get allSources => 'Усі джерела';

  @override
  String get lyricsSearchCaption => 'Шукайте фразу з пісні, а не лише назву.';

  @override
  String get searchingLyrics => 'Шукаю знайомі рядки…';

  @override
  String get searchingSources => 'Пошук у музичних джерелах…';

  @override
  String get connectionFailed => 'Не вдалося з\'єднатися';

  @override
  String get noMatches => 'Ще немає збігів';

  @override
  String get lyricsUnavailable =>
      'Пошук текстів зараз недоступний. Спробуйте пізніше або шукайте за назвою.';

  @override
  String get searchUnavailable =>
      'Пошук не вдався. Перевірте з\'єднання та спробуйте ще раз.';

  @override
  String get lyricsNoMatches =>
      'Спробуйте інший рядок. Не всі тексти проіндексовано.';

  @override
  String get trackNoMatches =>
      'Додайте виконавця або оберіть інше джерело. Деякі сервіси можуть бути недоступні у вашій мережі.';

  @override
  String get repeatSearch => 'Шукати ще раз';

  @override
  String get lyricMatchesUpper => 'ЗБІГИ ТЕКСТУ';

  @override
  String get tracksUpper => 'ТРЕКИ';

  @override
  String playTrack(String title, String artist) {
    return 'Прослухати $title, $artist';
  }

  @override
  String get familiarLinesUpper => 'ЗНАЙОМІ РЯДКИ';

  @override
  String get bestMatchUpper => 'НАЙКРАЩИЙ ЗБІГ';

  @override
  String get fullVersionOnPlayback =>
      'Повну версію знайдемо, коли розпочнеться відтворення.';

  @override
  String get forgotTitle => 'Ви забули назву.\nАле не музику.';

  @override
  String get startAsYouRemember =>
      'Назва, заголовок або рядок із пісні.\nПочніть із того, що пам\'ятаєте.';

  @override
  String get foreignNameExample => 'Martin Rose';

  @override
  String get foreignNamesCaption => 'Шукайте назви так, як вони звучать';

  @override
  String get rememberOnlyLine => 'Пам\'ятаю лише один рядок';

  @override
  String get findSongByWords => 'Знайдіть пісню за її словами';

  @override
  String get yourArtistsUpper => 'ВАШІ ВИКОНАВЦІ';

  @override
  String get language => 'Мова';

  @override
  String get languageCaption => 'Інтерфейс одразу застосовує ваш вибір';

  @override
  String get systemLanguage => 'Система';

  @override
  String get russian => 'Російська';

  @override
  String get english => 'Англійська';

  @override
  String get themesAndShaders => 'Теми та ефекти';

  @override
  String get themesSubtitle => 'Вигляд, мова та рух тла';

  @override
  String get invalidThemeJson =>
      'Не вдалося прочитати тему. Перевірте формат JSON і значення полів.';

  @override
  String get exportJson => 'Експортувати JSON';

  @override
  String get importJson => 'Імпортувати JSON';

  @override
  String get readyThemes => 'Готові теми';

  @override
  String get gpuShaders => 'Ефекти тла';

  @override
  String get meshGradient => 'Гладкий градієнт GPU з барв треку';

  @override
  String get vinylNoise => 'Зерно вінілової платівки (шум)';

  @override
  String get glassBlur => 'Скляне розмиття (Backdrop Blur)';

  @override
  String get cornerRadius => 'Радіус заокруглення інтерфейсу';

  @override
  String get importThemeTitle => 'Імпортувати тему з JSON';

  @override
  String get pasteThemeJson => 'Вставте JSON-конфігурацію теми:';

  @override
  String get cancel => 'Скасувати';

  @override
  String get apply => 'Застосувати';

  @override
  String get themeApplied => 'Тему застосовано успішно!';

  @override
  String get exportThemeTitle => 'Експортувати тему (JSON)';

  @override
  String get close => 'Закрити';

  @override
  String get copyJson => 'Копіювати JSON';

  @override
  String get jsonCopied => 'JSON теми скопійовано в буфер обміну!';

  @override
  String get libraryUpper => 'БІБЛІОТЕКА';

  @override
  String get localCollection => 'Локальна колекція та плейлисти';

  @override
  String get importShort => 'Імпорт';

  @override
  String get favorites => 'Улюблене';

  @override
  String get playlists => 'Плейлисти';

  @override
  String get history => 'Історія';

  @override
  String get offline => 'Офлайн';

  @override
  String get favoritesEmpty =>
      'Ваше улюблене порожнє.\nТоркніться серця біля трека, щоб додати його сюди.';

  @override
  String get historyEmpty =>
      'Ваша історія прослуховування порожня.\nУвімкніть музику з пошуку — вона з\'явиться тут.';

  @override
  String get noPlaylists => 'У вас ще немає плейлистів';

  @override
  String get importPlaylistHint =>
      'Імпортуйте плейлист зі Spotify або вставте список треків.';

  @override
  String get importMusicAction => 'Імпортувати музику';

  @override
  String get playPlaylist => 'Прослухати плейлист';

  @override
  String playlistStarted(String name, int count) {
    return 'Відтворення «$name» ($count треків)';
  }

  @override
  String get deletePlaylist => 'Видалити плейлист';

  @override
  String get playAll => 'Відтворити все';

  @override
  String get shuffle => 'Перемішати';

  @override
  String get localAudioCache => 'Локальний аудіокеш';

  @override
  String get cacheDescription =>
      'Програшані треки зберігаються локально, щоб слухати їх знову без інтернету.';

  @override
  String deviceUsage(String size) {
    return 'На цьому пристрої: $size';
  }

  @override
  String get clearCache => 'Очистити весь кеш';

  @override
  String savedTracksUpper(int count) {
    return 'ЗБЕРЕЖЕНІ ТРЕКИ ($count):';
  }

  @override
  String get cacheFeaturesUpper => 'МОЖЛИВОСТІ КЕШУ:';

  @override
  String get offlineFirst => 'Спершу офлайн';

  @override
  String get offlineFirstDescription =>
      'При повторному прослуховуванні аудіо завантажується прямо з файлової системи пристрою.';

  @override
  String get maximumBitrate => 'Максимальний бітрейт';

  @override
  String get maximumBitrateDescription =>
      'Чисті потоки Opus/M4A 160–256 кбіт/с зберігаються без перекодування.';

  @override
  String get trafficAndBattery => 'Економте трафік і батарею';

  @override
  String get trafficAndBatteryDescription =>
      'Уникання повторних мережевих запитів допомагає телефону працювати довше.';

  @override
  String get cacheEmpty => 'Кеш порожній';

  @override
  String get cachedTracksAppear =>
      'Завантажені треки з\'являться тут автоматично';

  @override
  String get removeFromCache => 'Видалити з кешу';

  @override
  String get removeCachedTrackTitle => 'Видалити трек із кешу?';

  @override
  String removeCachedTrackBody(String title) {
    return '«$title» буде видалено з цього пристрою.';
  }

  @override
  String get delete => 'Видалити';

  @override
  String get trackRemovedFromCache => 'Трек видалено з кешу';

  @override
  String get clearCacheTitle => 'Очистити кеш?';

  @override
  String get clearCacheBody =>
      'Усі збережені аудіофайли буде видалено з цього пристрою. Улюблене та історія не зміняться.';

  @override
  String get cacheCleared => 'Локальний кеш очищено';

  @override
  String get back => 'Назад';

  @override
  String get playlistActions => 'Дії з плейлистом';

  @override
  String get playlistUpper => 'ПЛЕЙЛИСТ';

  @override
  String get playlistEmpty => 'У цьому плейлисті ще немає треків';

  @override
  String get pasteTrackList => 'Вставте список треків';

  @override
  String get pasteImportLink => 'Вставте посилання для імпорту';

  @override
  String get tracksNotFound => 'За цим посиланням не знайдено треків.';

  @override
  String get importError =>
      'Імпорт не вдався. Перевірте посилання та інтернет-з\'єднання.';

  @override
  String importedPlaylistStarted(int count) {
    return 'Відтворення імпортованого плейлиста ($count треків)';
  }

  @override
  String importedPlaylistName(String platform) {
    return 'Імпорт ($platform)';
  }

  @override
  String playlistSaved(String name) {
    return 'Плейлист «$name» збережено у вашій бібліотеці!';
  }

  @override
  String get spotifyImportSubtitle => 'Spotify • Плейлисти, альбоми та треки';

  @override
  String get artistTrackOrCsv => 'Виконавець — Трек або CSV з Exportify';

  @override
  String get pastePlaylistOrTrackLink =>
      'Вставте посилання на плейлист або трек';

  @override
  String get pasteFromClipboard => 'Вставити з буфера обміну';

  @override
  String get link => 'Посилання';

  @override
  String get trackList => 'Список треків';

  @override
  String get playlistName => 'Назва плейлиста';

  @override
  String get startImport => 'Розпочати імпорт';

  @override
  String importedCollectionMeta(String author, int count) {
    return '$author • $count треків';
  }

  @override
  String get importedFromSpotify => 'Імпортовано зі Spotify';

  @override
  String get importedFromDeezer => 'Імпортовано з Deezer';

  @override
  String get importIntro =>
      'Заберіть свої плейлисти з собою. Скористайтеся посиланням Spotify, списком треків або файлом Exportify.';

  @override
  String get importTextTab => 'Текст';

  @override
  String get importFileTab => 'CSV / TXT';

  @override
  String get importChooseFile => 'Обрати файл';

  @override
  String get importFileHint =>
      'Оберіть CSV, експортований з Exportify, або список треків TXT. UTF-8, до 10 МБ і 10 000 треків.';

  @override
  String get importFileAndroidOnly =>
      'Вибір файлів доступний на Android. Тут можна вставити вміст CSV або списку треків.';

  @override
  String get importTextHint =>
      'Рядок на рядок: Виконавець — Трек. Також можна вставити весь CSV, разом із заголовком.';

  @override
  String get importPreview => 'Перегляд треків';

  @override
  String get importedFromCsv => 'Імпортовано з CSV';

  @override
  String get importedFromText => 'Імпортовано зі списку треків';

  @override
  String importMoreTracks(int count) {
    return 'І ще $count';
  }

  @override
  String get importMetadataHint =>
      'Плейлист зберігається на цьому пристрої. Аудіо шукається під час відтворення трека; імпорт не завантажує пісні.';

  @override
  String get importAnother => 'Імпортувати щось інше';

  @override
  String get importReading => 'Читаємо ваш плейлист…';

  @override
  String get importSaving => 'Зберігаємо до бібліотеки…';

  @override
  String get importNameRequired => 'Уведіть назву плейлиста.';

  @override
  String get importNameExists =>
      'Плейлист із такою назвою вже існує. Оберіть іншу назву, щоб зберегти обидва.';

  @override
  String get importSaveFailed =>
      'Не вдалося зберегти плейлист. Ваш попередній перегляд залишився — спробуйте ще раз.';

  @override
  String get importFileTooLarge =>
      'Файл перевищує 10 МБ. Розділіть плейлист на менші експорти.';

  @override
  String get importFileUnsupported => 'Оберіть файл .csv або .txt.';

  @override
  String get importFileEncoding =>
      'Не вдалося прочитати кодування тексту. Збережіть файл у UTF-8 і спробуйте ще раз.';

  @override
  String get importCsvInvalid =>
      'CSV неповний або пошкоджений. Експортуйте його знову, не змінюючи стовпців та лапок.';

  @override
  String get importCsvMissingColumns =>
      'CSV потребує стовпців Track Name і Artist Name(s) або Title і Artist. Оберіть оригінальний експорт Exportify.';

  @override
  String get importFileEmpty =>
      'Не знайдено жодного трека. Оберіть заповнений експорт або вставте список Виконавець — Трек.';

  @override
  String get importTooManyTracks =>
      'Один імпорт може містити до 10 000 треків. Розділіть цей плейлист; ще нічого не збережено.';

  @override
  String get importFileReadFailed =>
      'Не вдалося відкрити цей файл. Перевірте, чи він доступний на пристрої, та оберіть його знову.';

  @override
  String get importSpotifyBlocked =>
      'Spotify не поділився цим плейлистом у вашому регіоні. Експортуйте його через Exportify й оберіть файл CSV.';

  @override
  String get listen => 'Прослухати';

  @override
  String get addToPlaylists => 'Додати до плейлистів';

  @override
  String trackSemantics(String title, String artist) {
    return 'Трек $title, $artist';
  }

  @override
  String get trackActions => 'Дії з треком';

  @override
  String get updatesTitle => 'Оновлення';

  @override
  String get accountTitle => 'Акаунт';

  @override
  String get waveLoading => 'Шукаємо схожі треки…';

  @override
  String get sleepTimer => 'Таймер сну';

  @override
  String sleepMinutes(String value) {
    return '$value';
  }

  @override
  String get sleepUntilTrackEnd => 'До кінця треку';

  @override
  String get sleepCancel => 'Вимкнути';

  @override
  String get dislike => 'Не подобається';

  @override
  String get dislikeRemove => 'Прибрати зі схованих';

  @override
  String dislikeSaved(String artist) {
    return 'Сховано: $artist';
  }

  @override
  String get exportPlaylist => 'Експорт CSV';

  @override
  String get playlistExported => 'Плейлист вивантажено';

  @override
  String get exportFailed => 'Не вдалося вивантажити';

  @override
  String get downloadAll => 'Завантажити все';

  @override
  String get statsTitle => 'Статистика';

  @override
  String get statsPlays => 'Прослуховувань';

  @override
  String get statsFavorites => 'Обране';

  @override
  String get statsPlaylists => 'Плейлисти';

  @override
  String get statsTopArtists => 'Топ артистів';

  @override
  String get statsTopTracks => 'Топ треків';

  @override
  String resumeTitle(String device) {
    return 'Продовжити на $device';
  }

  @override
  String get alwaysOnTop => 'Тримати вікно поверх';

  @override
  String get randomPick => 'Випадкова рекомендація';

  @override
  String get accountCaption => 'Синхронізація бібліотеки між пристроями';

  @override
  String get nickname => 'Нік';

  @override
  String get nicknameHint => '3–20 символів: букви, цифри, . _ -';

  @override
  String get password => 'Пароль';

  @override
  String get passwordMinHint => 'Щонайменше 6 символів';

  @override
  String get signIn => 'Увійти';

  @override
  String get signUp => 'Створити акаунт';

  @override
  String get haveAccountToggle => 'Вже маєте акаунт? Увійти';

  @override
  String get noAccountToggle => 'Ще немає акаунта? Створіть';

  @override
  String get signOut => 'Вийти';

  @override
  String get syncNow => 'Синхронізувати';

  @override
  String get syncing => 'Синхронізація…';

  @override
  String syncedAt(String time) {
    return 'Синхронізовано: $time';
  }

  @override
  String get neverSynced => 'Ще не синхронізовано';

  @override
  String get errorNicknameTaken => 'Цей нік уже зайнятий';

  @override
  String get errorNicknameInvalid => 'Нік: 3–20 символів, букви/цифри/._-';

  @override
  String get errorInvalidCredentials => 'Неправильний нік або пароль';

  @override
  String get errorWeakPassword => 'Пароль занадто короткий';

  @override
  String get errorNetwork => 'Немає з\'єднання';

  @override
  String get errorServer => 'Помилка сервера, спробуйте пізніше';

  @override
  String currentVersion(String version) {
    return 'Версія $version';
  }

  @override
  String get checkForUpdates => 'Перевірити оновлення';

  @override
  String get checkingForUpdates => 'Перевірка…';

  @override
  String get upToDate => 'Установлено останню версію';

  @override
  String updateAvailable(String version) {
    return 'Доступна версія $version';
  }

  @override
  String get downloadingUpdate => 'Завантаження оновлення…';

  @override
  String get installUpdate => 'Встановити';

  @override
  String get updateCheckFailed =>
      'Не вдалося перевірити оновлення. Перевірте інтернет.';

  @override
  String get installPermissionNeeded =>
      'Дозвольте Hook встановлювати програми та натисніть «Встановити» ще раз.';

  @override
  String updateSize(String size) {
    return '$size МБ';
  }

  @override
  String get download => 'Завантажити';

  @override
  String get downloading => 'Завантаження…';

  @override
  String get downloaded => 'Завантажено';

  @override
  String get downloadFailed => 'Не вдалося завантажити';

  @override
  String get removeDownload => 'Видалити завантаження';

  @override
  String get downloadSavedOffline => 'Збережено офлайн';

  @override
  String get startWaveFromTrack => 'Почати хвилю з цього трека';

  @override
  String get addToQueue => 'Додати до черги';

  @override
  String addedToQueue(String title) {
    return 'Додано до черги: $title';
  }

  @override
  String get removeFavorite => 'Прибрати з улюблених';

  @override
  String get addFavorite => 'Додати до улюблених';

  @override
  String get addToPlaylist => 'Додати до плейлиста';

  @override
  String get goToArtist => 'До виконавця';

  @override
  String get myPlaylist => 'Мій плейлист';

  @override
  String get newPlaylist => 'Новий плейлист';

  @override
  String get name => 'Назва';

  @override
  String get create => 'Створити';

  @override
  String get loading => 'Завантаження…';

  @override
  String get pause => 'Пауза';

  @override
  String get play => 'Пуск';

  @override
  String get next => 'Далі';

  @override
  String get speedAndPitch => 'Швидкість і висота тону';

  @override
  String speedValue(String value) {
    return 'Швидкість: ${value}x';
  }

  @override
  String pitchValue(String value) {
    return 'Висота: ${value}x';
  }

  @override
  String get reset => 'Скинути';

  @override
  String get moreActions => 'Більше дій';

  @override
  String get playbackQueue => 'Черга відтворення';

  @override
  String get queueEmpty => 'Черга порожня';

  @override
  String get selectingSource => 'Вибір джерела';

  @override
  String get collapsePlayer => 'Згорнути програвач';

  @override
  String get nowPlayingUpper => 'ЗАРАЗ ГРАЄ';

  @override
  String get queue => 'Черга';

  @override
  String get startWave => 'Почати хвилю';

  @override
  String get cover => 'Обкладинка';

  @override
  String get karaokeLyrics => 'Текст караоке';

  @override
  String get findMusicStart => 'Знайдіть музику та почніть відтворення';

  @override
  String get playbackNotStarted => 'Відтворення ще не почалося';

  @override
  String get openSearchFirstTrack =>
      'Відкрийте пошук, щоб знайти свій перший трек';

  @override
  String get sourceSoundCloud => 'SoundCloud';

  @override
  String get sourceDevice => 'На пристрої';

  @override
  String get sourceCatalog => 'Каталог';

  @override
  String get sourceYouTube => 'YouTube';

  @override
  String get sourceAudius => 'Audius';

  @override
  String get sourceServer => 'Сервер';

  @override
  String get onboardingWelcomeTitle => 'Вітаємо в Hook';

  @override
  String get onboardingWelcomeCaption =>
      'Музика, тексти та ваш власний візуальний стиль. Оберіть мову, щоб почати — її можна змінити в налаштуваннях.';

  @override
  String get onboardingSkip => 'Пропустити';

  @override
  String get onboardingNext => 'Далі';

  @override
  String get onboardingStart => 'Почати слухати';

  @override
  String get onboardingMicrogTitle => 'MicroG і обліковий запис Google';

  @override
  String get onboardingMicrogBody =>
      'MicroG відтворює сервіси Google на кастомних прошивках Android, які постачаються без них. Hook використовує ці сервіси лише для однієї необов\'язкової функції: підключення облікового запису YouTube для імпорту плейлистів. Для відтворення музики MicroG і будь-які сервіси Google не потрібні.';

  @override
  String get onboardingMicrogNote =>
      'Відтворення не залежить від MicroG. Підключення облікового запису — необов\'язкове.';

  @override
  String get onboardingMicrogDownload => 'Завантажити MicroG';

  @override
  String get onboardingMicrogStatusChecking => 'Перевіряємо сервіси Google…';

  @override
  String onboardingMicrogStatusOk(String version) {
    return 'Сервіси Google є на цьому пристрої ($version). Імпорт облікового запису запрацює одразу.';
  }

  @override
  String onboardingMicrogStatusReVanced(String version) {
    return 'Виявлено ReVanced GmsCore ($version). Офіційний SDK входу Google з ним несумісний, тому підключення облікового запису може не запрацювати. Відтворення не постраждає.';
  }

  @override
  String get onboardingMicrogStatusMissing =>
      'Сервіси Google не знайдено. Щоб імпортувати плейлисти з облікового запису YouTube, спершу встановіть MicroG — або пропустіть і користуйтеся Hook без облікового запису.';

  @override
  String lyricsView(String mode) {
    return 'Вигляд тексту · $mode';
  }

  @override
  String get lyricsReadingRhythm => 'Ваш ритм читання';

  @override
  String get lyricsModeSubtitle => 'Три способи наблизитися до пісні.';

  @override
  String get lyricsModeLines => 'Рядки';

  @override
  String get lyricsModeKaraoke => 'Караоке';

  @override
  String get lyricsModeFocus => 'Фокус';

  @override
  String get lyricsModeLinesDescription =>
      'Спокійний текст із підсвіченим поточним рядком';

  @override
  String get lyricsModeKaraokeDescription =>
      'Слова плавно засвічуються разом із вокалом';

  @override
  String get lyricsModeFocusDescription => 'Один великий рядок. Більше нічого';

  @override
  String get lyricsModeSaveFailed => 'Не вдалося зберегти вигляд тексту.';

  @override
  String get lyricsModeFootnote =>
      'Ваш вибір зберігається для наступних пісень. Точність караоке залежить від даних джерела: без часу на слово підсвічування приблизне, а без часових міток текст стоїть на місці.';

  @override
  String get lyricsNotFound => 'Текст не знайдено';

  @override
  String get karaokeUnavailable => 'Текст караоке недоступний для цього трека';

  @override
  String get unsyncedLyrics => 'Несинхронізований текст';

  @override
  String get wordSyncUpper => 'СИНХРОНІЗАЦІЯ СЛОВО ЗА СЛОВОМ';

  @override
  String get lineSyncUpper => 'СИНХРОНІЗАЦІЯ РЯДОК ЗА РЯДКОМ';

  @override
  String get adjustLyricsSync => 'Налаштувати синхронізацію тексту';

  @override
  String get startsSoon => 'Скоро почнеться';

  @override
  String get musicContinues => 'Музика триває';

  @override
  String get decreaseLyricsOffset => 'Зменшити зміщення на 0,1 с';

  @override
  String lyricsOffset(String value) {
    return 'Зміщення: $value с';
  }

  @override
  String get increaseLyricsOffset => 'Збільшити зміщення на 0,1 с';

  @override
  String get hideSetting => 'Сховати налаштування';

  @override
  String get fullscreenLyrics => 'На весь екран';

  @override
  String get exitFullscreenLyrics => 'Згорнути текст';

  @override
  String get lyricsOffsetSaveFailed => 'Не вдалося зберегти зміщення тексту.';

  @override
  String get audioForbidden =>
      'Аудіосервер відмовив у доступі (HTTP 403). Трек знайдено, але його потік недоступний. VPN не гарантує доступу до аудіо.';

  @override
  String get fullVersionUnavailable =>
      'У доступних джерелах не знайдено повної версії. Перевірте з\'єднання або спробуйте пізніше.';

  @override
  String sourcePlaybackFailed(String source) {
    return '$source не зміг відтворити цей трек. Перевірте з\'єднання або спробуйте пізніше.';
  }

  @override
  String get recentQueriesUpper => 'НЕДАВНІ ЗАПИТИ';

  @override
  String get clearHistory => 'Очистити';

  @override
  String get waveFromArtist => 'Хвиля від виконавця';

  @override
  String get popularTracksUpper => 'ПОПУЛЯРНІ ТРЕКИ';

  @override
  String artistTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count треків',
      many: '$count треків',
      few: '$count треки',
      one: '$count трек',
      zero: 'поки немає треків',
    );
    return '$_temp0';
  }

  @override
  String get volume => 'Гучність';

  @override
  String get systemVolume => 'Система';

  @override
  String get appVolume => 'Рівень Hook';

  @override
  String get mute => 'Без звуку';

  @override
  String get unmute => 'Увімкнути звук';

  @override
  String get volumeMixer => 'Звук і гучність';

  @override
  String get systemVolumeCaption =>
      'Загальний рівень виводу Windows для всіх програм';

  @override
  String get appVolumeCaption => 'Лише всередині Hook, поверх системного рівня';

  @override
  String get volumeKeysHint => 'Ctrl + ↑ ↓ — гучність · M — без звуку';

  @override
  String get volumeUnavailable =>
      'Системна гучність недоступна на цьому пристрої';

  @override
  String get cacheFolder => 'Тека зберігання';

  @override
  String get copyPath => 'Копіювати шлях';

  @override
  String get pathCopied => 'Шлях скопійовано до буфера обміну';

  @override
  String get previousTrack => 'Попередній трек';

  @override
  String get repeatPlayback => 'Повтор';

  @override
  String get openPlayer => 'Відкрити плеєр';

  @override
  String get statsWeek => 'Останні 7 днів';

  @override
  String get keyboardShortcuts => 'Гарячі клавіші';

  @override
  String get shortcutsCaption => 'Працюють усюди, крім полів введення.';

  @override
  String get shortcutsSeek => 'Перемотування на 10 секунд';

  @override
  String get playPauseShortcut => 'Грати / пауза';

  @override
  String get ageRestrictedTrack =>
      'Трек із віковим обмеженням (18+). Серверу потрібні куки YouTube від акаунта, який увійшов у систему.';

  @override
  String get haptics => 'Вібрація';

  @override
  String get hapticsDescription =>
      'Коротка вібрація, коли натискання щось змінює. Лише Android та iOS.';

  @override
  String get reduceMotion => 'Менше анімації';

  @override
  String get reduceMotionDescription =>
      'Вимикає переходи та анімовані фони. Допомагає на слабких пристроях і при чутливості до руху.';

  @override
  String get backgroundPrefetch => 'Попереднє завантаження';

  @override
  String get backgroundPrefetchDescription =>
      'Готує наступні треки заздалегідь, щоб перемикання починалося миттєво. Витрачає трохи більше трафіку.';

  @override
  String get playbackSettings => 'Відтворення';

  @override
  String get errorAccountSetup =>
      'Accounts are not enabled on the server. In Supabase, turn off Authentication → Sign In / Providers → Email → «Confirm email», then try again.';

  @override
  String get errorRateLimited =>
      'Too many attempts. Wait a minute and try again.';

  @override
  String get syllableSyncUpper => 'ПОСКЛАДОВА СИНХРОНІЗАЦІЯ';

  @override
  String get returnToCurrentLine => 'До поточного рядка';

  @override
  String get lyricsPaused => 'Пауза';

  @override
  String get lyricsCopyLine => 'Копіювати рядок';

  @override
  String get lyricsShareQuote => 'Поділитися цитатою';

  @override
  String get lyricsSyncToHere => 'Прив’язати рядок до поточного моменту';

  @override
  String get lyricsSeekToLine => 'Перейти до рядка';

  @override
  String get lyricsCopied => 'Рядок скопійовано';

  @override
  String get lyricsSyncedHere => 'Синхронізацію вирівняно за рядком';

  @override
  String lyricsSongwriters(String names) {
    return 'Автори: $names';
  }

  @override
  String get songPartIntro => 'Інтро';

  @override
  String get songPartVerse => 'Куплет';

  @override
  String get songPartPreChorus => 'Передприспів';

  @override
  String get songPartChorus => 'Приспів';

  @override
  String get songPartBridge => 'Бридж';

  @override
  String get songPartOutro => 'Аутро';

  @override
  String get songPartSolo => 'Соло';

  @override
  String get lyricsShareCard => 'Листівка з цитатою';

  @override
  String get lyricsImportFile => 'Завантажити .lrc / .ttml';

  @override
  String get lyricsImported => 'Текст пісні завантажено для цього треку';

  @override
  String get lyricsImportFailed => 'Не вдалося прочитати текст із файлу';

  @override
  String get lyricsIncludeMoreLines => 'Додати рядок';

  @override
  String get lyricsRemoveLastLine => 'Прибрати рядок';

  @override
  String get lyricsExportCard => 'Надіслати листівку';

  @override
  String get homeWaveEmptyTitle => 'Не знаєте, що послухати?';

  @override
  String get homeWaveEmptySubtitle =>
      'Увімкніть випадковий мікс — ми одразу запустимо трек і підберемо хвилю.';

  @override
  String get playbackGroupTitle => 'Відтворення';

  @override
  String get saveGroupTitle => 'Зберегти';

  @override
  String get moreGroupTitle => 'Ще';

  @override
  String get playbackChannelDescription => 'Керування музикою у сповіщеннях';

  @override
  String get waveContextPrefix => 'Хвиля';

  @override
  String get similarTracksPrefix => 'Схожі треки';

  @override
  String get errorAgeRestricted =>
      'Трек із віковим обмеженням (18+). Серверу потрібні файли cookie YouTube з акаунта.';

  @override
  String get errorForbidden =>
      'Аудіосервер відхилив доступ (HTTP 403). Трек знайдено, але потік недоступний.';

  @override
  String get errorCatalogUnavailable =>
      'Повну версію не знайдено у доступних джерелах. Перевірте мережу або спробуйте пізніше.';

  @override
  String errorSourceUnavailable(String source) {
    return 'Джерело $source не змогло відтворити трек. Перевірте мережу або спробуйте пізніше.';
  }

  @override
  String get artistLatestSingle => 'Останній сингл';

  @override
  String get artistLatestRelease => 'Останній реліз';

  @override
  String get artistShowAll => 'Показати всі';

  @override
  String get artistShowLess => 'Згорнути';

  @override
  String get artistAlbums => 'Альбоми';

  @override
  String get artistSingles => 'Сингли та мініальбоми';

  @override
  String get artistSimilar => 'Схожі виконавці';

  @override
  String get artistAbout => 'Про виконавця';

  @override
  String get artistMore => 'Ще';

  @override
  String get artistLess => 'Згорнути';

  @override
  String get lyricsShowPerformers => 'Показувати, хто співає';

  @override
  String get lyricsShowPerformersDescription =>
      'Мітка з виконавцем у дуетах, фітах і при зміні партій.';

  @override
  String get lyricsShowSections => 'Секції та навігація текстом';

  @override
  String get lyricsShowSectionsDescription =>
      'Заголовки «Куплет / Приспів» та панель швидкого переходу.';

  @override
  String get lyricsAutoIntro => 'Автокомпенсація інтро';

  @override
  String get lyricsAutoIntroDescription =>
      'Автоматично зсуває текст, якщо запис має довший вступ.';

  @override
  String get settingsGroupAppearance => 'Зовнішній вигляд і мова';

  @override
  String get settingsGroupConnections => 'Підключення та джерела';

  @override
  String get lyricsSource => 'Сервіс тексту';

  @override
  String get lyricsSourceSubtitle =>
      'Джерело за замовчуванням. Для окремого треку можна змінити прямо в тексті.';

  @override
  String get lyricsSourceTrackHint =>
      'Перемкни сервіс, якщо слова поспішають або відстають';

  @override
  String get lyricsSourceAuto => 'Авто (найкращий)';

  @override
  String get lyricsSourceAutoSubtitle => 'Обирає найточнішу синхронізацію';

  @override
  String get lyricsSourceSearching => 'Перевіряю наявність…';

  @override
  String get lyricsSourceNotFound => 'Не знайдено для цього треку';

  @override
  String get lyricsSourceChangeButton => 'Змінити сервіс';

  @override
  String downloadStarted(String title) {
    return 'Downloading “$title”…';
  }

  @override
  String downloadFinished(String title) {
    return 'Saved offline: $title';
  }

  @override
  String downloadFailedTitle(String title) {
    return 'Couldn\'t download: $title';
  }

  @override
  String get downloadRetry => 'Retry';

  @override
  String get retryDownload => 'Retry download';

  @override
  String downloadsBatchDone(int done, int failed) {
    return 'Saved: $done, failed: $failed';
  }

  @override
  String get downloadsBatchCancelled => 'Download cancelled';

  @override
  String downloadsProgress(int done, int total) {
    return '$done of $total';
  }

  @override
  String mixUpdatedOn(String date) {
    return 'Updated $date';
  }

  @override
  String mixPlayingOf(int index, int total) {
    return 'Playing · $index of $total';
  }

  @override
  String mixPausedOf(int index, int total) {
    return 'Paused · $index of $total';
  }

  @override
  String get mixSaveToPlaylists => 'Save to playlists';

  @override
  String get mixSavedToPlaylists => 'Mix saved to playlists';

  @override
  String get mixSaved => 'Saved to playlists';

  @override
  String get mixSaveFailed => 'Couldn\'t save the mix';

  @override
  String get mixDownload => 'Download mix';

  @override
  String get mixRebuild => 'Rebuild mix';

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h h $m min';
  }

  @override
  String durationMinutes(int m) {
    return '$m min';
  }

  @override
  String get continueListening => 'Continue listening';

  @override
  String get homeYourArtists => 'Your artists';

  @override
  String get getStartedTitle => 'Getting started';

  @override
  String get getStartedSubtitle =>
      'Three quick ways to fill Hook with your music';

  @override
  String get getStartedSearch => 'Find your first tracks';

  @override
  String get getStartedSearchDetail =>
      'By track, artist or even a line of lyrics';

  @override
  String get getStartedImport => 'Bring your playlists';

  @override
  String get getStartedImportDetail =>
      'Import from Spotify links, lists or CSV';

  @override
  String get getStartedRandom => 'Start a random wave';

  @override
  String get getStartedRandomDetail =>
      'One tap for a track and a wave of similar music';

  @override
  String get genresTitle => 'Genres';

  @override
  String get genrePop => 'Pop';

  @override
  String get genreRock => 'Rock';

  @override
  String get genreHipHop => 'Hip-hop';

  @override
  String get genreElectronic => 'Electronic';

  @override
  String get genrePhonk => 'Phonk';

  @override
  String get genreRnb => 'R&B';

  @override
  String get genreJazz => 'Jazz';

  @override
  String get genreIndie => 'Indie';

  @override
  String get genreClassical => 'Classical';

  @override
  String get genreLofi => 'Lo-fi';

  @override
  String get genreMetal => 'Metal';

  @override
  String get genreReggae => 'Reggae';

  @override
  String get librarySearchHint => 'Search in library';

  @override
  String get sortBy => 'Sort';

  @override
  String get sortRecent => 'Recent first';

  @override
  String get sortTitle => 'By title';

  @override
  String get sortArtist => 'By artist';

  @override
  String get sortDuration => 'By duration';

  @override
  String get sortSize => 'By track count';

  @override
  String selectedCount(int count) {
    return '$count selected';
  }

  @override
  String get selectAll => 'Select all';

  @override
  String get clearSelection => 'Clear selection';

  @override
  String get downloadSelected => 'Download selected';

  @override
  String get removeFromHistory => 'Remove from history';

  @override
  String get addedToPlaylist => 'Added to playlist';

  @override
  String get compactLists => 'Compact lists';

  @override
  String get compactListsDescription =>
      'Denser track rows — more songs fit on screen';

  @override
  String get libraryNoMatches => 'Nothing matches your search';

  @override
  String get recommendationQuality => 'Якість рекомендацій';

  @override
  String get recommendationQualityOriginalsOnly => 'Тільки оригінали';

  @override
  String get recommendationQualityOriginalsOnlyHint =>
      'Лише підтверджені офіційні релізи. Неперевірені завантаження не пропонуються.';

  @override
  String get recommendationQualityPreferOriginals =>
      'Віддавати перевагу оригіналам';

  @override
  String get recommendationQualityPreferOriginalsHint =>
      'Спочатку офіційні записи; сторонні копії — лише якщо оригіналу немає.';

  @override
  String get recommendationQualityAllVersions => 'Усі версії';

  @override
  String get recommendationQualityAllVersionsHint =>
      'Також показувати ремікси, кавери та інші версії.';

  @override
  String get reportReupload => 'Це перезалив';

  @override
  String get reuploadReportedNotice =>
      'Позначено як перезалив. Цей запис більше не вибирається автоматично.';

  @override
  String get reuploadUndo => 'Скасувати позначку';

  @override
  String get reuploadFindOriginal => 'Знайти оригінал';

  @override
  String get reuploadSwitchOriginal => 'Перейти до оригіналу';

  @override
  String reuploadOriginalFound(String source) {
    return 'Знайдено оригінал: $source';
  }

  @override
  String get reuploadNoOriginal =>
      'Підтвердженого оригіналу не знайдено. Запис просто буде виключено.';

  @override
  String get reuploadSwitched => 'Увімкнено оригінальний запис';

  @override
  String get reuploadFindingOriginal => 'Шукаю оригінал…';
}
