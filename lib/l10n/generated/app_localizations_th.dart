// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Thai (`th`).
class AppLocalizationsTh extends AppLocalizations {
  AppLocalizationsTh([String locale = 'th']) : super(locale);

  @override
  String get quickPlaylist => 'เพลย์ลิสต์';

  @override
  String get trackShare => 'แชร์';

  @override
  String get saveMoment => 'บุ๊กมาร์ก';

  @override
  String get savedMoments => 'บุ๊กมาร์กของฉัน';

  @override
  String get trackAlbum => 'เปิดอัลบั้ม';

  @override
  String get trackVersions => 'เวอร์ชันอื่น';

  @override
  String get switchSource => 'เปลี่ยนแหล่งที่มา';

  @override
  String get trackDetails => 'รายละเอียดเพลง';

  @override
  String get hideSong => 'ไม่แนะนำเพลงนี้';

  @override
  String get restoreSong => 'แนะนำอีกครั้ง';

  @override
  String get reportSong => 'รายงานปัญหา';

  @override
  String get wrongSong => 'เพลงไม่ถูกต้อง';

  @override
  String get poorAudio => 'คุณภาพเสียงไม่ดี';

  @override
  String get cannotPlay => 'เล่นไม่ได้';

  @override
  String get shareFrom => 'เริ่มที่';

  @override
  String get audioProvider => 'แหล่งที่มา';

  @override
  String get audioFormat => 'รูปแบบ';

  @override
  String get audioBitrate => 'บิตเรต';

  @override
  String get trackDuration => 'ระยะเวลา';

  @override
  String get noOtherSource => 'ไม่พบเพลงที่ตรงกัน';

  @override
  String get audioControls => 'การตั้งค่าเสียง';

  @override
  String get recognizeMusic => 'ค้นหาเพลงจากเสียง';

  @override
  String get recognitionHint =>
      'แตะไมโครโฟน Hook จะฟัง 11 วินาที ส่งเฉพาะลายนิ้วมือเสียงให้ Shazam แล้วเล่นเพลงจากจุดที่ระบุได้';

  @override
  String get recognitionSilent =>
      'เสียงเบาเกินไป ตรวจสอบไมโครโฟนและขยับเข้าใกล้แหล่งเสียงเพลง';

  @override
  String get recognitionRecording => 'กำลังฟัง…';

  @override
  String get recognitionLooking => 'กำลังค้นหาเพลง…';

  @override
  String get recognitionMissing => 'ไม่พบเพลง ลองนำโทรศัพท์ไปใกล้แหล่งเสียง';

  @override
  String get recognitionMic => 'ไมโครโฟนไม่พร้อมใช้งาน ตรวจสอบสิทธิ์ใน Android';

  @override
  String get recognitionError =>
      'ค้นหาไม่สำเร็จ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';

  @override
  String get recognitionNoStream => 'พบเพลงแล้วแต่ไม่มีไฟล์เสียงที่ตรงกัน';

  @override
  String get recognitionSuccess => 'พบเพลงแล้ว';

  @override
  String get settingsLyrics => 'เนื้อเพลง';

  @override
  String get waveName => 'คลื่นของคุณ';

  @override
  String get appTitle => 'Hook';

  @override
  String get settings => 'การตั้งค่า';

  @override
  String get settingsCaption => 'การเปลี่ยนแปลงจะถูกบันทึกไว้บนอุปกรณ์นี้';

  @override
  String get playerSettings => 'เครื่องเล่น';

  @override
  String get lyricsAutoHide => 'ซ่อนปุ่มควบคุมขณะอ่านเนื้อเพลง';

  @override
  String get lyricsAutoHideDescription =>
      'หลังจากไม่มีการสัมผัส 10 วินาที แผงของเครื่องเล่นจะเลื่อนออกจากจอ ปัดเนื้อเพลงขึ้นหรือใช้ปุ่มกู้คืนเพื่อดึงกลับมา';

  @override
  String get showPlayerControls => 'แสดงปุ่มควบคุมเครื่องเล่น';

  @override
  String get equalizer => 'อีควอไลเซอร์';

  @override
  String get equalizerEnabled => 'การประมวลผลเสียง';

  @override
  String get equalizerPresets => 'โปรไฟล์เสียง';

  @override
  String get equalizerFlat => 'ดั้งเดิม';

  @override
  String get equalizerBass => 'เบสลึก';

  @override
  String get equalizerVocal => 'เสียงร้อง';

  @override
  String get equalizerRock => 'ร็อก';

  @override
  String get equalizerElectronic => 'อิเล็กทรอนิกส์';

  @override
  String get equalizerSoft => 'นุ่มนวล';

  @override
  String get equalizerCustom => 'กำหนดเอง';

  @override
  String get equalizerBands => 'แถบความถี่';

  @override
  String get equalizerBassBoost => 'เพิ่มเบส';

  @override
  String get equalizerBassUnsupported =>
      'ไม่รองรับการเพิ่มเบสเพิ่มเติม ใช้แถบความถี่ต่ำแทน';

  @override
  String get equalizerPreamp => 'พรีแอมป์';

  @override
  String get equalizerHeadroom => 'ระยะหัวอัตโนมัติ';

  @override
  String get equalizerHeadroomDescription =>
      'ลดระดับเสียงออกเมื่อเพิ่มความถี่ เพื่อเว้นที่ว่างให้เสียงพีค ไม่ใช่ลิมิเตอร์';

  @override
  String get equalizerWaiting =>
      'เปิดเพลงสักเพลงเพื่อเชื่อมอีควอไลเซอร์เข้ากับเซสชันเสียง';

  @override
  String get equalizerUnsupported =>
      'การประมวลผลเสียงตอนนี้ใช้ได้บน Android เท่านั้น';

  @override
  String get equalizerFailed =>
      'อุปกรณ์นี้เปิดเอฟเฟกต์เสียงไม่สำเร็จ แต่เพลงยังเล่นได้โดยไม่มีมัน';

  @override
  String get equalizerRetry => 'เชื่อมเอฟเฟกต์อีกครั้ง';

  @override
  String get equalizerLive => 'การเปลี่ยนแปลงมีผลทันทีและบันทึกไว้บนอุปกรณ์นี้';

  @override
  String get equalizerCompare => 'เปรียบเทียบ';

  @override
  String get equalizerCompareHint => 'กดค้างเพื่อฟังต้นฉบับ';

  @override
  String get equalizerSpeech => 'เสียงพูด';

  @override
  String get equalizerNight => 'กลางคืน';

  @override
  String get equalizerCurveHint =>
      'ลากจุดเพื่อปรับแถบความถี่ แตะสองครั้งเพื่อรีเซ็ตแถบ';

  @override
  String get equalizerOutput => 'เกนและส่วนเผื่อ';

  @override
  String equalizerReduction(String db) {
    return 'การลดระดับเสียง: $db';
  }

  @override
  String get equalizerDisabledHint =>
      'การประมวลผลปิดอยู่ — การตั้งค่าจะมีผลเมื่อเปิดใช้งาน';

  @override
  String get equalizerMyPresets => 'พรีเซ็ตของฉัน';

  @override
  String get equalizerSavePreset => 'บันทึกพรีเซ็ต';

  @override
  String get equalizerPresetName => 'ชื่อพรีเซ็ต';

  @override
  String get equalizerPresetNameDuplicate =>
      'มีพรีเซ็ตชื่อนี้อยู่แล้ว — การบันทึกจะแทนที่';

  @override
  String equalizerPresetLimit(int count) {
    return 'เก็บพรีเซ็ตได้สูงสุด $count รายการ';
  }

  @override
  String get equalizerRenamePreset => 'เปลี่ยนชื่อ';

  @override
  String equalizerDeletePresetQuestion(String name) {
    return 'ลบ “$name” หรือไม่?';
  }

  @override
  String get youtubeAccount => 'บัญชี YouTube';

