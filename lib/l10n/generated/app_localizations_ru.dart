// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get quickPlaylist => 'В плейлист';

  @override
  String get trackShare => 'Поделиться';

  @override
  String get saveMoment => 'Момент';

  @override
  String get savedMoments => 'Мои моменты';

  @override
  String get trackAlbum => 'Открыть альбом';

  @override
  String get trackVersions => 'Другие версии';

  @override
  String get switchSource => 'Сменить источник';

  @override
  String get trackDetails => 'О треке';

  @override
  String get hideSong => 'Не рекомендовать трек';

  @override
  String get restoreSong => 'Вернуть в рекомендации';

  @override
  String get reportSong => 'Сообщить о проблеме';

  @override
  String get wrongSong => 'Играет другой трек';

  @override
  String get poorAudio => 'Плохое качество звука';

  @override
  String get cannotPlay => 'Не запускается';

  @override
  String get shareFrom => 'С момента';

  @override
  String get audioProvider => 'Источник';

  @override
  String get audioFormat => 'Формат';

  @override
  String get audioBitrate => 'Битрейт';

  @override
  String get trackDuration => 'Длительность';

  @override
  String get noOtherSource => 'Подходящей записи нет';

  @override
  String get audioControls => 'Настройки звука';

  @override
  String get recognizeMusic => 'Узнать трек';

  @override
  String get recognitionHint =>
      'Нажмите на микрофон. Hook послушает 11 секунд, отправит в Shazam только аудиоотпечаток и включит трек с найденного момента.';

  @override
  String get recognitionSilent =>
      'Почти ничего не слышно. Проверьте микрофон и поднесите телефон ближе к музыке.';

  @override
  String get recognitionRecording => 'Слушаю музыку…';

  @override
  String get recognitionLooking => 'Ищу совпадение…';

  @override
  String get recognitionMissing =>
      'Не удалось узнать трек. Поднесите телефон ближе к музыке.';

  @override
  String get recognitionMic =>
      'Микрофон недоступен. Проверьте разрешение в настройках Android.';

  @override
  String get recognitionError =>
      'Не удалось связаться с Shazam. Проверьте соединение и попробуйте ещё раз.';

  @override
  String get recognitionNoStream =>
      'Трек найден, но подходящая запись недоступна.';

  @override
  String get recognitionSuccess => 'Трек найден';

  @override
  String get settingsLyrics => 'Тексты песен';

  @override
  String get waveName => 'Ваша волна';

  @override
  String get appTitle => 'Hook';

  @override
  String get settings => 'Настройки';

  @override
  String get settingsCaption => 'Изменения сохраняются на этом устройстве.';

  @override
  String get playerSettings => 'Плеер';

  @override
  String get lyricsAutoHide => 'Скрывать управление';

  @override
  String get lyricsAutoHideDescription =>
      'Через 10 секунд без касаний. Смахните вверх, чтобы вернуть.';

  @override
  String get showPlayerControls => 'Вернуть управление';

  @override
  String get equalizer => 'Эквалайзер';

  @override
  String get equalizerEnabled => 'Обработка звука';

  @override
  String get equalizerPresets => 'Характер звучания';

  @override
  String get equalizerFlat => 'Оригинал';

  @override
  String get equalizerBass => 'Глубокий бас';

  @override
  String get equalizerVocal => 'Вокал';

  @override
  String get equalizerRock => 'Рок';

  @override
  String get equalizerElectronic => 'Электроника';

  @override
  String get equalizerSoft => 'Мягкий';

  @override
  String get equalizerCustom => 'Свой';

  @override
  String get equalizerBands => 'Частотные полосы';

  @override
  String get equalizerBassBoost => 'Усиление баса';

  @override
  String get equalizerBassUnsupported =>
      'Дополнительное усиление баса не поддерживается. Используй низкочастотные полосы.';

  @override
  String get equalizerPreamp => 'Предусиление';

  @override
  String get equalizerHeadroom => 'Автоматический запас';

  @override
  String get equalizerHeadroomDescription =>
      'Снижает громкость при усилении частот, оставляя запас для пиков. Это не лимитер.';

  @override
  String get equalizerWaiting =>
      'Запусти трек, чтобы подключить эквалайзер к его аудиосессии.';

  @override
  String get equalizerUnsupported =>
      'Обработка звука пока доступна только на Android.';

  @override
  String get equalizerFailed =>
      'Устройство не смогло включить аудиоэффекты. Музыка может играть без них.';

  @override
  String get equalizerRetry => 'Подключить эффекты снова';

  @override
  String get equalizerLive =>
      'Изменения слышны сразу и сохраняются на этом устройстве.';

  @override
  String get equalizerCompare => 'Сравнить';

  @override
  String get equalizerCompareHint => 'Удерживай, чтобы услышать оригинал';

  @override
  String get equalizerSpeech => 'Речь';

  @override
  String get equalizerNight => 'Ночь';

  @override
  String get equalizerCurveHint =>
      'Тяни точки, чтобы настроить полосы; двойной тап сбрасывает полосу';

  @override
  String get equalizerOutput => 'Усиление и запас';

  @override
  String equalizerReduction(String db) {
    return 'Снижение громкости: $db';
  }

  @override
  String get equalizerDisabledHint =>
      'Обработка выключена — настройки применятся после включения.';

  @override
  String get equalizerMyPresets => 'Мои пресеты';

  @override
  String get equalizerSavePreset => 'Сохранить пресет';

  @override
  String get equalizerPresetName => 'Название пресета';

  @override
  String get equalizerPresetNameDuplicate =>
      'Пресет с таким именем уже есть — сохранение заменит его.';

  @override
  String equalizerPresetLimit(int count) {
    return 'Можно сохранить до $count пресетов.';
  }

  @override
  String get equalizerRenamePreset => 'Переименовать';

  @override
  String equalizerDeletePresetQuestion(String name) {
    return 'Удалить «$name»?';
  }

  @override
  String get youtubeAccount => 'YouTube-аккаунт';

  @override
  String get youtubeAccountReadOnly =>
      'Доступ только для чтения плейлистов. Вход не гарантирует доступность аудио.';

  @override
  String get youtubeAccountCompatibility =>
      'Совместимость и конфиденциальность';

  @override
  String get youtubeAccountSubtitle =>
      'Подключение аккаунта и импорт плейлистов';

  @override
  String get youtubeAccountPrivacy =>
      'Hook запрашивает доступ только для чтения YouTube. Пароль вводится только в системном окне Google, не в Hook. Токен не передаётся серверу Hook и хранится только в памяти. После перезапуска приложения потребуется подключиться снова.';

  @override
  String get youtubeAccountPlaybackNotice =>
      'Вход даёт доступ к данным аккаунта, а не к аудиопотокам. Он не гарантирует устранение ошибки 403. Импорт сохраняет записи YouTube, не подменяя их другим источником.';

  @override
  String get youtubeAccountConnect => 'Подключить аккаунт';

  @override
  String get youtubeAccountDisconnect => 'Отключить в Hook';

  @override
  String get youtubeAccountDisconnected => 'Аккаунт не подключён';

  @override
  String get youtubeAccountDisconnectNotice =>
      'Отключить аккаунт только в Hook? Сохранённые плейлисты останутся. Выход из Google и MicroG на телефоне не выполняется.';

  @override
  String get youtubeAccountSystem => 'Системные Google API';

  @override
  String get youtubeAccountServicesMissing =>
      'Совместимые системные Google API недоступны. Отдельный ReVanced GmsCore не заменяет их для входа в Hook.';

  @override
  String get youtubeAccountMicrogNotice =>
      'ReVanced GmsCore обнаружен отдельно. Hook не использует аккаунты и токены ReVanced. Системный MicroG может обслуживать совместимые Google API, но его совместимость с этим способом входа не гарантируется.';

  @override
  String get youtubeAccountRevancedFound => 'YouTube Music ReVanced установлен';

  @override
  String get youtubeAccountPlaylists => 'Плейлисты аккаунта';

  @override
  String get youtubeAccountNoPlaylists =>
      'Доступных плейлистов нет. Некоторые автоматические подборки YouTube Music не доступны через YouTube Data API.';

  @override
  String get youtubeAccountMore => 'Загрузить ещё';

  @override
  String get youtubeAccountPreview => 'Подготовить импорт';

  @override
  String youtubeAccountProgress(int count) {
    return 'Получено треков: $count';
  }

  @override
  String youtubeAccountUnavailableTracks(int count) {
    return 'Недоступных записей пропущено: $count. Они не заменяются другими треками.';
  }

  @override
  String get youtubeAccountSetup => 'Настройка входа';

  @override
  String get youtubeAccountSetupBody =>
      'Разработчику необходимо включить YouTube Data API v3 в Google Cloud, создать OAuth-клиент Android для com.hook.music с SHA-1 ключа установленной сборки и настроить экран согласия. Для режима тестирования добавить разрешённых пользователей. Инструкция: docs/YOUTUBE_ACCOUNT_SETUP.md. Пароль, client_secret и чужие токены в приложение не добавляются.';

  @override
  String get youtubeAccountConfigError =>
      'Вход не настроен для этой сборки. Проверьте OAuth-клиент Android, package name, SHA-1 и разрешённых тестовых пользователей в Google Cloud.';

  @override
  String get youtubeAccountPermissionError =>
      'Не получено разрешение на чтение данных YouTube.';

  @override
  String get youtubeAccountExpired =>
      'Сессия истекла. Подключите аккаунт снова.';

  @override
  String get youtubeAccountNoChannel =>
      'У выбранного аккаунта нет доступного канала YouTube.';

  @override
  String get youtubeAccountQuota =>
      'Лимит YouTube API исчерпан. Попробуйте позже.';

  @override
  String get youtubeAccountFailed =>
      'Не удалось получить данные YouTube. Проверьте подключение и повторите попытку.';

  @override
  String get youtubeAccountUnsupported =>
      'Подключение аккаунта поддерживается только на Android с совместимыми системными Google API.';

  @override
  String get importedFromYouTube => 'Импорт из аккаунта YouTube';

  @override
  String get translateLyrics => 'Перевести текст';

  @override
  String get hideTranslation => 'Скрыть перевод';

  @override
  String get cancelTranslation => 'Отменить перевод';

  @override
  String get translationLoading => 'Подготовка перевода…';

  @override
  String get translationAttribution =>
      'Автоматический перевод: Google Translate';

  @override
  String get translationNotice =>
      'Перевод может неточно передавать смысл песни. Подсветка слов относится только к оригиналу.';

  @override
  String get translationModelTitle => 'Скачать языковую модель?';

  @override
  String get translationModelBody =>
      'Перевод выполняется на телефоне: текст песни не отправляется на сервер. Для первого перевода нужны модели Google ML Kit — десятки мегабайт. Загрузка использует текущее подключение, в том числе мобильный интернет. Отмена скроет результат, но начатая загрузка модели может завершиться в фоне.';

  @override
  String get translationDownload => 'Скачать и перевести';

  @override
  String get translationUnavailable =>
      'Перевод не выполнен. Проверьте доступ к загрузке моделей и попробуйте ещё раз.';

  @override
  String get translationUnsupported =>
      'Перевод на устройстве пока доступен только на Android.';

  @override
  String get translationUnknownLanguage =>
      'Не удалось определить поддерживаемый язык песни.';

  @override
  String get translationSameLanguage => 'Текст уже на выбранном языке.';

  @override
  String get translationTooLarge =>
      'Текст слишком длинный для перевода на устройстве.';

  @override
  String get translationRussian => 'На русский';

  @override
  String get translationEnglish => 'На английский';

  @override
  String get translationTarget => 'Язык перевода';

  @override
  String get retry => 'Повторить';

  @override
  String get home => 'Главная';

  @override
  String get search => 'Поиск';

  @override
  String get library => 'Медиатека';

  @override
  String get youtubeUnavailableTitle => 'YouTube сейчас недоступен';

  @override
  String get youtubeUnavailableBody =>
      'Не удалось получить аудиопоток. Проверьте сеть и маршрут VPN: YouTube может отклонять запросы даже с VPN.';

  @override
  String get checkAgain => 'Проверить снова';

  @override
  String get dismiss => 'Закрыть';

  @override
  String get goodNight => 'Доброй ночи';

  @override
  String get goodMorning => 'Доброе утро';

  @override
  String get goodAfternoon => 'Добрый день';

  @override
  String get goodEvening => 'Добрый вечер';

  @override
  String get themeSettings => 'Настройки оформления';

  @override
  String get onYourAir => 'Ваши треки';

  @override
  String recentSignals(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count последних сигнала',
      many: '$count последних сигналов',
      few: '$count последних сигнала',
      one: '$count последний сигнал',
      zero: 'Нет последних сигналов',
    );
    return '$_temp0';
  }

  @override
  String get collectionWaiting => 'Коллекция ждёт';

  @override
  String get saved => 'Сохранённые';

  @override
  String get collectionEmptyDetail =>
      'Здесь останется то, к чему хочется вернуться';

  @override
  String tracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треков',
      few: '$count трека',
      one: '$count трек',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchHint => 'Трек, артист или текст';

  @override
  String get mixes => 'Миксы';

  @override
  String get mixesDetail => 'Собраны под ваш вкус';

  @override
  String get mixSupermix => 'Супермикс';

  @override
  String get mixWeekly => 'Микс недели';

  @override
  String get mixThrowback => 'Ностальгия';

  @override
  String get mixEnergy => 'Энергия';

  @override
  String get mixNight => 'Ночной драйв';

  @override
  String get mixChill => 'Чилл';

  @override
  String get mixSupermixDetail => 'Ваш вкус в одном потоке';

  @override
  String get mixWeeklyDetail => 'Лучшее за неделю';

  @override
  String get mixThrowbackDetail => 'Хиты 2010-х';

  @override
  String get mixEnergyDetail => 'Для движения и зала';

  @override
  String get mixNightDetail => 'Фонк и ночные трассы';

  @override
  String get mixChillDetail => 'Лоу-фай и спокойствие';

  @override
  String get mixPlay => 'Слушать';

  @override
  String get mixNowPlaying => 'Играет';

  @override
  String get mixLoading => 'Подбираем треки…';

  @override
  String get mixFailed => 'Не удалось собрать микс. Попробуйте ещё раз.';

  @override
  String get mixRefresh => 'Собрать заново';

  @override
  String get mixTracksTooltip => 'Треки микса';

  @override
  String get searchUpper => 'ПОИСК';

  @override
  String get findFirstTrack => 'Найдите первый трек';

  @override
  String continuationAfter(String artist) {
    return 'В стиле $artist';
  }

  @override
  String get chooseTrackWaveDetail =>
      'Выберите трек — и соберём волну в его настроении.';

  @override
  String get continueWaveLabel => 'ПРОДОЛЖИМ / 01';

  @override
  String get yourWaveLabel => 'ВАША ВОЛНА / 01';

  @override
  String get continueWave => 'Продолжить волну';

  @override
  String get chooseTrack => 'Выбрать трек';

  @override
  String get firstTrace => 'Оставьте здесь первый след';

  @override
  String get favoriteWaveHint =>
      'Добавляйте любимые треки — и ваша волна станет точнее.';

  @override
  String get openSearch => 'Открыть поиск';

  @override
  String get findYourMusic => 'Поиск';

  @override
  String get importMusic => 'Импорт музыки';

  @override
  String get rememberedLyricsHint => 'Строчка из песни';

  @override
  String get trackArtistHint => 'Трек или артист';

  @override
  String get clear => 'Очистить';

  @override
  String get music => 'Музыка';

  @override
  String get byLyrics => 'По тексту';

  @override
  String get allSources => 'Все источники';

  @override
  String get lyricsSearchCaption =>
      'Ищем фразу в песне, а не только в названии.';

  @override
  String get searchingLyrics => 'Ищем знакомые строки…';

  @override
  String get searchingSources => 'Собираем музыку из источников…';

  @override
  String get connectionFailed => 'Не удалось связаться';

  @override
  String get noMatches => 'Пока без совпадений';

  @override
  String get lyricsUnavailable =>
      'Сервис поиска по тексту сейчас недоступен. Попробуйте позже или ищите по названию.';

  @override
  String get searchUnavailable =>
      'Не удалось выполнить поиск. Проверьте соединение и попробуйте ещё раз.';

  @override
  String get lyricsNoMatches =>
      'Попробуйте другую строчку. Не все тексты есть в индексе.';

  @override
  String get trackNoMatches =>
      'Уточните исполнителя или выберите другой источник. Часть сервисов может быть недоступна в вашей сети.';

  @override
  String get repeatSearch => 'Повторить поиск';

  @override
  String get lyricMatchesUpper => 'СОВПАДЕНИЯ ПО ТЕКСТУ';

  @override
  String get tracksUpper => 'ТРЕКИ';

  @override
  String playTrack(String title, String artist) {
    return 'Воспроизвести $title, $artist';
  }

  @override
  String get familiarLinesUpper => 'ЗНАКОМЫЕ СТРОКИ';

  @override
  String get bestMatchUpper => 'ЛУЧШЕЕ СОВПАДЕНИЕ';

  @override
  String get fullVersionOnPlayback =>
      'Полную версию подберём при воспроизведении.';

  @override
  String get forgotTitle => 'Что послушаем?';

  @override
  String get startAsYouRemember =>
      'Попробуйте написать имя артиста на слух или найти песню по строчке из неё.';

  @override
  String get foreignNameExample => 'Мартин роз';

  @override
  String get foreignNamesCaption => 'Иностранные имена — русскими буквами';

  @override
  String get rememberOnlyLine => 'Помню только строчку';

  @override
  String get findSongByWords => 'Найти песню по словам';

  @override
  String get yourArtistsUpper => 'ВАШИ АРТИСТЫ';

  @override
  String get language => 'Язык';

  @override
  String get languageCaption => 'Интерфейс меняется сразу после выбора';

  @override
  String get systemLanguage => 'Системный';

  @override
  String get russian => 'Русский';

  @override
  String get english => 'English';

  @override
  String get themesAndShaders => 'Темы и эффекты';

  @override
  String get themesSubtitle => 'Цвета, шрифты и фон';

  @override
  String get invalidThemeJson =>
      'Не удалось прочитать тему. Проверьте формат JSON и значения полей.';

  @override
  String get exportJson => 'Экспорт JSON';

  @override
  String get importJson => 'Импорт JSON';

  @override
  String get readyThemes => 'Готовые темы';

  @override
  String get gpuShaders => 'Эффекты фона';

  @override
  String get meshGradient => 'Плавный GPU-градиент по цветам трека';

  @override
  String get vinylNoise => 'Аналоговое виниловое зерно (Noise)';

  @override
  String get glassBlur => 'Размытие стекла (Backdrop Blur)';

  @override
  String get cornerRadius => 'Скругление элементов интерфейса';

  @override
  String get importThemeTitle => 'Импорт темы из JSON';

  @override
  String get pasteThemeJson => 'Вставьте конфигурационный JSON темы:';

  @override
  String get cancel => 'Отмена';

  @override
  String get apply => 'Применить';

  @override
  String get themeApplied => 'Тема успешно применена!';

  @override
  String get exportThemeTitle => 'Экспорт темы (JSON)';

  @override
  String get close => 'Закрыть';

  @override
  String get copyJson => 'Скопировать JSON';

  @override
  String get jsonCopied => 'JSON темы скопирован в буфер!';

  @override
  String get libraryUpper => 'МЕДИАТЕКА';

  @override
  String get localCollection => 'Локальная коллекция и плейлисты';

  @override
  String get importShort => 'Импорт';

  @override
  String get favorites => 'Избранное';

  @override
  String get playlists => 'Плейлисты';

  @override
  String get history => 'История';

  @override
  String get offline => 'Офлайн';

  @override
  String get favoritesEmpty =>
      'В избранном пока пусто.\nНажмите ❤️ на треке, чтобы добавить его сюда.';

  @override
  String get historyEmpty =>
      'История прослушиваний пуста.\nВключайте треки в поиске, чтобы они появились здесь!';

  @override
  String get noPlaylists => 'У вас пока нет плейлистов';

  @override
  String get importPlaylistHint =>
      'Импортируйте плейлист из Spotify или список треков!';

  @override
  String get importMusicAction => 'Импортировать музыку';

  @override
  String get playPlaylist => 'Слушать плейлист';

  @override
  String playlistStarted(String name, int count) {
    return 'Включен плейлист «$name» ($count треков)';
  }

  @override
  String get deletePlaylist => 'Удалить плейлист';

  @override
  String get playAll => 'Слушать всё';

  @override
  String get shuffle => 'Перемешать';

  @override
  String get localAudioCache => 'Локальный аудио-кэш';

  @override
  String get cacheDescription =>
      'Прослушанные треки автоматически сохраняются в локальное хранилище для мгновенного повторного воспроизведения без интернета.';

  @override
  String deviceUsage(String size) {
    return 'Занято на устройстве: $size';
  }

  @override
  String get clearCache => 'Очистить весь кэш';

  @override
  String savedTracksUpper(int count) {
    return 'СОХРАНЁННЫЕ ТРЕКИ ($count):';
  }

  @override
  String get cacheFeaturesUpper => 'СВОЙСТВА КЭША:';

  @override
  String get offlineFirst => 'Полный Offline-First';

  @override
  String get offlineFirstDescription =>
      'При повторном запуске аудио проигрывается напрямую из файловой системы устройства.';

  @override
  String get maximumBitrate => 'Максимальный битрейт';

  @override
  String get maximumBitrateDescription =>
      'Кэшируются чистые аудиопотоки Opus/M4A 160–256 kbps без перекодирования.';

  @override
  String get trafficAndBattery => 'Экономия трафика и батареи';

  @override
  String get trafficAndBatteryDescription =>
      'Отсутствие повторных сетевых запросов продлевает время работы смартфона.';

  @override
  String get cacheEmpty => 'Кэш пока пуст';

  @override
  String get cachedTracksAppear =>
      'Скачанные треки появятся здесь автоматически';

  @override
  String get removeFromCache => 'Удалить из кэша';

  @override
  String get removeCachedTrackTitle => 'Удалить трек из кэша?';

  @override
  String removeCachedTrackBody(String title) {
    return '«$title» будет удалён с устройства.';
  }

  @override
  String get delete => 'Удалить';

  @override
  String get trackRemovedFromCache => 'Трек удалён из кэша';

  @override
  String get clearCacheTitle => 'Очистить кэш?';

  @override
  String get clearCacheBody =>
      'Все сохранённые аудиофайлы будут удалены с устройства. Избранное и история останутся без изменений.';

  @override
  String get cacheCleared => 'Локальный кэш очищен';

  @override
  String get back => 'Назад';

  @override
  String get playlistActions => 'Действия с плейлистом';

  @override
  String get playlistUpper => 'ПЛЕЙЛИСТ';

  @override
  String get playlistEmpty => 'В этом плейлисте пока нет треков';

  @override
  String get pasteTrackList => 'Вставьте список треков';

  @override
  String get pasteImportLink => 'Вставьте ссылку для импорта';

  @override
  String get tracksNotFound => 'Не удалось найти треки по указанной ссылке.';

  @override
  String get importError =>
      'Ошибка импорта: проверьте ссылку и интернет-соединение.';

  @override
  String importedPlaylistStarted(int count) {
    return 'Включен импортированный плейлист ($count треков)';
  }

  @override
  String importedPlaylistName(String platform) {
    return 'Импорт ($platform)';
  }

  @override
  String playlistSaved(String name) {
    return 'Плейлист «$name» сохранен в медиатеку!';
  }

  @override
  String get spotifyImportSubtitle => 'Spotify • Плейлисты, альбомы и треки';

  @override
  String get artistTrackOrCsv => 'Артист — Трек или CSV из Exportify';

  @override
  String get pastePlaylistOrTrackLink => 'Вставьте ссылку на плейлист или трек';

  @override
  String get pasteFromClipboard => 'Вставить из буфера';

  @override
  String get link => 'Ссылка';

  @override
  String get trackList => 'Список треков';

  @override
  String get playlistName => 'Название плейлиста';

  @override
  String get startImport => 'Начать импорт';

  @override
  String importedCollectionMeta(String author, int count) {
    return '$author • $count треков';
  }

  @override
  String get importedFromSpotify => 'Импортировано из Spotify';

  @override
  String get importedFromDeezer => 'Импортировано с Deezer';

  @override
  String get importIntro =>
      'Заберите плейлисты с собой. По ссылке Spotify, списком треков или файлом из Exportify.';

  @override
  String get importTextTab => 'Текст';

  @override
  String get importFileTab => 'CSV / TXT';

  @override
  String get importChooseFile => 'Выбрать файл';

  @override
  String get importFileHint =>
      'Выберите CSV из Exportify или TXT со списком треков. Кодировка UTF-8, до 10 МБ и 10 000 треков.';

  @override
  String get importFileAndroidOnly =>
      'Выбор файла доступен на Android. Здесь можно вставить содержимое CSV или список треков.';

  @override
  String get importTextHint =>
      'По одному «Артист — Трек» на строку. Можно вставить CSV целиком, вместе с заголовками.';

  @override
  String get importPreview => 'Посмотреть треки';

  @override
  String get importedFromCsv => 'Импортировано из CSV';

  @override
  String get importedFromText => 'Импортировано из списка треков';

  @override
  String importMoreTracks(int count) {
    return 'И ещё $count';
  }

  @override
  String get importMetadataHint =>
      'Плейлист сохранится на устройстве. Аудио подберём при воспроизведении — импорт не скачивает песни.';

  @override
  String get importAnother => 'Импортировать другое';

  @override
  String get importReading => 'Читаем плейлист…';

  @override
  String get importSaving => 'Сохраняем в медиатеку…';

  @override
  String get importNameRequired => 'Введите название плейлиста.';

  @override
  String get importNameExists =>
      'Плейлист с таким именем уже есть. Выберите другое имя, чтобы сохранить оба.';

  @override
  String get importSaveFailed =>
      'Не удалось сохранить плейлист. Предпросмотр остался — попробуйте ещё раз.';

  @override
  String get importFileTooLarge =>
      'Файл больше 10 МБ. Разделите плейлист на несколько файлов.';

  @override
  String get importFileUnsupported => 'Выберите файл .csv или .txt.';

  @override
  String get importFileEncoding =>
      'Не удалось прочитать кодировку. Сохраните файл в UTF-8 и попробуйте ещё раз.';

  @override
  String get importCsvInvalid =>
      'CSV повреждён или обрезан. Экспортируйте его заново, не меняя столбцы и кавычки.';

  @override
  String get importCsvMissingColumns =>
      'В CSV нужны столбцы Track Name и Artist Name(s) либо Title и Artist. Выберите исходный файл Exportify.';

  @override
  String get importFileEmpty =>
      'Треки не найдены. Выберите непустой экспорт или вставьте список «Артист — Трек».';

  @override
  String get importTooManyTracks =>
      'За один раз можно импортировать до 10 000 треков. Разделите плейлист — пока ничего не сохранено.';

  @override
  String get importFileReadFailed =>
      'Не удалось открыть файл. Проверьте, что он доступен на устройстве, и выберите его ещё раз.';

  @override
  String get importSpotifyBlocked =>
      'Spotify не отдал плейлист в вашем регионе. Экспортируйте его через Exportify и выберите CSV-файл.';

  @override
  String get listen => 'Слушать';

  @override
  String get addToPlaylists => 'В плейлисты';

  @override
  String trackSemantics(String title, String artist) {
    return 'Трек $title, $artist';
  }

  @override
  String get trackActions => 'Действия с треком';

  @override
  String get updatesTitle => 'Обновления';

  @override
  String get accountTitle => 'Аккаунт';

  @override
  String get waveLoading => 'Подбираем похожие треки…';

  @override
  String get sleepTimer => 'Таймер сна';

  @override
  String sleepMinutes(String value) {
    return '$value';
  }

  @override
  String get sleepUntilTrackEnd => 'До конца трека';

  @override
  String get sleepCancel => 'Выключить';

  @override
  String get dislike => 'Не нравится';

  @override
  String get dislikeRemove => 'Убрать из скрытых';

  @override
  String dislikeSaved(String artist) {
    return 'Скрыто: $artist';
  }

  @override
  String get exportPlaylist => 'Экспорт CSV';

  @override
  String get playlistExported => 'Плейлист выгружен';

  @override
  String get exportFailed => 'Не удалось выгрузить';

  @override
  String get downloadAll => 'Скачать всё';

  @override
  String get statsTitle => 'Статистика';

  @override
  String get statsPlays => 'Прослушиваний';

  @override
  String get statsFavorites => 'Избранное';

  @override
  String get statsPlaylists => 'Плейлисты';

  @override
  String get statsTopArtists => 'Топ артистов';

  @override
  String get statsTopTracks => 'Топ треков';

  @override
  String resumeTitle(String device) {
    return 'Продолжить на $device';
  }

  @override
  String get alwaysOnTop => 'Держать окно поверх';

  @override
  String get randomPick => 'Случайная рекомендация';

  @override
  String get accountCaption => 'Синхронизация библиотеки между устройствами';

  @override
  String get nickname => 'Ник';

  @override
  String get nicknameHint => '3–20 символов: буквы, цифры, . _ -';

  @override
  String get password => 'Пароль';

  @override
  String get passwordMinHint => 'Минимум 6 символов';

  @override
  String get signIn => 'Войти';

  @override
  String get signUp => 'Создать аккаунт';

  @override
  String get haveAccountToggle => 'Уже есть аккаунт? Войти';

  @override
  String get noAccountToggle => 'Нет аккаунта? Создать';

  @override
  String get signOut => 'Выйти';

  @override
  String get syncNow => 'Синхронизировать';

  @override
  String get syncing => 'Синхронизация…';

  @override
  String syncedAt(String time) {
    return 'Синхронизировано: $time';
  }

  @override
  String get neverSynced => 'Ещё не синхронизировалось';

  @override
  String get errorNicknameTaken => 'Такой ник уже занят';

  @override
  String get errorNicknameInvalid => 'Ник: 3–20 символов, буквы/цифры/._-';

  @override
  String get errorInvalidCredentials => 'Неверный ник или пароль';

  @override
  String get errorWeakPassword => 'Пароль слишком короткий';

  @override
  String get errorNetwork => 'Нет соединения';

  @override
  String get errorServer => 'Ошибка сервера, попробуйте позже';

  @override
  String currentVersion(String version) {
    return 'Версия $version';
  }

  @override
  String get checkForUpdates => 'Проверить обновления';

  @override
  String get checkingForUpdates => 'Проверяем…';

  @override
  String get upToDate => 'Установлена последняя версия';

  @override
  String updateAvailable(String version) {
    return 'Доступна версия $version';
  }

  @override
  String get downloadingUpdate => 'Скачивание обновления…';

  @override
  String get installUpdate => 'Установить';

  @override
  String get updateCheckFailed =>
      'Не удалось проверить обновления. Проверьте интернет.';

  @override
  String get installPermissionNeeded =>
      'Разрешите Hook установку приложений и нажмите «Установить» снова.';

  @override
  String updateSize(String size) {
    return '$size МБ';
  }

  @override
  String get download => 'Скачать';

  @override
  String get downloading => 'Скачивание…';

  @override
  String get downloaded => 'Скачано';

  @override
  String get downloadFailed => 'Не удалось скачать';

  @override
  String get removeDownload => 'Удалить загрузку';

  @override
  String get downloadSavedOffline => 'Сохранено офлайн';

  @override
  String get startWaveFromTrack => 'Запустить волну по треку';

  @override
  String get addToQueue => 'Добавить в очередь';

  @override
  String addedToQueue(String title) {
    return 'Добавлено в очередь: $title';
  }

  @override
  String get removeFavorite => 'Убрать из избранного';

  @override
  String get addFavorite => 'Добавить в избранное';

  @override
  String get addToPlaylist => 'Добавить в плейлист';

  @override
  String get goToArtist => 'Перейти к исполнителю';

  @override
  String get myPlaylist => 'Мой плейлист';

  @override
  String get newPlaylist => 'Новый плейлист';

  @override
  String get name => 'Название';

  @override
  String get create => 'Создать';

  @override
  String get loading => 'Загрузка…';

  @override
  String get pause => 'Пауза';

  @override
  String get play => 'Играть';

  @override
  String get next => 'Следующий';

  @override
  String get speedAndPitch => 'Скорость и тональность';

  @override
  String speedValue(String value) {
    return 'Скорость: ${value}x';
  }

  @override
  String pitchValue(String value) {
    return 'Высота тона: ${value}x';
  }

  @override
  String get reset => 'Сброс';

  @override
  String get moreActions => 'Дополнительные действия';

  @override
  String get playbackQueue => 'Очередь воспроизведения';

  @override
  String get queueEmpty => 'Очередь пуста';

  @override
  String get selectingSource => 'Подбор источника';

  @override
  String get collapsePlayer => 'Свернуть плеер';

  @override
  String get nowPlayingUpper => 'СЕЙЧАС ИГРАЕТ';

  @override
  String get queue => 'Очередь';

  @override
  String get startWave => 'Запустить волну';

  @override
  String get cover => 'Обложка';

  @override
  String get karaokeLyrics => 'Текст караоке';

  @override
  String get findMusicStart => 'Найдите музыку и начните воспроизведение';

  @override
  String get playbackNotStarted => 'Воспроизведение ещё не началось';

  @override
  String get openSearchFirstTrack => 'Откройте поиск, чтобы найти первый трек';

  @override
  String get sourceSoundCloud => 'SoundCloud';

  @override
  String get sourceDevice => 'На устройстве';

  @override
  String get sourceCatalog => 'Каталог';

  @override
  String get sourceYouTube => 'YouTube';

  @override
  String get sourceAudius => 'Audius';

  @override
  String get sourceServer => 'Сервер';

  @override
  String get onboardingWelcomeTitle => 'Добро пожаловать в Hook';

  @override
  String get onboardingWelcomeCaption =>
      'Музыка, тексты и свой визуальный стиль. Выберите язык, чтобы начать — его можно поменять в настройках.';

  @override
  String get onboardingSkip => 'Пропустить';

  @override
  String get onboardingNext => 'Далее';

  @override
  String get onboardingStart => 'Начать';

  @override
  String get onboardingMicrogTitle => 'MicroG и аккаунт Google';

  @override
  String get onboardingMicrogBody =>
      'MicroG воссоздаёт сервисы Google на кастомных прошивках Android, где их нет. Hook использует эти сервисы только для одной необязательной функции — подключения аккаунта YouTube ради импорта плейлистов. Воспроизведению музыки MicroG и любые сервисы Google не нужны.';

  @override
  String get onboardingMicrogNote =>
      'Воспроизведение не зависит от MicroG. Подключение аккаунта — необязательный шаг.';

  @override
  String get onboardingMicrogDownload => 'Скачать MicroG';

  @override
  String get onboardingMicrogStatusChecking => 'Проверяем сервисы Google…';

  @override
  String onboardingMicrogStatusOk(String version) {
    return 'Сервисы Google есть на устройстве ($version). Импорт аккаунта заработает сразу.';
  }

  @override
  String onboardingMicrogStatusReVanced(String version) {
    return 'Обнаружен ReVanced GmsCore ($version). Официальный SDK входа Google с ним несовместим, поэтому подключение аккаунта может не заработать. На воспроизведение это не влияет.';
  }

  @override
  String get onboardingMicrogStatusMissing =>
      'Сервисы Google не найдены. Чтобы импортировать плейлисты из аккаунта YouTube, сначала установите MicroG — либо пропустите и пользуйтесь Hook без аккаунта.';

  @override
  String lyricsView(String mode) {
    return 'Вид текста · $mode';
  }

  @override
  String get lyricsReadingRhythm => 'Ваш ритм чтения';

  @override
  String get lyricsModeSubtitle => 'Три способа быть ближе к песне.';

  @override
  String get lyricsModeLines => 'Строки';

  @override
  String get lyricsModeKaraoke => 'Караоке';

  @override
  String get lyricsModeFocus => 'Фокус';

  @override
  String get lyricsModeLinesDescription =>
      'Спокойный текст, подсветка текущей строки';

  @override
  String get lyricsModeKaraokeDescription =>
      'Плавная подсветка слов в ритме вокала';

  @override
  String get lyricsModeFocusDescription =>
      'Одна крупная строка. Ничего лишнего';

  @override
  String get lyricsModeSaveFailed => 'Не удалось сохранить вид текста.';

  @override
  String get lyricsModeFootnote =>
      'Выбор сохранится для следующих песен. Точность караоке зависит от данных: без пословных меток подсветка слов приблизительная, без временных меток текст остаётся неподвижным.';

  @override
  String get lyricsNotFound => 'Текст песни не найден';

  @override
  String get karaokeUnavailable => 'Текст караоке отсутствует для этого трека';

  @override
  String get unsyncedLyrics => 'Текст без синхронизации';

  @override
  String get wordSyncUpper => 'ПОСЛОВНАЯ СИНХРОНИЗАЦИЯ';

  @override
  String get lineSyncUpper => 'ПОСТРОЧНАЯ СИНХРОНИЗАЦИЯ';

  @override
  String get adjustLyricsSync => 'Настроить синхронизацию текста';

  @override
  String get startsSoon => 'Скоро начнётся';

  @override
  String get musicContinues => 'Музыка продолжается';

  @override
  String get decreaseLyricsOffset => 'Уменьшить сдвиг на 0.1 с';

  @override
  String lyricsOffset(String value) {
    return 'Сдвиг: $value с';
  }

  @override
  String get increaseLyricsOffset => 'Увеличить сдвиг на 0.1 с';

  @override
  String get hideSetting => 'Скрыть настройку';

  @override
  String get fullscreenLyrics => 'На весь экран';

  @override
  String get exitFullscreenLyrics => 'Свернуть текст';

  @override
  String get lyricsOffsetSaveFailed => 'Не удалось сохранить сдвиг текста.';

  @override
  String get audioForbidden =>
      'Сервер аудио отклонил доступ (HTTP 403). Трек найден, но поток недоступен. VPN не гарантирует доступ к аудио.';

  @override
  String get fullVersionUnavailable =>
      'Полная версия не найдена в доступных источниках. Проверьте сеть или попробуйте позже.';

  @override
  String sourcePlaybackFailed(String source) {
    return 'Источник $source не смог воспроизвести трек. Проверьте сеть или попробуйте позже.';
  }

  @override
  String get recentQueriesUpper => 'Недавние запросы';

  @override
  String get clearHistory => 'Очистить';

  @override
  String get waveFromArtist => 'Волна от артиста';

  @override
  String get popularTracksUpper => 'ПОПУЛЯРНЫЕ ТРЕКИ';

  @override
  String artistTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count трека',
      many: '$count треков',
      few: '$count трека',
      one: '$count трек',
      zero: 'пока нет треков',
    );
    return '$_temp0';
  }

  @override
  String get volume => 'Громкость';

  @override
  String get systemVolume => 'Система';

  @override
  String get appVolume => 'Уровень Hook';

  @override
  String get mute => 'Без звука';

  @override
  String get unmute => 'Включить звук';

  @override
  String get volumeMixer => 'Звук и громкость';

  @override
  String get systemVolumeCaption =>
      'Общий уровень вывода Windows для всех приложений';

  @override
  String get appVolumeCaption => 'Только внутри Hook, поверх системного уровня';

  @override
  String get volumeKeysHint => 'Ctrl + ↑ ↓ — громкость · M — без звука';

  @override
  String get volumeUnavailable =>
      'Системная громкость недоступна на этом устройстве';

  @override
  String get cacheFolder => 'Папка хранения';

  @override
  String get copyPath => 'Скопировать путь';

  @override
  String get pathCopied => 'Путь скопирован в буфер обмена';

  @override
  String get previousTrack => 'Предыдущий трек';

  @override
  String get repeatPlayback => 'Повтор';

  @override
  String get openPlayer => 'Открыть плеер';

  @override
  String get statsWeek => 'Последние 7 дней';

  @override
  String get keyboardShortcuts => 'Горячие клавиши';

  @override
  String get shortcutsCaption => 'Работают везде, кроме полей ввода.';

  @override
  String get shortcutsSeek => 'Перемотка на 10 секунд';

  @override
  String get playPauseShortcut => 'Играть / пауза';

  @override
  String get ageRestrictedTrack =>
      'Трек с возрастным ограничением (18+). Серверу нужны куки YouTube от аккаунта, который вошёл в систему.';

  @override
  String get haptics => 'Вибрация';

  @override
  String get hapticsDescription => 'Короткий отклик при нажатии.';

  @override
  String get reduceMotion => 'Меньше анимации';

  @override
  String get reduceMotionDescription => 'Отключить переходы и движение фона.';

  @override
  String get backgroundPrefetch => 'Предзагрузка треков';

  @override
  String get backgroundPrefetchDescription =>
      'Быстрее запускать следующий трек. Расходует больше трафика.';

  @override
  String get playbackSettings => 'Воспроизведение';

  @override
  String get errorAccountSetup =>
      'Аккаунты не включены на сервере. В Supabase выключите Authentication → Sign In / Providers → Email → «Confirm email» и попробуйте снова.';

  @override
  String get errorRateLimited =>
      'Слишком много попыток. Подождите минуту и повторите.';

  @override
  String get syllableSyncUpper => 'ПОСЛОГОВАЯ СИНХРОНИЗАЦИЯ';

  @override
  String get returnToCurrentLine => 'К текущей строке';

  @override
  String get lyricsPaused => 'Пауза';

  @override
  String get lyricsCopyLine => 'Копировать строку';

  @override
  String get lyricsShareQuote => 'Поделиться цитатой';

  @override
  String get lyricsSyncToHere => 'Привязать строку к текущему моменту';

  @override
  String get lyricsSeekToLine => 'Перейти к строке';

  @override
  String get lyricsCopied => 'Строка скопирована';

  @override
  String get lyricsSyncedHere => 'Синхронизация выровнена по строке';

  @override
  String lyricsSongwriters(String names) {
    return 'Авторы: $names';
  }

  @override
  String get songPartIntro => 'Интро';

  @override
  String get songPartVerse => 'Куплет';

  @override
  String get songPartPreChorus => 'Предприпев';

  @override
  String get songPartChorus => 'Припев';

  @override
  String get songPartBridge => 'Бридж';

  @override
  String get songPartOutro => 'Аутро';

  @override
  String get songPartSolo => 'Соло';

  @override
  String get lyricsShareCard => 'Открытка с цитатой';

  @override
  String get lyricsImportFile => 'Загрузить .lrc / .ttml';

  @override
  String get lyricsImported => 'Текст песни загружен для этого трека';

  @override
  String get lyricsImportFailed => 'Не удалось прочитать текст из файла';

  @override
  String get lyricsIncludeMoreLines => 'Добавить строку';

  @override
  String get lyricsRemoveLastLine => 'Убрать строку';

  @override
  String get lyricsExportCard => 'Отправить открытку';

  @override
  String get homeWaveEmptyTitle => 'Не знаете, что послушать?';

  @override
  String get homeWaveEmptySubtitle =>
      'Включите случайный микс — мы сразу запустим трек и подберём отличную волну продолжения.';

  @override
  String get playbackGroupTitle => 'Воспроизведение';

  @override
  String get saveGroupTitle => 'Сохранить';

  @override
  String get moreGroupTitle => 'Ещё';

  @override
  String get playbackChannelDescription => 'Управление музыкой в шторке';

  @override
  String get waveContextPrefix => 'Волна';

  @override
  String get similarTracksPrefix => 'Похожие треки';

  @override
  String get errorAgeRestricted =>
      'Трек с возрастным ограничением (18+). Серверу нужны куки YouTube от аккаунта, который вошёл в систему.';

  @override
  String get errorForbidden =>
      'Сервер аудио отклонил доступ (HTTP 403). Трек найден, но поток недоступен. VPN не гарантирует доступ к аудио.';

  @override
  String get errorCatalogUnavailable =>
      'Полная версия не найдена в доступных источниках. Проверьте сеть или попробуйте позже.';

  @override
  String errorSourceUnavailable(String source) {
    return 'Источник $source не смог воспроизвести трек. Проверьте сеть или попробуйте позже.';
  }

  @override
  String get artistLatestSingle => 'Последний сингл';

  @override
  String get artistLatestRelease => 'Недавний альбом';

  @override
  String get artistShowAll => 'Показать все';

  @override
  String get artistShowLess => 'Свернуть';

  @override
  String get artistAlbums => 'Альбомы';

  @override
  String get artistSingles => 'Синглы и выпуски';

  @override
  String get artistSimilar => 'Похожие исполнители';

  @override
  String get artistAbout => 'Об исполнителе';

  @override
  String get artistMore => 'Ещё';

  @override
  String get artistLess => 'Свернуть';

  @override
  String get lyricsShowPerformers => 'Кто поёт';

  @override
  String get lyricsShowPerformersDescription =>
      'Имена исполнителей в дуэтах и фитах.';

  @override
  String get lyricsShowSections => 'Куплеты и припевы';

  @override
  String get lyricsShowSectionsDescription =>
      'Быстрый переход к нужной части песни.';

  @override
  String get lyricsAutoIntro => 'Синхронизация вступления';

  @override
  String get lyricsAutoIntroDescription =>
      'Сдвигать текст, если вступление длиннее.';

  @override
  String get settingsGroupAppearance => 'Внешний вид и язык';

  @override
  String get settingsGroupConnections => 'Подключения и источники';

  @override
  String get lyricsSource => 'Сервис текста';

  @override
  String get lyricsSourceSubtitle =>
      'Источник по умолчанию. Для конкретного трека можно переключить прямо в тексте.';

  @override
  String get lyricsSourceTrackHint =>
      'Переключи сервис, если слова спешат или отстают на этом треке';

  @override
  String get lyricsSourceAuto => 'Авто (лучший)';

  @override
  String get lyricsSourceAutoSubtitle => 'Выбирает самую точную синхронизацию';

  @override
  String get lyricsSourceSearching => 'Проверяю наличие…';

  @override
  String get lyricsSourceNotFound => 'Не найден для этого трека';

  @override
  String get lyricsSourceChangeButton => 'Сменить сервис';

  @override
  String downloadStarted(String title) {
    return 'Скачиваем «$title»…';
  }

  @override
  String downloadFinished(String title) {
    return 'Сохранено офлайн: $title';
  }

  @override
  String downloadFailedTitle(String title) {
    return 'Не удалось скачать: $title';
  }

  @override
  String get downloadRetry => 'Повторить';

  @override
  String get retryDownload => 'Повторить скачивание';

  @override
  String downloadsBatchDone(int done, int failed) {
    return 'Сохранено: $done, с ошибкой: $failed';
  }

  @override
  String get downloadsBatchCancelled => 'Загрузка отменена';

  @override
  String downloadsProgress(int done, int total) {
    return '$done из $total';
  }

  @override
  String mixUpdatedOn(String date) {
    return 'Обновлено $date';
  }

  @override
  String mixPlayingOf(int index, int total) {
    return 'Играет · $index из $total';
  }

  @override
  String mixPausedOf(int index, int total) {
    return 'Пауза · $index из $total';
  }

  @override
  String get mixSaveToPlaylists => 'Сохранить в плейлисты';

  @override
  String get mixSavedToPlaylists => 'Микс сохранён в плейлисты';

  @override
  String get mixSaved => 'Сохранено в плейлисты';

  @override
  String get mixSaveFailed => 'Не удалось сохранить микс';

  @override
  String get mixDownload => 'Скачать микс';

  @override
  String get mixRebuild => 'Пересобрать микс';

  @override
  String durationHoursMinutes(int h, int m) {
    return '$h ч $m мин';
  }

  @override
  String durationMinutes(int m) {
    return '$m мин';
  }

  @override
  String get continueListening => 'Продолжить слушать';

  @override
  String get homeYourArtists => 'Ваши артисты';

  @override
  String get getStartedTitle => 'С чего начать';

  @override
  String get getStartedSubtitle =>
      'Три быстрых способа наполнить Hook своей музыкой';

  @override
  String get getStartedSearch => 'Найдите первые треки';

  @override
  String get getStartedSearchDetail =>
      'По треку, артисту или даже строке из текста';

  @override
  String get getStartedImport => 'Перенесите свои плейлисты';

  @override
  String get getStartedImportDetail =>
      'Импорт из ссылок Spotify, списков и CSV';

  @override
  String get getStartedRandom => 'Включите случайную волну';

  @override
  String get getStartedRandomDetail => 'Один тап — трек и волна похожей музыки';

  @override
  String get genresTitle => 'Жанры';

  @override
  String get genrePop => 'Поп';

  @override
  String get genreRock => 'Рок';

  @override
  String get genreHipHop => 'Хип-хоп';

  @override
  String get genreElectronic => 'Электроника';

  @override
  String get genrePhonk => 'Фонк';

  @override
  String get genreRnb => 'R&B';

  @override
  String get genreJazz => 'Джаз';

  @override
  String get genreIndie => 'Инди';

  @override
  String get genreClassical => 'Классика';

  @override
  String get genreLofi => 'Лоу-фай';

  @override
  String get genreMetal => 'Метал';

  @override
  String get genreReggae => 'Регги';

  @override
  String get librarySearchHint => 'Поиск в медиатеке';

  @override
  String get sortBy => 'Сортировка';

  @override
  String get sortRecent => 'Сначала новые';

  @override
  String get sortTitle => 'По названию';

  @override
  String get sortArtist => 'По артисту';

  @override
  String get sortDuration => 'По длительности';

  @override
  String get sortSize => 'По числу треков';

  @override
  String selectedCount(int count) {
    return 'Выбрано: $count';
  }

  @override
  String get selectAll => 'Выбрать всё';

  @override
  String get clearSelection => 'Снять выделение';

  @override
  String get downloadSelected => 'Скачать выбранные';

  @override
  String get removeFromHistory => 'Убрать из истории';

  @override
  String get addedToPlaylist => 'Добавлено в плейлист';

  @override
  String get compactLists => 'Компактные списки';

  @override
  String get compactListsDescription => 'Больше треков на одном экране.';

  @override
  String get libraryNoMatches => 'Ничего не найдено';

  @override
  String get recommendationQuality => 'Качество рекомендаций';

  @override
  String get recommendationQualityOriginalsOnly => 'Только оригиналы';

  @override
  String get recommendationQualityOriginalsOnlyHint =>
      'Только подтверждённые официальные релизы. Непроверенные загрузки не предлагаются.';

  @override
  String get recommendationQualityPreferOriginals => 'Предпочитать оригиналы';

  @override
  String get recommendationQualityPreferOriginalsHint =>
      'Сначала официальные записи; сторонние копии — только если оригинала нет.';

  @override
  String get recommendationQualityAllVersions => 'Все версии';

  @override
  String get recommendationQualityAllVersionsHint =>
      'Также показывать ремиксы, каверы и другие версии.';

  @override
  String get reportReupload => 'Это перезалив';

  @override
  String get reuploadReportedNotice =>
      'Отмечено как перезалив. Эта запись больше не выбирается автоматически.';

  @override
  String get reuploadUndo => 'Отменить отметку';

  @override
  String get reuploadFindOriginal => 'Найти оригинал';

  @override
  String get reuploadSwitchOriginal => 'Перейти к оригиналу';

  @override
  String reuploadOriginalFound(String source) {
    return 'Найден оригинал: $source';
  }

  @override
  String get reuploadNoOriginal =>
      'Подтверждённый оригинал не найден. Запись просто будет исключена.';

  @override
  String get reuploadSwitched => 'Включён оригинал записи';

  @override
  String get reuploadFindingOriginal => 'Ищу оригинал…';
}