  @override
  String get youtubeAccountReadOnly =>
      'เข้าถึงเพลย์ลิสต์แบบอ่านอย่างเดียว การล็อกอินไม่รับประกันว่าเสียงจะพร้อมใช้';

  @override
  String get youtubeAccountCompatibility => 'ความเข้ากันได้และความเป็นส่วนตัว';

  @override
  String get youtubeAccountSubtitle => 'เชื่อมบัญชีและนำเข้าเพลย์ลิสต์';

  @override
  String get youtubeAccountPrivacy =>
      'Hook ขอสิทธิ์เข้าถึง YouTube แบบอ่านอย่างเดียว กรอกรหัสผ่านในหน้าต่างระบบของ Google เท่านั้น ห้ามกรอกใน Hook โทเคนจะไม่ถูกส่งไปเซิร์ฟเวอร์ของ Hook และเก็บไว้ในหน่วยความจำเท่านั้น เชื่อมต่อใหม่หลังรีสตาร์ทแอป';

  @override
  String get youtubeAccountPlaybackNotice =>
      'การล็อกอินให้สิทธิ์เข้าถึงข้อมูลบัญชี ไม่ใช่สตรีมเสียง และไม่รับประกันการแก้ HTTP 403 การนำเข้าจะคงการบันทึกจาก YouTube ไว้โดยไม่แทนที่ด้วยแหล่งอื่น';

  @override
  String get youtubeAccountConnect => 'เชื่อมบัญชี';

  @override
  String get youtubeAccountDisconnect => 'ยกเลิกการเชื่อมต่อใน Hook';

  @override
  String get youtubeAccountDisconnected => 'ยังไม่ได้เชื่อมบัญชี';

  @override
  String get youtubeAccountDisconnectNotice =>
      'ยกเลิกการเชื่อมบัญชีนี้เฉพาะใน Hook? เพลย์ลิสต์ที่บันทึกไว้จะยังอยู่ บัญชี Google และ MicroG บนโทรศัพท์จะไม่ถูกออกจากระบบ';

  @override
  String get youtubeAccountSystem => 'Google API ของระบบ';

  @override
  String get youtubeAccountServicesMissing =>
      'ไม่มี Google API ของระบบที่เข้ากันได้ การติดตั้ง ReVanced GmsCore แยกต่างหากไม่สามารถแทนที่ได้สำหรับการล็อกอินของ Hook';

  @override
  String get youtubeAccountMicrogNotice =>
      'ตรวจพบการติดตั้ง ReVanced GmsCore แยกต่างหาก Hook ไม่ใช้บัญชีหรือโทเคนของ ReVanced MicroG ของระบบอาจให้ Google API ที่เข้ากันได้ แต่ไม่รับประกันความเข้ากันกับวิธีล็อกอินนี้';

  @override
  String get youtubeAccountRevancedFound =>
      'ติดตั้ง YouTube Music ReVanced แล้ว';

  @override
  String get youtubeAccountPlaylists => 'เพลย์ลิสต์ของบัญชี';

  @override
  String get youtubeAccountNoPlaylists =>
      'ไม่มีเพลย์ลิสต์ที่เข้าถึงได้ บางคอลเลกชันอัตโนมัติของ YouTube Music ไม่สามารถใช้ผ่าน YouTube Data API ได้';

  @override
  String get youtubeAccountMore => 'โหลดเพิ่ม';

  @override
  String get youtubeAccountPreview => 'เตรียมนำเข้า';

  @override
  String youtubeAccountProgress(int count) {
    return 'ได้รับเพลงแล้ว: $count';
  }

  @override
  String youtubeAccountUnavailableTracks(int count) {
    return 'ข้ามรายการที่ใช้ไม่ได้: $count รายการ จะไม่ถูกแทนที่ด้วยเพลงอื่น';
  }

  @override
  String get youtubeAccountSetup => 'ตั้งค่าการล็อกอิน';

  @override
  String get youtubeAccountSetupBody =>
      'นักพัฒนาต้องเปิดใช้ YouTube Data API v3 ใน Google Cloud, ลงทะเบียน OAuth ไคลเอนต์ Android สำหรับ com.hook.music และ SHA-1 การลงนามของบิลด์ที่ติดตั้ง และตั้งค่าหน้าขอความยินยอม เพิ่มผู้ใช้ที่อนุญาตในโหมดทดสอบ ดู docs/YOUTUBE_ACCOUNT_SETUP.md ห้ามเพิ่มรหัสผ่าน, ความลับไคลเอนต์ หรือโทเคนจากแอปอื่นเด็ดขาด';

  @override
  String get youtubeAccountConfigError =>
      'ยังไม่ได้ตั้งค่าการล็อกอินสำหรับบิลด์นี้ ตรวจสอบ OAuth ไคลเอนต์ Android, ชื่อแพ็กเกจ, SHA-1 และผู้ใช้ทดสอบที่อนุญาตใน Google Cloud';

  @override
  String get youtubeAccountPermissionError =>
      'ไม่ได้รับสิทธิ์อ่านข้อมูล YouTube';

  @override
  String get youtubeAccountExpired => 'เซสชันหมดอายุ เชื่อมบัญชีใหม่อีกครั้ง';

  @override
  String get youtubeAccountNoChannel =>
      'บัญชีที่เลือกไม่มีช่อง YouTube ที่เข้าถึงได้';

  @override
  String get youtubeAccountQuota =>
      'โควตา YouTube API เกินขีดจำกัด ลองอีกครั้งภายหลัง';

  @override
  String get youtubeAccountFailed =>
      'ดึงข้อมูล YouTube ไม่สำเร็จ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';

  @override
  String get youtubeAccountUnsupported =>
      'การเชื่อมบัญชีต้องการ Android ที่มี Google API ของระบบที่เข้ากันได้';

  @override
  String get importedFromYouTube => 'นำเข้าจากบัญชี YouTube';

  @override
  String get translateLyrics => 'แปลเนื้อเพลง';

  @override
  String get hideTranslation => 'ซ่อนคำแปล';

  @override
  String get cancelTranslation => 'ยกเลิกการแปล';

  @override
  String get translationLoading => 'กำลังเตรียมคำแปล…';

  @override
  String get translationAttribution => 'แปลโดยอัตโนมัติด้วย Google Translate';

  @override
  String get translationNotice =>
      'คำแปลอาจไม่สื่อความหมายของเพลงได้ตรง เน้นคำแบบคาราโอเกะใช้ได้กับต้นฉบับเท่านั้น';

  @override
  String get translationModelTitle => 'ดาวน์โหลดโมเดลภาษา?';

  @override
  String get translationModelBody =>
      'การแปลทำงานบนโทรศัพท์ของคุณ: เนื้อเพลงไม่ถูกส่งไปเซิร์ฟเวอร์ การแปลครั้งแรกต้องใช้โมเดล Google ML Kit ซึ่งกินพื้นที่สิบกว่าเมกะไบต์ การดาวน์โหลดใช้การเชื่อมต่อปัจจุบันรวมถึงเน็ตมือถือ ยกเลิกจะซ่อนผลลัพธ์ แต่การดาวน์โหลดที่เริ่มแล้วอาจเสร็จในเบื้องหลัง';

  @override
  String get translationDownload => 'ดาวน์โหลดและแปล';

  @override
  String get translationUnavailable =>
      'แปลไม่สำเร็จ ตรวจสอบการเข้าถึงการดาวน์โหลดโมเดลแล้วลองอีกครั้ง';

  @override
  String get translationUnsupported =>
      'การแปลบนอุปกรณ์ตอนนี้ใช้ได้บน Android เท่านั้น';

  @override
  String get translationUnknownLanguage => 'ระบุภาษาที่รองรับของเพลงนี้ไม่ได้';

  @override
  String get translationSameLanguage => 'เนื้อเพลงเป็นภาษาที่เลือกอยู่แล้ว';

  @override
  String get translationTooLarge => 'เนื้อเพลงนี้ยาวเกินกว่าจะแปลบนอุปกรณ์';

  @override
  String get translationRussian => 'เป็นภาษารัสเซีย';

  @override
  String get translationEnglish => 'เป็นภาษาอังกฤษ';

  @override
  String get translationTarget => 'ภาษาคำแปล';

  @override
  String get retry => 'ลองอีกครั้ง';

  @override
  String get home => 'หน้าแรก';

  @override
  String get search => 'ค้นหา';

  @override
  String get library => 'คลัง';

  @override
  String get youtubeUnavailableTitle => 'YouTube ไม่พร้อมใช้งานในขณะนี้';

  @override
  String get youtubeUnavailableBody =>
      'ไม่ได้รับสตรีมเสียง ตรวจสอบเครือข่ายและเส้นทาง VPN ของคุณ: YouTube อาจปฏิเสธคำขอแม้มี VPN';

  @override
  String get checkAgain => 'ตรวจสอบอีกครั้ง';

  @override
  String get dismiss => 'ปิด';

  @override
  String get goodNight => 'ราตรีสวัสดิ์';

  @override
  String get goodMorning => 'อรุณสวัสดิ์';

  @override
  String get goodAfternoon => 'สวัสดียามบ่าย';

  @override
  String get goodEvening => 'สวัสดียามเย็น';

  @override
  String get themeSettings => 'ตั้งค่าหน้าตา';

  @override
  String get onYourAir => 'บนคลื่นของคุณ';

  @override
  String recentSignals(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'สัญญาณล่าสุด $count รายการ',
    );
    return '$_temp0';
  }

  @override
  String get collectionWaiting => 'คอลเลกชันของคุณกำลังรออยู่';

  @override
  String get saved => 'บันทึกแล้ว';

  @override
  String get collectionEmptyDetail => 'เพลงที่อยากกลับมาฟังจะอยู่ที่นี่';

  @override
  String tracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count เพลง',
    );
    return '$_temp0';
  }

  @override
  String get homeSearchHint => 'เพลง ศิลปิน หรือเนื้อร้อง';

  @override
  String get mixes => 'มิกซ์';

  @override
  String get mixesDetail => 'จัดตามรสนิยมของคุณ';

  @override
  String get mixSupermix => 'ซูเปอร์มิกซ์';

  @override
  String get mixWeekly => 'มิกซ์ประจำสัปดาห์';

  @override
  String get mixThrowback => 'ย้อนวันวาน';

  @override
  String get mixEnergy => 'พลังงาน';

  @override
  String get mixNight => 'ไนท์ไดรฟ์';

  @override
  String get mixChill => 'ชิล';

  @override
  String get mixSupermixDetail => 'รสนิยมของคุณในสตรีมเดียว';

  @override
  String get mixWeeklyDetail => 'ที่สุดของสัปดาห์';

  @override
  String get mixThrowbackDetail => 'เพลงฮิตยุค 2010';

  @override
  String get mixEnergyDetail => 'สำหรับออกกำลังกายและยิม';

  @override
  String get mixNightDetail => 'ฟอนก์สำหรับถนนยามค่ำ';

  @override
  String get mixChillDetail => 'โลว์ไฟล์และความสงบ';

  @override
  String get mixPlay => 'เล่น';

  @override
  String get mixNowPlaying => 'กำลังเล่น';

  @override
  String get mixLoading => 'กำลังเลือกเพลง…';

  @override
  String get mixFailed => 'สร้างมิกซ์ไม่สำเร็จ ลองใหม่อีกครั้ง';

  @override
  String get mixRefresh => 'สร้างมิกซ์ใหม่';

  @override
  String get mixTracksTooltip => 'แทร็กในมิกซ์';

  @override
  String get searchUpper => 'ค้นหา';

  @override
  String get findFirstTrack => 'หาเพลงแรกของคุณ';

  @override
  String continuationAfter(String artist) {
    return 'เพลงเพิ่มเติมหลังจาก $artist';
  }

  @override
  String get chooseTrackWaveDetail =>
      'เลือกเพลงหนึ่งเพลง เราจะสร้างคลื่นตามอารมณ์ของมันให้';

  @override
  String get continueWaveLabel => 'ดำเนินต่อ / 01';

  @override
  String get yourWaveLabel => 'คลื่นของคุณ / 01';

  @override
  String get continueWave => 'ฟังคลื่นต่อ';

  @override
  String get chooseTrack => 'เลือกเพลง';

  @override
  String get firstTrace => 'ฝากรอยแรกของคุณไว้ที่นี่';

  @override
  String get favoriteWaveHint => 'บันทึกรายการโปรด คลื่นของคุณจะแม่นยำขึ้น';

  @override
  String get openSearch => 'เปิดหน้าค้นหา';

  @override
  String get findYourMusic => 'ค้นพบเสียงของคุณ';

  @override
  String get importMusic => 'นำเข้าเพลง';

  @override
  String get rememberedLyricsHint => 'คำที่คุณจำได้…';

  @override
  String get trackArtistHint => 'เพลงหรือศิลปิน — ภาษาใดก็ได้';

  @override
  String get clear => 'ล้าง';

  @override
  String get music => 'เพลง';

  @override
  String get byLyrics => 'จากเนื้อร้อง';

  @override
  String get allSources => 'ทุกแหล่ง';

  @override
  String get lyricsSearchCaption => 'ค้นหาวลีในเพลง ไม่ใช่แค่ชื่อเพลง';

  @override
  String get searchingLyrics => 'กำลังหาบทร้องที่คุ้นเคย…';

  @override
  String get searchingSources => 'กำลังค้นหาจากแหล่งเพลง…';

  @override
  String get connectionFailed => 'เชื่อมต่อไม่สำเร็จ';

  @override
  String get noMatches => 'ยังไม่มีผลที่ตรง';

  @override
  String get lyricsUnavailable =>
      'การค้นหาเนื้อเพลงไม่พร้อมใช้ตอนนี้ ลองภายหลังหรือค้นจากชื่อเพลง';

  @override
  String get searchUnavailable =>
      'ค้นหาไม่สำเร็จ ตรวจสอบการเชื่อมต่อแล้วลองอีกครั้ง';

  @override
  String get lyricsNoMatches => 'ลองบทอื่นดู ไม่ใช่ทุกเนื้อเพลงถูกจัดทำดัชนี';

  @override
  String get trackNoMatches =>
      'เพิ่มชื่อศิลปินหรือเลือกแหล่งอื่น บางบริการอาจใช้ไม่ได้บนเครือข่ายของคุณ';

  @override
  String get repeatSearch => 'ค้นหาอีกครั้ง';

  @override
  String get lyricMatchesUpper => 'ผลเนื้อร้องที่ตรง';

  @override
  String get tracksUpper => 'เพลง';

  @override
  String playTrack(String title, String artist) {
    return 'เล่น $title, $artist';
  }

  @override
  String get familiarLinesUpper => 'บทที่คุ้นเคย';

  @override
  String get bestMatchUpper => 'ผลที่ตรงที่สุด';

  @override
  String get fullVersionOnPlayback => 'เราจะหาเวอร์ชันเต็มเมื่อเริ่มเล่น';

  @override
  String get forgotTitle => 'ลืมชื่อเพลง\nแต่ไม่ลืมเมโลดี้';

  @override
  String get startAsYouRemember =>
      'ชื่อ ชื่อเพลง หรือบทร้องสักบรรทัด\nเริ่มจากอะไรก็ได้ที่จำได้';

  @override
  String get foreignNameExample => 'Martin Rose';

  @override
  String get foreignNamesCaption => 'ค้นหาชื่อตามที่มันออกเสียง';

  @override
  String get rememberOnlyLine => 'จำได้แค่บทร้องบรรทัดเดียว';

  @override
  String get findSongByWords => 'หาเพลงจากคำในเนื้อร้อง';

  @override
  String get yourArtistsUpper => 'ศิลปินของคุณ';

  @override
  String get language => 'ภาษา';

  @override
  String get languageCaption => 'อินเทอร์เฟซปรับตามที่คุณเลือกทันที';

  @override
  String get systemLanguage => 'ตามระบบ';

  @override
  String get russian => 'รัสเซีย';

  @override
  String get english => 'อังกฤษ';

  @override
  String get themesAndShaders => 'ธีมและเอฟเฟกต์';

  @override
  String get themesSubtitle => 'หน้าตา ภาษา และการเคลื่อนไหวของพื้นหลัง';

  @override
  String get invalidThemeJson =>
      'อ่านธีมไม่ได้ ตรวจสอบรูปแบบ JSON และค่าของฟิลด์';

  @override
  String get exportJson => 'ส่งออก JSON';

  @override
  String get importJson => 'นำเข้า JSON';

  @override
  String get readyThemes => 'ธีมสำเร็จรูป';

  @override
  String get gpuShaders => 'เอฟเฟกต์พื้นหลัง';

  @override
  String get meshGradient => 'เกรเดียนต์ GPU นุ่มนวลจากสีของเพลง';

  @override
  String get vinylNoise => 'เกรนแผ่นเสียงแอนะล็อก (Noise)';

  @override
  String get glassBlur => 'เบลอแบบกระจก (Backdrop Blur)';

  @override
  String get cornerRadius => 'รัศมีมุมโค้งของอินเทอร์เฟซ';

  @override
  String get importThemeTitle => 'นำเข้าธีมจาก JSON';

  @override
  String get pasteThemeJson => 'วางคอนฟิก JSON ของธีม:';

  @override
  String get cancel => 'ยกเลิก';

  @override
  String get apply => 'ใช้';

  @override
  String get themeApplied => 'ใช้ธีมสำเร็จ!';

  @override
  String get exportThemeTitle => 'ส่งออกธีม (JSON)';

  @override
  String get close => 'ปิด';

  @override
  String get copyJson => 'คัดลอก JSON';

  @override
  String get jsonCopied => 'คัดลอก JSON ธีมไปยังคลิปบอร์ดแล้ว!';

  @override
  String get libraryUpper => 'คลัง';

  @override
  String get localCollection => 'คอลเลกชันในเครื่องและเพลย์ลิสต์';

  @override
  String get importShort => 'นำเข้า';

  @override
  String get favorites => 'รายการโปรด';

  @override
  String get playlists => 'เพลย์ลิสต์';

  @override
  String get history => 'ประวัติ';

  @override
  String get offline => 'ออฟไลน์';

  @override
  String get favoritesEmpty =>
      'รายการโปรดของคุณยังว่างอยู่\nแตะหัวใจบนเพลงเพื่อเพิ่มเข้ามาที่นี่';

  @override
  String get historyEmpty =>
      'ประวัติการฟังของคุณยังว่างอยู่\nเล่นเพลงจากหน้าค้นหา แล้วมันจะมาปรากฏที่นี่';

  @override
  String get noPlaylists => 'คุณยังไม่มีเพลย์ลิสต์';

  @override
  String get importPlaylistHint =>
      'นำเข้าเพลย์ลิสต์ Spotify หรือวางรายชื่อเพลง';

  @override
  String get importMusicAction => 'นำเข้าเพลง';

  @override
  String get playPlaylist => 'เล่นเพลย์ลิสต์';

  @override
  String playlistStarted(String name, int count) {
    return 'กำลังเล่น «$name» ($count เพลง)';
  }

  @override
  String get deletePlaylist => 'ลบเพลย์ลิสต์';

  @override
  String get playAll => 'เล่นทั้งหมด';

  @override
  String get shuffle => 'สุ่มเพลง';

  @override
  String get localAudioCache => 'แคชเสียงในเครื่อง';

  @override
  String get cacheDescription =>
      'เพลงที่เล่นแล้วถูกเก็บไว้ในเครื่องเพื่อเปิดซ้ำได้ทันทีโดยไม่ต้องใช้เน็ต';

  @override
  String deviceUsage(String size) {
    return 'บนอุปกรณ์นี้: $size';
  }

  @override
  String get clearCache => 'ล้างแคชทั้งหมด';

  @override
  String savedTracksUpper(int count) {
    return 'เพลงที่บันทึกไว้ ($count):';
  }

  @override
  String get cacheFeaturesUpper => 'คุณสมบัติแคช:';

  @override
  String get offlineFirst => 'ออฟไลน์เป็นอันดับแรกเต็มรูปแบบ';

  @override
  String get offlineFirstDescription =>
      'เมื่อเปิดซ้ำ เสียงจะโหลดโดยตรงจากระบบไฟล์ของอุปกรณ์';

  @override
  String get maximumBitrate => 'บิตเรตสูงสุด';

  @override
  String get maximumBitrateDescription =>
      'สตรีม Opus/M4A สะอาดที่ 160–256 kbps ถูกเก็บโดยไม่แปลงรหัส';

  @override
  String get trafficAndBattery => 'ประหยัดเน็ตและแบตเตอรี่';

  @override
  String get trafficAndBatteryDescription =>
      'หลีกเลี่ยงคำขอเครือข่ายซ้ำ ๆ ช่วยให้โทรศัพท์ของคุณอยู่ได้นานขึ้น';

  @override
  String get cacheEmpty => 'แคชว่างเปล่า';

  @override
  String get cachedTracksAppear => 'เพลงที่ดาวน์โหลดจะปรากฏที่นี่โดยอัตโนมัติ';

  @override
  String get removeFromCache => 'ลบออกจากแคช';

  @override
  String get removeCachedTrackTitle => 'ลบเพลงออกจากแคช?';

  @override
  String removeCachedTrackBody(String title) {
    return '«$title» จะถูกลบออกจากอุปกรณ์นี้';
  }

  @override
  String get delete => 'ลบ';

  @override
  String get trackRemovedFromCache => 'ลบเพลงออกจากแคชแล้ว';

  @override
  String get clearCacheTitle => 'ล้างแคช?';

  @override
  String get clearCacheBody =>
      'ไฟล์เสียงที่บันทึกไว้ทั้งหมดจะถูกลบออกจากอุปกรณ์นี้ รายการโปรดและประวัติจะไม่เปลี่ยน';

  @override
  String get cacheCleared => 'ล้างแคชในเครื่องแล้ว';

  @override
  String get back => 'ย้อนกลับ';

  @override
  String get playlistActions => 'การกระทำกับเพลย์ลิสต์';

  @override
  String get playlistUpper => 'เพลย์ลิสต์';

  @override
  String get playlistEmpty => 'เพลย์ลิสต์นี้ยังไม่มีเพลง';

  @override
  String get pasteTrackList => 'วางรายชื่อเพลง';

  @override
  String get pasteImportLink => 'วางลิงก์เพื่อนำเข้า';

  @override
  String get tracksNotFound => 'ไม่พบเพลงจากลิงก์นั้น';

  @override
  String get importError => 'นำเข้าไม่สำเร็จ ตรวจสอบลิงก์และอินเทอร์เน็ตของคุณ';

  @override
  String importedPlaylistStarted(int count) {
    return 'กำลังเล่นเพลย์ลิสต์ที่นำเข้า ($count เพลง)';
  }

  @override
  String importedPlaylistName(String platform) {
    return 'นำเข้า ($platform)';
  }

  @override
  String playlistSaved(String name) {
    return 'บันทึกเพลย์ลิสต์ «$name» ไว้ในคลังของคุณแล้ว!';
  }

  @override
  String get spotifyImportSubtitle => 'Spotify • เพลย์ลิสต์ อัลบั้ม และเพลง';

  @override
  String get artistTrackOrCsv => 'ศิลปิน — เพลง หรือ CSV จาก Exportify';

  @override
  String get pastePlaylistOrTrackLink => 'วางลิงก์เพลย์ลิสต์หรือเพลง';

  @override
  String get pasteFromClipboard => 'วางจากคลิปบอร์ด';

  @override
  String get link => 'ลิงก์';

  @override
  String get trackList => 'รายชื่อเพลง';

  @override
  String get playlistName => 'ชื่อเพลย์ลิสต์';

  @override
  String get startImport => 'เริ่มนำเข้า';

  @override
  String importedCollectionMeta(String author, int count) {
    return '$author • $count เพลง';
  }

  @override
  String get importedFromSpotify => 'นำเข้าจาก Spotify';

  @override
  String get importedFromDeezer => 'นำเข้าจาก Deezer';

  @override
  String get importIntro =>
      'พาเพลย์ลิสต์ของคุณมาด้วย ใช้ลิงก์ Spotify, รายชื่อเพลง หรือไฟล์ Exportify';

  @override
  String get importTextTab => 'ข้อความ';

  @override
  String get importFileTab => 'CSV / TXT';

  @override
  String get importChooseFile => 'เลือกไฟล์';

  @override
  String get importFileHint =>
      'เลือก CSV ที่ส่งออกจาก Exportify หรือรายชื่อเพลงไฟล์ TXT UTF-8, ไม่เกิน 10 MB และ 10,000 เพลง';

  @override
  String get importFileAndroidOnly =>
      'การเลือกไฟล์ใช้ได้บน Android ที่นี่คุณวางเนื้อหา CSV หรือรายชื่อเพลงได้';

  @override
  String get importTextHint =>
      'หนึ่งบรรทัดต่อหนึ่งคู่ ศิลปิน — เพลง วาง CSV ทั้งไฟล์พร้อมหัวตารางก็ได้';

  @override
  String get importPreview => 'พรีวิวเพลง';

  @override
  String get importedFromCsv => 'นำเข้าจาก CSV';

  @override
  String get importedFromText => 'นำเข้าจากรายชื่อเพลง';

  @override
  String importMoreTracks(int count) {
    return 'และอีก $count เพลง';
  }

  @override
  String get importMetadataHint =>
      'เพลย์ลิสต์ถูกบันทึกบนอุปกรณ์นี้ เสียงจะถูกค้นหาตอนเล่นเพลง การนำเข้าไม่ได้ดาวน์โหลดเพลง';

  @override
  String get importAnother => 'นำเข้าอย่างอื่น';

  @override
  String get importReading => 'กำลังอ่านเพลย์ลิสต์ของคุณ…';

  @override
  String get importSaving => 'กำลังบันทึกลงคลัง…';

  @override
  String get importNameRequired => 'กรอกชื่อเพลย์ลิสต์';

  @override
  String get importNameExists =>
      'มีเพลย์ลิสต์ชื่อนี้อยู่แล้ว เลือกชื่ออื่นเพื่อเก็บทั้งสองไว้';

  @override
  String get importSaveFailed =>
      'บันทึกเพลย์ลิสต์ไม่สำเร็จ พรีวิวของคุณยังอยู่ — ลองอีกครั้ง';

  @override
  String get importFileTooLarge =>
      'ไฟล์นี้เกิน 10 MB แบ่งเพลย์ลิสต์เป็นไฟล์ส่งออกที่เล็กกว่า';

  @override
  String get importFileUnsupported => 'เลือกไฟล์ .csv หรือ .txt';

  @override
  String get importFileEncoding =>
      'อ่านการเข้ารหัสข้อความไม่ได้ บันทึกไฟล์เป็น UTF-8 แล้วลองอีกครั้ง';

  @override
  String get importCsvInvalid =>
      'CSV ไม่สมบูรณ์หรือเสียหาย ส่งออกใหม่โดยไม่แก้คอลัมน์หรือเครื่องหมายคำพูด';

  @override
  String get importCsvMissingColumns =>
      'CSV ต้องมีคอลัมน์ Track Name และ Artist Name(s) หรือ Title และ Artist ใช้ไฟล์ส่งออก Exportify ต้นฉบับ';

  @override
  String get importFileEmpty =>
      'ไม่พบเพลง เลือกไฟล์ส่งออกที่มีข้อมูล หรือวางรายการ ศิลปิน — เพลง';

  @override
  String get importTooManyTracks =>
      'การนำเข้าหนึ่งครั้งมีได้สูงสุด 10,000 เพลง แบ่งเพลย์ลิสต์นี้ ยังไม่มีอะไรถูกบันทึก';

  @override
  String get importFileReadFailed =>
      'เปิดไฟล์นี้ไม่ได้ ตรวจสอบว่ามีอยู่บนอุปกรณ์ของคุณแล้วเลือกใหม่';

  @override
  String get importSpotifyBlocked =>
      'Spotify ไม่ได้แชร์เพลย์ลิสต์นี้ในภูมิภาคของคุณ ส่งออกด้วย Exportify แล้วเลือกไฟล์ CSV แทน';

  @override
  String get listen => 'เล่น';

  @override
  String get addToPlaylists => 'เพิ่มในเพลย์ลิสต์';

  @override
  String trackSemantics(String title, String artist) {
    return 'เพลง $title, $artist';
  }

  @override
  String get trackActions => 'การกระทำกับเพลง';

  @override
  String get updatesTitle => 'อัปเดต';

  @override
  String get accountTitle => 'บัญชี';

  @override
  String get waveLoading => 'กำลังค้นหาเพลงที่คล้ายกัน…';

  @override
  String get sleepTimer => 'ตัวตั้งเวลานอน';

  @override
  String sleepMinutes(String value) {
    return '$value';
  }

  @override
  String get sleepUntilTrackEnd => 'จนจบเพลง';

  @override
  String get sleepCancel => 'ปิด';

  @override
  String get dislike => 'ไม่ชอบ';

  @override
  String get dislikeRemove => 'ลบจากรายการซ่อน';

  @override
  String dislikeSaved(String artist) {
    return 'ซ่อนแล้ว: $artist';
  }

  @override
  String get exportPlaylist => 'ส่งออก CSV';

  @override
  String get playlistExported => 'ส่งออกเพลย์ลิสต์แล้ว';

  @override
  String get exportFailed => 'ส่งออกไม่สำเร็จ';

  @override
  String get downloadAll => 'ดาวน์โหลดทั้งหมด';

  @override
  String get statsTitle => 'สถิติ';

  @override
  String get statsPlays => 'จำนวนเล่น';

  @override
  String get statsFavorites => 'รายการโปรด';

  @override
  String get statsPlaylists => 'เพลย์ลิสต์';

  @override
  String get statsTopArtists => 'ศิลปินยอดนิยม';

  @override
  String get statsTopTracks => 'เพลงยอดนิยม';

  @override
  String resumeTitle(String device) {
    return 'เล่นต่อบน $device';
  }

  @override
  String get alwaysOnTop => 'หน้าต่างค้างไว้ด้านบน';

  @override
  String get randomPick => 'สุ่มเพลงสำหรับคุณ';

  @override
  String get accountCaption => 'ซิงก์คลังเพลงของคุณระหว่างอุปกรณ์';

  @override
  String get nickname => 'ชื่อเล่น';

  @override
  String get nicknameHint => '3–20 ตัวอักษร: ตัวอักษร ตัวเลข . _ -';

  @override
  String get password => 'รหัสผ่าน';

  @override
  String get passwordMinHint => 'อย่างน้อย 6 ตัวอักษร';

  @override
  String get signIn => 'ลงชื่อเข้าใช้';

  @override
  String get signUp => 'สร้างบัญชี';

  @override
  String get haveAccountToggle => 'มีบัญชีอยู่แล้ว? ลงชื่อเข้าใช้';

  @override
  String get noAccountToggle => 'ยังไม่มีบัญชี? สร้างเลย';

  @override
  String get signOut => 'ลงชื่อออก';

  @override
  String get syncNow => 'ซิงก์ตอนนี้';

  @override
  String get syncing => 'กำลังซิงก์…';

  @override
  String syncedAt(String time) {
    return 'ซิงก์แล้ว: $time';
  }

  @override
  String get neverSynced => 'ยังไม่เคยซิงก์';

  @override
  String get errorNicknameTaken => 'ชื่อเล่นนี้ถูกใช้แล้ว';

  @override
  String get errorNicknameInvalid =>
      'ชื่อเล่น: 3–20 ตัวอักษร, ตัวอักษร/ตัวเลข/._-';

  @override
  String get errorInvalidCredentials => 'ชื่อเล่นหรือรหัสผ่านไม่ถูกต้อง';

  @override
  String get errorWeakPassword => 'รหัสผ่านสั้นเกินไป';

  @override
  String get errorNetwork => 'ไม่มีการเชื่อมต่อ';

  @override
  String get errorServer => 'ข้อผิดพลาดเซิร์ฟเวอร์ ลองอีกครั้งภายหลัง';

  @override
  String currentVersion(String version) {
    return 'เวอร์ชัน $version';
  }

  @override
  String get checkForUpdates => 'ตรวจสอบอัปเดต';

  @override
  String get checkingForUpdates => 'กำลังตรวจสอบ…';

  @override
  String get upToDate => 'คุณใช้เวอร์ชันล่าสุดแล้ว';

  @override
  String updateAvailable(String version) {
    return 'เวอร์ชัน $version พร้อมใช้งาน';
  }

  @override
  String get downloadingUpdate => 'กำลังดาวน์โหลดอัปเดต…';

  @override
  String get installUpdate => 'ติดตั้ง';

  @override
  String get updateCheckFailed => 'ตรวจสอบอัปเดตไม่สำเร็จ ตรวจสอบอินเทอร์เน็ต';

  @override
  String get installPermissionNeeded =>
      'อนุญาตให้ Hook ติดตั้งแอปแล้วแตะติดตั้งอีกครั้ง';

  @override
  String updateSize(String size) {
    return '$size MB';
  }

  @override
  String get download => 'ดาวน์โหลด';

  @override
  String get downloading => 'กำลังดาวน์โหลด…';

  @override
  String get downloaded => 'ดาวน์โหลดแล้ว';

  @override
  String get downloadFailed => 'ดาวน์โหลดไม่สำเร็จ';

  @override
  String get removeDownload => 'ลบการดาวน์โหลด';

  @override
  String get downloadSavedOffline => 'บันทึกออฟไลน์แล้ว';

  @override
  String get startWaveFromTrack => 'เริ่มคลื่นจากเพลงนี้';

  @override
  String get addToQueue => 'เพิ่มในคิว';

  @override
  String addedToQueue(String title) {
    return 'เพิ่มในคิวแล้ว: $title';
  }

  @override
  String get removeFavorite => 'เอาออกจากรายการโปรด';

  @override
  String get addFavorite => 'เพิ่มในรายการโปรด';

  @override
  String get addToPlaylist => 'เพิ่มในเพลย์ลิสต์';

  @override
  String get goToArtist => 'ไปที่ศิลปิน';

  @override
  String get myPlaylist => 'เพลย์ลิสต์ของฉัน';

  @override
  String get newPlaylist => 'เพลย์ลิสต์ใหม่';

  @override
  String get name => 'ชื่อ';

  @override
  String get create => 'สร้าง';

  @override
  String get loading => 'กำลังโหลด…';

  @override
  String get pause => 'พัก';

  @override
  String get play => 'เล่น';

  @override
  String get next => 'ถัดไป';

  @override
  String get speedAndPitch => 'ความเร็วและระดับเสียง';

  @override
  String speedValue(String value) {
    return 'ความเร็ว: ${value}x';
  }

  @override
  String pitchValue(String value) {
    return 'ระดับเสียง: ${value}x';
  }

  @override
  String get reset => 'รีเซ็ต';

  @override
  String get moreActions => 'การกระทำอื่น ๆ';

  @override
  String get playbackQueue => 'คิวการเล่น';

  @override
  String get queueEmpty => 'คิวว่างเปล่า';

  @override
  String get selectingSource => 'กำลังเลือกแหล่ง';

  @override
  String get collapsePlayer => 'ย่อเครื่องเล่น';

  @override
  String get nowPlayingUpper => 'กำลังเล่น';

  @override
  String get queue => 'คิว';

  @override
  String get startWave => 'เริ่มคลื่น';

  @override
  String get cover => 'ปก';

  @override
  String get karaokeLyrics => 'เนื้อร้องคาราโอเกะ';

  @override
  String get findMusicStart => 'หาเพลงแล้วเริ่มเล่น';

  @override
  String get playbackNotStarted => 'ยังไม่ได้เริ่มเล่น';

  @override
  String get openSearchFirstTrack => 'เปิดหน้าค้นหาเพื่อหาเพลงแรกของคุณ';

  @override
  String get sourceSoundCloud => 'SoundCloud';

  @override
  String get sourceDevice => 'ในเครื่อง';

  @override
  String get sourceCatalog => 'แคตตาล็อก';

  @override
  String get sourceYouTube => 'YouTube';

  @override
  String get sourceAudius => 'Audius';

  @override
  String get sourceServer => 'เซิร์ฟเวอร์';

  @override
  String get onboardingWelcomeTitle => 'ยินดีต้อนรับสู่ Hook';

  @override
  String get onboardingWelcomeCaption =>
      'เพลง เนื้อร้อง และสไตล์ภาพของคุณเอง เลือกภาษาเพื่อเริ่มต้น — เปลี่ยนได้ทีหลังในการตั้งค่า';

  @override
  String get onboardingSkip => 'ข้าม';

  @override
  String get onboardingNext => 'ต่อไป';

  @override
  String get onboardingStart => 'เริ่มฟัง';

  @override
  String get onboardingMicrogTitle => 'MicroG และบัญชี Google';

  @override
  String get onboardingMicrogBody =>
      'MicroG สร้างบริการ Google ขึ้นมาใหม่บน ROM Android ดัดแปลงที่ไม่มีมาแต่แรก Hook ใช้บริการเหล่านี้เพียงฟีเจอร์เสริมเดียว คือเชื่อมบัญชี YouTube เพื่อนำเข้าเพลย์ลิสต์ การฟังเพลงไม่เคยต้องใช้ MicroG หรือบริการ Google ใด ๆ';

  @override
  String get onboardingMicrogNote =>
      'การเล่นเพลงไม่ขึ้นกับ MicroG การเชื่อมบัญชีเป็นทางเลือก';

  @override
  String get onboardingMicrogDownload => 'ดาวน์โหลด MicroG';

  @override
  String get onboardingMicrogStatusChecking => 'กำลังตรวจสอบบริการ Google…';

  @override
  String onboardingMicrogStatusOk(String version) {
    return 'มีบริการ Google อยู่บนอุปกรณ์นี้ ($version) การนำเข้าบัญชีจะใช้ได้ทันที';
  }

  @override
  String onboardingMicrogStatusReVanced(String version) {
    return 'ตรวจพบ ReVanced GmsCore ($version) SDK ล็อกอินของ Google อย่างเป็นทางการไม่เข้ากันกับมัน การเชื่อมบัญชีจึงอาจใช้ไม่ได้ การเล่นเพลงไม่ได้รับผลกระทบ';
  }

  @override
  String get onboardingMicrogStatusMissing =>
      'ไม่พบบริการ Google หากต้องการนำเข้าเพลย์ลิสต์จากบัญชี YouTube ให้ติดตั้ง MicroG ก่อน — หรือข้ามส่วนนี้ไปและใช้ Hook โดยไม่มีบัญชี';

  @override
  String lyricsView(String mode) {
    return 'มุมมองเนื้อร้อง · $mode';
  }

  @override
  String get lyricsReadingRhythm => 'จังหวะการอ่านของคุณ';

  @override
  String get lyricsModeSubtitle => 'สามวิธีเข้าใกล้เพลง';

  @override
  String get lyricsModeLines => 'บรรทัด';

  @override
  String get lyricsModeKaraoke => 'คาราโอเกะ';

  @override
  String get lyricsModeFocus => 'โฟกัส';

  @override
  String get lyricsModeLinesDescription =>
      'เนื้อร้องเรียบ ๆ พร้อมไฮไลต์บรรทัดปัจจุบัน';

  @override
  String get lyricsModeKaraokeDescription =>
      'คำต่าง ๆ สว่างขึ้นพร้อมเสียงร้องอย่างนุ่มนวล';

  @override
  String get lyricsModeFocusDescription =>
      'บรรทัดใหญ่บรรทัดเดียว ไม่มีอย่างอื่น';

  @override
  String get lyricsModeSaveFailed => 'บันทึกมุมมองเนื้อร้องไม่สำเร็จ';

  @override
  String get lyricsModeFootnote =>
      'ตัวเลือกของคุณถูกบันทึกไว้สำหรับเพลงถัดไป ความแม่นของคาราโอเกะขึ้นกับข้อมูลต้นทาง: เน้นคำเป็นประมาณหากไม่มีเวลาต่อคำ และเนื้อร้องจะหยุดนิ่งหากไม่มีตราเวลา';

  @override
  String get lyricsNotFound => 'ไม่พบเนื้อร้อง';

  @override
  String get karaokeUnavailable => 'เนื้อร้องคาราโอเกะไม่มีสำหรับเพลงนี้';

  @override
  String get unsyncedLyrics => 'เนื้อร้องที่ยังไม่ซิงก์';

  @override
  String get wordSyncUpper => 'ซิงก์ทีละคำ';

  @override
  String get lineSyncUpper => 'ซิงก์ทีละบรรทัด';

  @override
  String get adjustLyricsSync => 'ปรับการซิงก์เนื้อร้อง';

  @override
  String get startsSoon => 'กำลังจะเริ่ม';

  @override
  String get musicContinues => 'เพลงเล่นต่อไป';

  @override
  String get decreaseLyricsOffset => 'ลดออฟเซ็ต 0.1 วินาที';

  @override
  String lyricsOffset(String value) {
    return 'ออฟเซ็ต: $value วินาที';
  }

  @override
  String get increaseLyricsOffset => 'เพิ่มออฟเซ็ต 0.1 วินาที';

  @override
  String get hideSetting => 'ซ่อนการตั้งค่า';

  @override
  String get fullscreenLyrics => 'เต็มจอ';

  @override
  String get exitFullscreenLyrics => 'ออกจากโหมดเต็มจอ';

  @override
  String get lyricsOffsetSaveFailed => 'บันทึกออฟเซ็ตเนื้อร้องไม่สำเร็จ';

  @override
  String get audioForbidden =>
      'เซิร์ฟเวอร์เสียงปฏิเสธการเข้าถึง (HTTP 403) เพลงถูกพบแต่สตรีมใช้ไม่ได้ VPN ไม่รับประกันการเข้าถึงเสียง';

  @override
  String get fullVersionUnavailable =>
      'ไม่พบเวอร์ชันเต็มจากแหล่งที่มี ตรวจสอบการเชื่อมต่อหรือลองภายหลัง';

  @override
  String sourcePlaybackFailed(String source) {
    return '$source เล่นเพลงนี้ไม่ได้ ตรวจสอบการเชื่อมต่อหรือลองภายหลัง';
  }

  @override
  String get recentQueriesUpper => 'การค้นหาล่าสุด';

  @override
  String get clearHistory => 'ล้าง';

  @override
  String get waveFromArtist => 'คลื่นจากศิลปิน';

  @override
  String get popularTracksUpper => 'เพลงยอดนิยม';

  @override
  String artistTracksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count เพลง',
      zero: 'ยังไม่มีเพลง',
    );
    return '$_temp0';
  }

  @override
  String get volume => 'ระดับเสียง';

  @override
  String get systemVolume => 'ระบบ';

  @override
  String get appVolume => 'ระดับ Hook';

  @override
  String get mute => 'ปิดเสียง';

  @override
  String get unmute => 'เปิดเสียง';

  @override
  String get volumeMixer => 'เสียงและระดับเสียง';

  @override
  String get systemVolumeCaption =>
      'ระดับเสียงออกของ Windows ที่ใช้ร่วมกับทุกแอป';

  @override
  String get appVolumeCaption => 'เฉพาะใน Hook เหนือระดับระบบ';

  @override
  String get volumeKeysHint => 'Ctrl + ↑ ↓ ระดับเสียง · M ปิดเสียง';

  @override
  String get volumeUnavailable => 'อุปกรณ์นี้ไม่รองรับระดับเสียงของระบบ';

  @override
  String get cacheFolder => 'โฟลเดอร์จัดเก็บ';

  @override
  String get copyPath => 'คัดลอกพาธ';

  @override
  String get pathCopied => 'คัดลอกพาธไปยังคลิปบอร์ดแล้ว';

  @override
  String get previousTrack => 'เพลงก่อนหน้า';

  @override
  String get repeatPlayback => 'เล่นซ้ำ';

  @override
  String get openPlayer => 'เปิดเครื่องเล่น';

  @override
  String get statsWeek => '7 วันที่ผ่านมา';

  @override
  String get keyboardShortcuts => 'แป้นพิมพ์ลัด';

  @override
  String get shortcutsCaption => 'ใช้ได้ทุกที่ยกเว้นในช่องข้อความ';

  @override
  String get shortcutsSeek => 'เลื่อน 10 วินาที';

  @override
  String get playPauseShortcut => 'เล่น / หยุดชั่วคราว';

  @override
  String get ageRestrictedTrack =>
      'แทร็กนี้มีข้อจำกัดด้านอายุ (18+) เซิร์ฟเวอร์ต้องใช้คุกกี้จากบัญชี YouTube ที่ลงชื่อเข้าใช้แล้ว';

  @override
  String get haptics => 'การสั่นตอบสนอง';

  @override
  String get hapticsDescription =>
      'สั่นสั้น ๆ เมื่อการแตะเปลี่ยนอะไรบางอย่าง ใช้ได้เฉพาะ Android และ iOS';

  @override
  String get reduceMotion => 'ลดการเคลื่อนไหว';

  @override
  String get reduceMotionDescription =>
      'ข้ามทรานซิชันและพื้นหลังแบบเคลื่อนไหว เหมาะกับอุปกรณ์ช้าหรือผู้ที่ไวต่อการเคลื่อนไหว';

  @override
  String get backgroundPrefetch => 'โหลดแทร็กถัดไปล่วงหน้า';

  @override
  String get backgroundPrefetchDescription =>
      'เตรียมแทร็กถัดไปไว้เบื้องหลังเพื่อให้เปลี่ยนเพลงได้ทันที ใช้ข้อมูลเพิ่มเล็กน้อย';

  @override
  String get playbackSettings => 'การเล่น';

  @override
  String get errorAccountSetup =>
      'Accounts are not enabled on the server. In Supabase, turn off Authentication → Sign In / Providers → Email → «Confirm email», then try again.';

  @override
  String get errorRateLimited =>
      'Too many attempts. Wait a minute and try again.';

  @override
  String get syllableSyncUpper => 'ซิงก์ทีละพยางค์';

  @override
  String get returnToCurrentLine => 'กลับไปยังบรรทัดปัจจุบัน';

  @override
  String get lyricsPaused => 'หยุดชั่วคราว';

  @override
  String get lyricsCopyLine => 'คัดลอกบรรทัด';

  @override
  String get lyricsShareQuote => 'แชร์ท่อนเพลง';

  @override
  String get lyricsSyncToHere => 'ซิงก์บรรทัดนี้กับเวลาปัจจุบัน';

  @override
  String get lyricsSeekToLine => 'ข้ามไปยังบรรทัดนี้';

  @override
  String get lyricsCopied => 'คัดลอกบรรทัดแล้ว';

  @override
  String get lyricsSyncedHere => 'จัดเนื้อเพลงให้ตรงกับบรรทัดนี้แล้ว';

  @override
  String lyricsSongwriters(String names) {
    return 'ผู้แต่ง: $names';
  }

  @override
  String get songPartIntro => 'อินโทร';

  @override
  String get songPartVerse => 'ท่อนร้อง';

  @override
  String get songPartPreChorus => 'ก่อนท่อนฮุก';

  @override
  String get songPartChorus => 'ท่อนฮุก';

  @override
  String get songPartBridge => 'บริดจ์';

  @override
  String get songPartOutro => 'เอาท์โทร';

  @override
  String get songPartSolo => 'โซโล่';

  @override
  String get lyricsShareCard => 'แชร์การ์ดเนื้อเพลง';

  @override
  String get lyricsImportFile => 'โหลด .lrc / .ttml';

  @override
  String get lyricsImported => 'โหลดเนื้อเพลงสำหรับเพลงนี้แล้ว';

  @override
  String get lyricsImportFailed => 'ไม่สามารถอ่านเนื้อเพลงจากไฟล์นี้ได้';

  @override
  String get lyricsIncludeMoreLines => 'เพิ่มบรรทัด';

  @override
  String get lyricsRemoveLastLine => 'ลบบรรทัด';

  @override
  String get lyricsExportCard => 'แชร์การ์ด';

  @override
  String get homeWaveEmptyTitle => 'ไม่แน่ใจว่าจะฟังอะไรดี?';

  @override
  String get homeWaveEmptySubtitle =>
      'เริ่มมิกซ์แบบสุ่ม — เราจะเล่นเพลงทันทีและสร้างคลื่นเพลงที่เข้ากันให้';

  @override
  String get playbackGroupTitle => 'การเล่น';

  @override
  String get saveGroupTitle => 'บันทึก';

  @override
  String get moreGroupTitle => 'เพิ่มเติม';

  @override
  String get playbackChannelDescription => 'ควบคุมเพลงในการแจ้งเตือน';

  @override
  String get waveContextPrefix => 'คลื่น';

  @override
  String get similarTracksPrefix => 'เพลงที่คล้ายกัน';

  @override
  String get errorAgeRestricted =>
      'เพลงจำกัดอายุ (18+) เซิร์ฟเวอร์ต้องการคุกกี้ YouTube';

  @override
  String get errorForbidden => 'เซิร์ฟเวอร์เสียงปฏิเสธการเข้าถึง (HTTP 403)';

  @override
  String get errorCatalogUnavailable =>
      'ไม่พบเพลงฉบับเต็ม กรุณาตรวจสอบการเชื่อมต่อหรือลองใหม่';

  @override
  String errorSourceUnavailable(String source) {
    return '$source ไม่สามารถเล่นเพลงนี้ได้ โปรดลองภายหลัง';
  }

  @override
  String get artistLatestSingle => 'ซิงเกิลล่าสุด';

  @override
  String get artistLatestRelease => 'ผลงานล่าสุด';

  @override
  String get artistShowAll => 'แสดงทั้งหมด';

  @override
  String get artistShowLess => 'แสดงน้อยลง';

  @override
  String get artistAlbums => 'อัลบั้ม';

  @override
  String get artistSingles => 'ซิงเกิลและ EP';

  @override
  String get artistSimilar => 'ศิลปินที่คล้ายกัน';

  @override
  String get artistAbout => 'เกี่ยวกับ';

  @override
  String get artistMore => 'เพิ่มเติม';

  @override
  String get artistLess => 'น้อยลง';

  @override
  String get lyricsShowPerformers => 'แสดงผู้ที่กำลังร้อง';

  @override
  String get lyricsShowPerformersDescription =>
      'แสดงป้ายชื่อศิลปินในเพลงร้องคู่หรือตอนสลับท่อน';

  @override
  String get lyricsShowSections => 'ท่อนของเพลง';

  @override
  String get lyricsShowSectionsDescription =>
      'แสดงหัวข้อท่อนเพลงและแถบข้ามด่วนในเนื้อเพลง';

  @override
  String get lyricsAutoIntro => 'ปรับอินโทรอัตโนมัติ';

  @override
  String get lyricsAutoIntroDescription =>
      'เลื่อนเวลาเนื้อเพลงอัตโนมัติเมื่อวิดีโอมีอินโทรยาวกว่าปกติ';

  @override
  String get settingsGroupAppearance => 'หน้าตาและภาษา';

  @override
  String get settingsGroupConnections => 'การเชื่อมต่อและแหล่งเพลง';

  @override
  String get lyricsSource => 'บริการเนื้อเพลง';

  @override
  String get lyricsSourceSubtitle =>
      'ผู้ให้บริการเริ่มต้นสำหรับเนื้อเพลงแบบซิงก์ สามารถสลับแยกตามเพลงได้';

  @override
  String get lyricsSourceTrackHint =>
      'เปลี่ยนผู้ให้บริการหากจังหวะไม่ตรงกับไฟล์เสียงนี้';

  @override
  String get lyricsSourceAuto => 'อัตโนมัติ (ซิงก์ดีที่สุด)';

  @override
  String get lyricsSourceAutoSubtitle =>
      'ให้ความสำคัญกับการซิงก์ระดับพยางค์และคำ';

  @override
  String get lyricsSourceSearching => 'กำลังตรวจสอบ…';

  @override
  String get lyricsSourceNotFound => 'ไม่พบเนื้อเพลงสำหรับเพลงนี้';

  @override
  String get lyricsSourceChangeButton => 'เปลี่ยนบริการ';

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
  String get recommendationQuality => 'คุณภาพคำแนะนำ';

  @override
  String get recommendationQualityOriginalsOnly => 'เฉพาะต้นฉบับ';

  @override
  String get recommendationQualityOriginalsOnlyHint =>
      'เฉพาะรีลีสทางการที่ยืนยันแล้วเท่านั้น ไฟล์อัปโหลดที่ยังไม่ยืนยันจะไม่ถูกเสนอ';

  @override
  String get recommendationQualityPreferOriginals => 'ให้ความสำคัญกับต้นฉบับ';

  @override
  String get recommendationQualityPreferOriginalsHint =>
      'ใช้ไฟล์เสียงทางการก่อน ใช้สำเนาจากบุคคลที่สามเฉพาะเมื่อไม่มีต้นฉบับ';

  @override
  String get recommendationQualityAllVersions => 'ทุกเวอร์ชัน';

  @override
  String get recommendationQualityAllVersionsHint =>
      'แสดงรีมิกซ์ คัฟเวอร์ และเวอร์ชันอื่น ๆ ด้วย';

  @override
  String get reportReupload => 'นี่คือการอัปโหลดซ้ำ';

  @override
  String get reuploadReportedNotice =>
      'ทำเครื่องหมายเป็นการอัปโหลดซ้ำแล้ว ไฟล์เสียงนี้จะไม่ถูกเลือกอัตโนมัติอีก';

  @override
  String get reuploadUndo => 'ยกเลิกเครื่องหมาย';

  @override
  String get reuploadFindOriginal => 'ค้นหาต้นฉบับ';

  @override
  String get reuploadSwitchOriginal => 'เปลี่ยนเป็นต้นฉบับ';

  @override
  String reuploadOriginalFound(String source) {
    return 'พบต้นฉบับ: $source';
  }

  @override
  String get reuploadNoOriginal =>
      'ยังไม่พบต้นฉบับที่ยืนยันแล้ว ไฟล์เสียงนี้จะถูกตัดออก';

  @override
  String get reuploadSwitched => 'เปลี่ยนเป็นไฟล์เสียงต้นฉบับแล้ว';

  @override
  String get reuploadFindingOriginal => 'กำลังค้นหาต้นฉบับ…';
}
