// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Urdu (`ur`).
class AppLocalizationsUr extends AppLocalizations {
  AppLocalizationsUr([String locale = 'ur']) : super(locale);

  @override
  String get appTitle => 'NovaDrop';

  @override
  String get menuTasks => 'ٹاسکس';

  @override
  String get menuTasksAccel => 'ٹاسکس';

  @override
  String get menuFile => 'فائل';

  @override
  String get menuFileAccel => 'فائل';

  @override
  String get menuDownloads => 'ڈاؤن لوڈز';

  @override
  String get menuDownloadsAccel => 'ڈاؤن لوڈز';

  @override
  String get menuView => 'منظر';

  @override
  String get menuViewAccel => 'منظر';

  @override
  String get menuHelp => 'مدد';

  @override
  String get menuHelpAccel => 'مدد';

  @override
  String get menuTheme => 'تھیم';

  @override
  String get menuLanguage => 'زبان';

  @override
  String get actionAddUrl => 'URL شامل کریں';

  @override
  String get actionVideo => 'ویڈیو';

  @override
  String get actionDownloadVideo => 'ویڈیو ڈاؤن لوڈ کریں...';

  @override
  String get actionTorrent => 'ٹورنٹ';

  @override
  String get actionAddTorrent => 'ٹورنٹ شامل کریں...';

  @override
  String get actionResume => 'دوبارہ شروع کریں';

  @override
  String get actionPause => 'روکیں';

  @override
  String get actionStop => 'بند کریں';

  @override
  String get actionStopAll => 'سب بند کریں';

  @override
  String get actionPauseAll => 'سب روکیں';

  @override
  String get actionResumeAll => 'سب شروع کریں';

  @override
  String get actionDelete => 'حذف کریں';

  @override
  String get actionDeleteCompleted => 'مکمل حذف کریں';

  @override
  String get actionOptions => 'اختیارات';

  @override
  String get actionScheduler => 'شیڈولر';

  @override
  String get actionStartQueue => 'قطار شروع کریں';

  @override
  String get actionStopQueue => 'قطار روکیں';

  @override
  String get actionOpen => 'کھولیں';

  @override
  String get actionOpenFolder => 'فولڈر کھولیں';

  @override
  String get actionRedownload => 'دوبارہ ڈاؤن لوڈ کریں';

  @override
  String get actionMoveToQueue => 'قطار میں منتقل کریں';

  @override
  String actionMoveToQueueNamed(String queueName) {
    return 'قطار میں منتقل کریں: $queueName';
  }

  @override
  String get actionCopyAddress => 'پتہ کاپی کریں';

  @override
  String get actionProperties => 'خصوصیات';

  @override
  String get actionRefresh => 'تازہ کریں';

  @override
  String get actionExit => 'باہر نکلیں';

  @override
  String get actionAbout => 'NovaDrop کے بارے میں';

  @override
  String get actionKeyboardShortcuts => 'کی بورڈ شارٹ کٹس';

  @override
  String get categoryAll => 'تمام ڈاؤن لوڈز';

  @override
  String get categoryCompressed => 'کمپریسڈ';

  @override
  String get categoryDocuments => 'دستاویزات';

  @override
  String get categoryMusic => 'موسیقی';

  @override
  String get categoryPrograms => 'پروگرامز';

  @override
  String get categoryVideo => 'ویڈیو';

  @override
  String get categoryGeneral => 'عمومی';

  @override
  String get filterUnfinished => 'نامکمل';

  @override
  String get filterFinished => 'مکمل';

  @override
  String get sectionCategories => 'زمرے';

  @override
  String get sectionQueues => 'قطاریں';

  @override
  String get queueMainDefault => 'مرکزی';

  @override
  String sidebarRowSemantics(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ڈاؤن لوڈز',
      one: '1 ڈاؤن لوڈ',
      zero: 'کوئی ڈاؤن لوڈ نہیں',
    );
    return '$label، $_temp0';
  }

  @override
  String get colFileName => 'فائل کا نام';

  @override
  String get colSize => 'سائز';

  @override
  String get colStatus => 'حالت';

  @override
  String get colTimeLeft => 'باقی وقت';

  @override
  String get colTransferRate => 'رفتار';

  @override
  String get colLastTry => 'آخری کوشش';

  @override
  String get colDescription => 'تفصیل';

  @override
  String get emptyDownloadsView => 'اس منظر میں کوئی ڈاؤن لوڈ نہیں ہے';

  @override
  String get statusDownloading => 'ڈاؤن لوڈ ہو رہا ہے';

  @override
  String get statusPaused => 'رکا ہوا';

  @override
  String get statusQueued => 'قطار میں';

  @override
  String get statusCompleted => 'مکمل';

  @override
  String get statusError => 'خرابی';

  @override
  String get statusRunning => 'جاری ہے';

  @override
  String get statusPending => 'زیر التواء';

  @override
  String get statusDoneShort => 'مکمل';

  @override
  String get statusErrorShort => 'خرابی';

  @override
  String statusProgressBadge(String percent, String status) {
    return '$percent% $status';
  }

  @override
  String get sizeUnknown => 'نامعلوم';

  @override
  String get statusConnected => 'ڈیمن منسلک ہے';

  @override
  String get statusConnecting => 'جڑ رہا ہے';

  @override
  String get statusDisconnected => 'ڈیمن منقطع ہے';

  @override
  String statusRetryHint(String status) {
    return '$status (دوبارہ کوشش کے لیے کلک کریں)';
  }

  @override
  String statusActiveTotal(int activeCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      activeCount,
      locale: localeName,
      other: '$activeCount فعال',
      one: '1 فعال',
    );
    String _temp1 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: '$totalCount ڈاؤن لوڈز',
      one: '1 ڈاؤن لوڈ',
      zero: '0 ڈاؤن لوڈز',
    );
    return '$_temp0  |  $_temp1';
  }

  @override
  String statusSpeedLabel(String speed) {
    return 'رفتار: $speed';
  }

  @override
  String get speedZero => '0 B/s';

  @override
  String btnCancelAction(String action) {
    return '$action منسوخ کریں';
  }

  @override
  String get snackCopiedUrl => 'URL کلپ بورڈ پر کاپی ہو گیا';

  @override
  String snackFileNotFound(String path) {
    return 'ڈسک پر فائل نہیں ملی: $path';
  }

  @override
  String deleteConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ڈاؤن لوڈز حذف کریں',
      one: 'ڈاؤن لوڈ حذف کریں',
    );
    return '$_temp0';
  }

  @override
  String deleteConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'کیا $count اندراجات کو ڈاؤن لوڈ فہرست سے ہٹانا ہے؟',
      one: 'کیا اس اندراج کو ڈاؤن لوڈ فہرست سے ہٹانا ہے؟',
    );
    return '$_temp0';
  }

  @override
  String get deleteAlsoFromDisk => 'ڈسک سے ڈاؤن لوڈ کی گئی فائلیں بھی حذف کریں';

  @override
  String get dialogPropertiesTitle => 'ڈاؤن لوڈ کی خصوصیات';

  @override
  String get propFileName => 'فائل کا نام';

  @override
  String get propUrl => 'URL';

  @override
  String get propFinalUrl => 'حتمی URL';

  @override
  String get propSavedPath => 'محفوظ شدہ راستہ';

  @override
  String get propCategory => 'زمرہ';

  @override
  String get propQueue => 'قطار';

  @override
  String get propStatus => 'حالت';

  @override
  String get propSize => 'سائز';

  @override
  String get propConnections => 'کنکشنز';

  @override
  String get propCreated => 'تخلیق کردہ';

  @override
  String get propError => 'خرابی';

  @override
  String aboutBody(String version) {
    return 'NovaDrop $version\n\nGo ڈیمن انجن اور Flutter Material 3 انٹرفیس کے ساتھ بنایا گیا ایک مفت، اوپن سورس ملٹی سیگمنٹ ڈیسک ٹاپ ڈاؤن لوڈ مینیجر۔';
  }

  @override
  String get dialogShortcutsTitle => 'کی بورڈ شارٹ کٹس';

  @override
  String get shortcutAddUrl => 'URL شامل کریں';

  @override
  String get shortcutPauseResume => 'منتخب کو روکیں / شروع کریں';

  @override
  String get shortcutOpenOrProgress => 'فائل کھولیں / پیش رفت ڈائیلاگ';

  @override
  String get shortcutDeleteSelected => 'منتخب ڈاؤن لوڈز حذف کریں';

  @override
  String get shortcutSelectAll => 'تمام نظر آنے والے ڈاؤن لوڈز منتخب کریں';

  @override
  String get shortcutRefreshList => 'ڈیمن سے فہرست تازہ کریں';

  @override
  String get shortcutOpenMenuBar => 'اوپری مینو بار کھولیں';

  @override
  String get btnStartNow => 'ابھی شروع کریں';

  @override
  String get btnStartDownload => 'ڈاؤن لوڈ شروع کریں';

  @override
  String get btnDownloadLater => 'بعد میں ڈاؤن لوڈ کریں';

  @override
  String get btnCancel => 'منسوخ کریں';

  @override
  String get btnHide => 'چھپائیں';

  @override
  String get btnSave => 'محفوظ کریں';

  @override
  String get btnClose => 'بند کریں';

  @override
  String get btnBrowse => 'براؤز کریں';

  @override
  String get btnApply => 'لاگو کریں';

  @override
  String get btnResumeExisting => 'موجودہ کو جاری رکھیں';

  @override
  String get btnAddAnyway => 'پھر بھی شامل کریں';

  @override
  String get btnNew => 'نیا';

  @override
  String get btnLoad => 'لوڈ کریں';

  @override
  String get btnLoading => 'لوڈ ہو رہا ہے...';

  @override
  String get btnStart => 'شروع کریں';

  @override
  String get btnStarting => 'شروع ہو رہا ہے...';

  @override
  String get btnAnalyze => 'تجزیہ کریں';

  @override
  String get btnAnalyzing => 'تجزیہ ہو رہا ہے...';

  @override
  String get btnInstallTools => 'ٹولز انسٹال کریں';

  @override
  String get btnInstalling => 'انسٹال ہو رہا ہے...';

  @override
  String get btnSelectAll => 'سب منتخب کریں';

  @override
  String get btnClear => 'صاف کریں';

  @override
  String get btnStartTorrent => 'ٹورنٹ شروع کریں';

  @override
  String get btnContinue => 'جاری رکھیں';

  @override
  String get errDaemonNotConnected => 'ڈیمن منسلک نہیں ہے';

  @override
  String get dialogAddUrlTitle => 'URL شامل کریں';

  @override
  String get labelDownloadUrl => 'ڈاؤن لوڈ URL';

  @override
  String get labelAddressUrl => 'پتہ (URL)';

  @override
  String get errEnterUrl => 'ایک URL درج کریں';

  @override
  String get errEnterValidHttpUrl => 'درست http:// یا https:// URL درج کریں';

  @override
  String get labelFileName => 'فائل کا نام';

  @override
  String get labelCategory => 'زمرہ';

  @override
  String get labelSaveTo => 'محفوظ کریں';

  @override
  String get labelSaveToFolder => 'محفوظ کرنے کا فولڈر';

  @override
  String get labelDescription => 'تفصیل';

  @override
  String get labelDescriptionOptional => 'تفصیل (اختیاری)';

  @override
  String get btnLoginAndHeaders => 'لاگ ان اور کسٹم ہیڈرز';

  @override
  String get labelUsername => 'صارف کا نام';

  @override
  String get labelPassword => 'پاس ورڈ';

  @override
  String get labelReferer => 'ریفرر';

  @override
  String get labelCookie => 'کوکی';

  @override
  String get labelExtraHeaders => 'اضافی ہیڈرز (فی سطر Key: Value)';

  @override
  String get dialogSelectDownloadFolder => 'ڈاؤن لوڈ فولڈر منتخب کریں';

  @override
  String get probeInProgress => 'دور دراز فائل کی جانچ ہو رہی ہے...';

  @override
  String probeFailed(String error) {
    return 'جانچ ناکام: $error';
  }

  @override
  String probeSize(String size) {
    return 'سائز: $size';
  }

  @override
  String probeResumeSupported(String supported) {
    String _temp0 = intl.Intl.selectLogic(supported, {
      'yes': 'ہاں',
      'other': 'نہیں',
    });
    return 'دوبارہ شروع کرنے کی سہولت: $_temp0';
  }

  @override
  String get dialogDuplicateTitle => 'ڈپلیکیٹ ڈاؤن لوڈ';

  @override
  String dialogDuplicateBody(String fileName) {
    return '\"$fileName\" کے لیے ایک نامکمل ڈاؤن لوڈ پہلے سے موجود ہے۔ کیا آپ موجودہ کو جاری رکھنا چاہتے ہیں یا نئی کاپی شامل کرنا چاہتے ہیں؟';
  }

  @override
  String get dialogCaptureTitle => 'ڈاؤن لوڈ فائل کی معلومات';

  @override
  String get dialogChooseDownloadFolder => 'ڈاؤن لوڈ فولڈر منتخب کریں';

  @override
  String get labelSavePath => 'محفوظ کرنے کا راستہ';

  @override
  String captureDontAskSite(String host) {
    return '$host کے لیے دوبارہ نہ پوچھیں';
  }

  @override
  String get captureDontAskThisSite => 'اس سائٹ کے لیے دوبارہ نہ پوچھیں';

  @override
  String get captureAlwaysStartImmediately => 'ہمیشہ فوراً شروع کریں';

  @override
  String get dialogProgressTitle => 'ڈاؤن لوڈ کی پیش رفت';

  @override
  String get progressDownloadMissing =>
      'یہ ڈاؤن لوڈ اب فہرست میں موجود نہیں ہے۔';

  @override
  String get metricStatus => 'حالت';

  @override
  String get metricConnections => 'کنکشنز';

  @override
  String get metricDownloaded => 'ڈاؤن لوڈ شدہ';

  @override
  String get metricTransferRate => 'رفتار';

  @override
  String get metricTimeLeft => 'باقی وقت';

  @override
  String get metricSegments => 'حصے';

  @override
  String get labelConnectionSegments => 'کنکشن کے حصے';

  @override
  String get segmentsSingleStream => 'واحد سلسلہ';

  @override
  String segmentsSliceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count حصے',
      one: '1 حصہ',
    );
    return '$_temp0';
  }

  @override
  String segmentsBarSemantics(int count, String percent) {
    return 'حصوں کا بار $count حصے دکھا رہا ہے، $percent فیصد مکمل';
  }

  @override
  String get labelOpenWhenDone => 'مکمل ہونے پر کھولیں';

  @override
  String get labelSpeedLimitKBs => 'رفتار کی حد (KB/s):';

  @override
  String get semanticsPerDownloadSpeedLimit =>
      'فی ڈاؤن لوڈ رفتار کی حد کلو بائٹ فی سیکنڈ میں';

  @override
  String get dialogSchedulerTitle => 'شیڈولر';

  @override
  String queueDefaultName(int number) {
    return 'قطار $number';
  }

  @override
  String get errStartTimeFormat =>
      'شروع کا وقت HH:MM (24 گھنٹے) یا خالی ہونا چاہیے';

  @override
  String get errStopTimeFormat =>
      'بند ہونے کا وقت HH:MM (24 گھنٹے) یا خالی ہونا چاہیے';

  @override
  String get tooltipDeleteQueue => 'قطار حذف کریں';

  @override
  String get labelNoQueues => 'کوئی قطار دستیاب نہیں';

  @override
  String get labelQueueName => 'قطار کا نام';

  @override
  String get labelEnabled => 'فعال';

  @override
  String get labelStartTime => 'شروع کا وقت (HH:MM)';

  @override
  String get labelStopTime => 'بند ہونے کا وقت (HH:MM)';

  @override
  String get labelActiveDays => 'فعال دن';

  @override
  String get weekdaySun => 'اتوار';

  @override
  String get weekdayMon => 'پیر';

  @override
  String get weekdayTue => 'منگل';

  @override
  String get weekdayWed => 'بدھ';

  @override
  String get weekdayThu => 'جمعرات';

  @override
  String get weekdayFri => 'جمعہ';

  @override
  String get weekdaySat => 'ہفتہ';

  @override
  String get labelMaxConcurrent => 'زیادہ سے زیادہ بیک وقت ڈاؤن لوڈز:';

  @override
  String get labelWhenQueueFinishes => 'قطار مکمل ہونے پر';

  @override
  String get finishActionNone => 'کچھ نہ کریں';

  @override
  String get finishActionExitApp => 'NovaDrop بند کریں';

  @override
  String get finishActionSleep => 'کمپیوٹر سلیپ کریں (60 سیکنڈ تنبیہ)';

  @override
  String get finishActionHibernate => 'کمپیوٹر ہائبرنیٹ کریں (60 سیکنڈ تنبیہ)';

  @override
  String get finishActionShutdown => 'کمپیوٹر بند کریں (60 سیکنڈ تنبیہ)';

  @override
  String get btnStartQueueNow => 'قطار ابھی شروع کریں';

  @override
  String get btnStopQueue => 'قطار روکیں';

  @override
  String get dialogOptionsTitle => 'اختیارات';

  @override
  String get tabGeneral => 'عمومی';

  @override
  String get tabConnection => 'کنکشن';

  @override
  String get tabFileTypes => 'فائل کی اقسام';

  @override
  String get tabSaveTo => 'محفوظ کرنے کی جگہ';

  @override
  String get tabAppearance => 'ظاہری شکل';

  @override
  String get dialogSelectFolder => 'فولڈر منتخب کریں';

  @override
  String get labelDefaultDownloadsFolder => 'ڈیفالٹ ڈاؤن لوڈز فولڈر';

  @override
  String get optStartWithWindows => 'Windows کے ساتھ NovaDrop شروع کریں';

  @override
  String get optMinimizeToTray => 'ونڈو بند کرنے پر سسٹم ٹرے میں چھپائیں';

  @override
  String get optAskBeforeStart => 'شروع کرنے سے پہلے ڈاؤن لوڈ معلومات دکھائیں';

  @override
  String get optKeepDaemonRunning => 'UI بند کرنے پر پس منظر ڈیمن جاری رکھیں';

  @override
  String get optDefaultMaxConns => 'فی ڈاؤن لوڈ زیادہ سے زیادہ کنکشنز:';

  @override
  String get optGlobalSpeedLimit => 'عالمی رفتار کی حد (KB/s، 0 = لامحدود)';

  @override
  String get optPerDownloadLimit => 'فی ڈاؤن لوڈ حد (KB/s، 0 = لامحدود)';

  @override
  String get labelProxy => 'پراکسی';

  @override
  String get proxyNone => 'کوئی پراکسی نہیں (براہ راست)';

  @override
  String get proxySystem => 'سسٹم پراکسی استعمال کریں';

  @override
  String get proxyCustom => 'کسٹم پراکسی';

  @override
  String get labelProxyAddress => 'پراکسی پتہ (host:port)';

  @override
  String get labelDefaultUserAgent => 'ڈیفالٹ User-Agent';

  @override
  String get sectionBitTorrent => 'BitTorrent ترتیبات';

  @override
  String get optTorrentEnabled => 'BitTorrent ڈاؤن لوڈز فعال کریں';

  @override
  String get errTorrentsDisabled =>
      'اختیارات میں BitTorrent ڈاؤن لوڈز غیر فعال ہیں۔';

  @override
  String get dialogTorrentAllowTitle => 'ٹورنٹ کنکشنز کی اجازت دیں؟';

  @override
  String get dialogTorrentAllowBody =>
      'ٹورنٹ براہ راست دوسرے لوگوں سے جڑتے ہیں۔ Windows آپ سے فائر وال کے ذریعے NovaDrop کو اجازت دینے کے لیے کہہ سکتا ہے۔ \'Private networks\' (گھر یا دفتر) منتخب کریں۔ آپ یہ پیغام صرف ایک بار دیکھیں گے۔';

  @override
  String get optTorrentListenPort => 'لسن پورٹ (0 = بے ترتیب)';

  @override
  String get optTorrentUploadLimit => 'اپ لوڈ کی حد (KB/s، 0 = لامحدود)';

  @override
  String get optSeedAfterFinish =>
      'مکمل ہونے کے بعد تناسب یا وقت کی حد تک سیڈ کریں';

  @override
  String get optStopAtRatio => 'تناسب پر روکیں';

  @override
  String get optStopAfterMinutes => 'منٹ کے بعد روکیں (0 = کوئی نہیں)';

  @override
  String get optCapturedExtensions =>
      'کیپچر کردہ فائل ایکسٹینشنز (کوما سے الگ)';

  @override
  String get optMinCaptureSize => 'کیپچر کے لیے کم از کم فائل سائز (KB)';

  @override
  String get optExcludedHosts => 'خارج شدہ میزبان (فی سطر ایک)';

  @override
  String hintDefaultCategoryFolder(String category) {
    return 'ڈیفالٹ ($category ذیلی فولڈر)';
  }

  @override
  String get themeSystem => 'سسٹم';

  @override
  String get themeFollowSystem => 'سسٹم کے مطابق';

  @override
  String get themeLight => 'روشن';

  @override
  String get themeDark => 'تاریک';

  @override
  String get dialogVideoTitle => 'ویڈیو ڈاؤن لوڈ کریں';

  @override
  String get errValidVideoUrl =>
      'درست http:// یا https:// ویڈیو صفحہ URL درج کریں';

  @override
  String get dialogSelectVideoFolder => 'ویڈیو محفوظ کرنے کا فولڈر منتخب کریں';

  @override
  String videoToolsMissing(String tools) {
    return 'بیرونی ویڈیو ٹولز غائب ہیں ($tools)۔';
  }

  @override
  String get labelVideoPageUrl => 'ویڈیو صفحہ URL';

  @override
  String get videoUntitled => 'بغیر عنوان ویڈیو';

  @override
  String videoFormatsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count معیار کے اختیارات ملے',
      one: '1 معیار کا اختیار ملا',
    );
    return '$_temp0';
  }

  @override
  String get labelFormatQuality => 'فارمیٹ / معیار';

  @override
  String get labelSaveFolder => 'محفوظ کرنے کا فولڈر';

  @override
  String get dialogAddTorrentTitle => 'ٹورنٹ شامل کریں';

  @override
  String get errValidMagnetOrTorrent =>
      'درست magnet:? URI درج کریں یا .torrent فائل منتخب کریں';

  @override
  String get dialogSelectTorrentFile => '.torrent فائل منتخب کریں';

  @override
  String get dialogSelectDestFolder => 'منزل کا فولڈر منتخب کریں';

  @override
  String get errSelectAtLeastOneFile =>
      'ڈاؤن لوڈ کے لیے کم از کم ایک فائل منتخب کریں';

  @override
  String get labelMagnetUri => 'میگنیٹ URI';

  @override
  String get labelMagnetLink => 'میگنیٹ لنک';

  @override
  String get btnTorrentFile => '.torrent...';

  @override
  String torrentSelectedSize(String size) {
    return 'منتخب شدہ: $size';
  }

  @override
  String torrentPeersSummary(int peers, int seeds) {
    return 'ساتھی: $peers (سیڈز: $seeds)';
  }

  @override
  String torrentDownSpeed(String speed) {
    return 'ڈاؤن: $speed';
  }

  @override
  String torrentUpSpeed(String speed) {
    return 'اپ: $speed';
  }

  @override
  String torrentRatio(String ratio) {
    return 'تناسب: $ratio';
  }

  @override
  String get tabFiles => 'فائلیں';

  @override
  String get tabPeers => 'ساتھی';

  @override
  String get tabTrackers => 'ٹریکرز';

  @override
  String get torrentNoFiles => 'کوئی فائل نہیں';

  @override
  String get torrentNoPeers => 'کوئی فعال ساتھی منسلک نہیں';

  @override
  String get torrentUnknownClient => 'نامعلوم کلائنٹ';

  @override
  String get torrentNoTrackers => 'کوئی ٹریکر نہیں (صرف DHT / PEX)';

  @override
  String get trayShowApp => 'NovaDrop دکھائیں';

  @override
  String get traySpeedLimit => 'رفتار کی حد';

  @override
  String get trayUnlimited => 'لامحدود';

  @override
  String get dialogLanguagePickerTitle => 'اپنی زبان منتخب کریں';

  @override
  String get dialogLanguagePickerSubtitle =>
      'NovaDrop کے لیے انٹرفیس زبان منتخب کریں۔ آپ اسے اختیارات میں کسی بھی وقت تبدیل کر سکتے ہیں۔';

  @override
  String get langMachineNote =>
      'انگریزی کے علاوہ دیگر تراجم مشین کی مدد سے تیار کیے گئے ہیں اور مقامی بولنے والوں کے جائزے کا خیرمقدم ہے۔';

  @override
  String get emptyDownloadsTitle => 'ابھی تک کوئی ڈاؤن لوڈ نہیں';

  @override
  String get emptyDownloadsSubtitle =>
      'شروع کرنے کے لیے لنک پیسٹ کریں یا URL شامل کریں پر کلک کریں';

  @override
  String get btnPasteFromClipboard => 'کلپ بورڈ سے پیسٹ کریں';

  @override
  String get snackClipboardNoUrl => 'کلپ بورڈ میں کوئی درست لنک نہیں ملا';

  @override
  String get dropZoneTitle => 'ڈاؤن لوڈ کرنے کے لیے یہاں چھوڑیں';

  @override
  String get dropZoneSubtitle => 'ونڈو پر کہیں بھی .torrent فائل یا لنک چھوڑیں';

  @override
  String get tooltipMinimize => 'چھوٹا کریں';

  @override
  String get tooltipMaximize => 'بڑا کریں';

  @override
  String get tooltipRestore => 'بحال کریں';

  @override
  String get tooltipClose => 'بند کریں';

  @override
  String get tooltipCollapseSidebar => 'سائیڈبار سمیٹیں';

  @override
  String get tooltipExpandSidebar => 'سائیڈبار پھیلائیں';

  @override
  String get statusChipConnected => 'منسلک';

  @override
  String get statusChipConnecting => 'منسلک ہو رہا ہے...';

  @override
  String get statusChipOffline => 'آف لائن — دوبارہ کوشش کے لیے کلک کریں';

  @override
  String statusActiveCount(int count) {
    return '$count فعال';
  }

  @override
  String statusTotalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count ڈاؤن لوڈز',
      one: '1 ڈاؤن لوڈ',
    );
    return '$_temp0';
  }

  @override
  String get timeJustNow => 'ابھی';

  @override
  String timeMinutesAgo(int count) {
    return '$count منٹ پہلے';
  }

  @override
  String timeHoursAgo(int count) {
    return '$count گھنٹے پہلے';
  }

  @override
  String timeDaysAgo(int count) {
    return '$count دن پہلے';
  }

  @override
  String get menuColumnsHeader => 'نظر آنے والے کالم';

  @override
  String get sectionStatus => 'حیثیت';

  @override
  String get optCardStorageTitle => 'اسٹوریج';

  @override
  String get optCardStorageSubtitle =>
      'منتخب کریں کہ نئے ڈاؤن لوڈز بطور ڈیفالٹ کہاں محفوظ ہوں۔';

  @override
  String get optCardBehaviorTitle => 'اسٹارٹ اپ اور رویہ';

  @override
  String get optCardBehaviorSubtitle =>
      'کنٹرول کریں کہ NovaDrop کیسے شروع، بند اور براؤزر کیپچر کی تصدیق کرتا ہے۔';

  @override
  String get optCardSpeedTitle => 'کنکشنز اور رفتار';

  @override
  String get optCardSpeedSubtitle =>
      'متوازی کنکشنز اور بینڈوتھ کی حد مقرر کریں۔';

  @override
  String get optCardNetworkTitle => 'پراکسی اور شناخت';

  @override
  String get optCardNetworkSubtitle =>
      'HTTP پراکسی روٹنگ اور ڈیفالٹ درخواست ہیڈرز ترتیب دیں۔';

  @override
  String get optCardTorrentSubtitle =>
      'پیئر ٹو پیئر پورٹ، اپ لوڈ حد اور سیڈنگ کی حدود کا نظم کریں۔';

  @override
  String get optCardCaptureTitle => 'براؤزر کیپچر اصول';

  @override
  String get optCardCaptureSubtitle =>
      'فائل ایکسٹینشنز، کم از کم سائز اور مستثنیٰ سائٹس مقرر کریں۔';

  @override
  String get optCardSaveToTitle => 'زمرہ فولڈرز';

  @override
  String get optCardSaveToSubtitle =>
      'ہر فائل زمرے کے لیے منزل فولڈر تبدیل کریں۔';

  @override
  String get optCardAppearanceTitle => 'تھیم اور زبان';

  @override
  String get optCardAppearanceSubtitle =>
      'لائٹ یا ڈارک تھیم اور انٹرفیس کی زبان فوری تبدیل کریں۔';

  @override
  String get actionBrowserIntegration => 'براؤزر انضمام...';

  @override
  String get tabBrowser => 'براؤزر';

  @override
  String get dialogBrowserSetupTitle => 'اپنے براؤزر سے ڈاؤن لوڈز پکڑیں';

  @override
  String get dialogBrowserSetupSubtitle =>
      'NovaDrop ایکسٹینشن شامل کریں تاکہ ڈاؤن لوڈز اور ویڈیوز خود بخود یہاں کھلیں۔';

  @override
  String get browserStatusConnected => 'منسلک';

  @override
  String get browserStatusNotAdded => 'شامل نہیں';

  @override
  String btnAddToBrowser(String browser) {
    return '$browser میں شامل کریں';
  }

  @override
  String get btnSetUpManually => 'دستی سیٹ اپ کریں';

  @override
  String get btnHideSteps => 'مراحل چھپائیں';

  @override
  String get btnOpenExtensionsPage => 'ایکسٹینشنز صفحہ کھولیں';

  @override
  String get browserStepTurnOnDevMode => 'Developer mode آن کریں';

  @override
  String get btnCopyExtensionPath => 'ایکسٹینشن فولڈر کا راستہ کاپی کریں';

  @override
  String get btnOpenExtensionFolder => 'ایکسٹینشن فولڈر کھولیں';

  @override
  String get browserStepLoadUnpacked =>
      '\'Load unpacked\' پر کلک کریں اور یہ فولڈر منتخب کریں';

  @override
  String get browserStepLoadTemporary =>
      '\'Load Temporary Add-on\' پر کلک کریں اور اس فولڈر میں manifest.json منتخب کریں';

  @override
  String get browserWaitingForExtension => 'ایکسٹینشن کا انتظار ہے...';

  @override
  String get browserConnectedTryDownload =>
      'منسلک ہو گیا! کوئی فائل ڈاؤن لوڈ کر کے آزمائیں۔';

  @override
  String get btnTestBrowser => 'ٹیسٹ کریں';

  @override
  String get tooltipTestDownloadDisabled =>
      'ٹیسٹ ڈاؤن لوڈ لنک ابھی ترتیب نہیں دیا گیا';

  @override
  String get btnRemindMeLater => 'بعد میں یاد دلائیں';

  @override
  String get btnDontShowAgain => 'دوبارہ نہ دکھائیں';

  @override
  String get btnDone => 'مکمل';

  @override
  String get browserHostMissingWarning =>
      'براؤزر میسجنگ ہوسٹ کی رجسٹریشن غائب یا پرانی ہے۔';

  @override
  String get btnRepairHost => 'مرمت کریں';

  @override
  String get btnRepairingHost => 'مرمت جاری ہے...';

  @override
  String get browserHostRepaired => 'براؤزر میسجنگ ہوسٹ کی مرمت ہو گئی۔';

  @override
  String get browserNoneDetected => 'کوئی معاون براؤزر خود بخود نہیں ملا۔';

  @override
  String get snackExtensionPathCopied =>
      'ایکسٹینشن فولڈر کا راستہ کلپ بورڈ میں کاپی ہو گیا';

  @override
  String snackExtensionFolderMissing(String path) {
    return 'ایکسٹینشن فولڈر نہیں ملا: $path';
  }

  @override
  String get nudgeBrowserNotSetUp => 'براؤزر انضمام سیٹ اپ نہیں ہے۔';

  @override
  String get btnSetUpNow => 'ابھی سیٹ اپ کریں';

  @override
  String get tooltipDismissBanner => '7 دن کے لیے چھپائیں';

  @override
  String get optCardBrowserCaptureTitle => 'براؤزر کیپچر';

  @override
  String get optCardBrowserCaptureSubtitle =>
      'براؤزر ڈاؤن لوڈز خود بخود پکڑیں اور ایکسٹینشن کے ساتھ اصول ہم آہنگ کریں۔';

  @override
  String get optBrowserCaptureEnabled => 'براؤزر ڈاؤن لوڈ کیپچر فعال کریں';

  @override
  String get optBrowserRulesLink =>
      'فائل اقسام میں ایکسٹینشنز، کم از کم سائز اور مستثنیٰ ہوسٹس ترتیب دیں';

  @override
  String get btnOpenFileTypes => 'فائل اقسام کھولیں';

  @override
  String get optCardBrowsersTitle => 'شناخت شدہ براؤزرز';

  @override
  String get optCardBrowsersSubtitle =>
      'اپنے ہر براؤزر میں NovaDrop ایکسٹینشن منسلک کریں۔';

  @override
  String get btnOpenSetupGuide => 'سیٹ اپ گائیڈ';

  @override
  String get tabVideo => 'ویڈیو';

  @override
  String get videoToolsHelperIntro =>
      'ویڈیو ڈاؤن لوڈز کے لیے دو چھوٹے معاون ٹولز درکار ہیں (yt-dlp اور ffmpeg، کل تقریباً 90 MB)۔';

  @override
  String get btnInstallNow => 'ابھی انسٹال کریں';

  @override
  String get btnRetry => 'دوبارہ کوشش کریں';

  @override
  String get btnChooseFileManually => 'فائل دستی منتخب کریں...';

  @override
  String get videoToolsStateReady => 'تیار';

  @override
  String videoToolsStateDownloading(String tool) {
    return '$tool ڈاؤن لوڈ ہو رہا ہے...';
  }

  @override
  String videoToolsStateExtracting(String tool) {
    return '$tool نکالا جا رہا ہے...';
  }

  @override
  String videoToolsStateVerifying(String tool) {
    return '$tool کی تصدیق ہو رہی ہے...';
  }

  @override
  String videoToolsProgressLine(String done, String total, String speed) {
    return '$done از $total - $speed';
  }

  @override
  String videoToolsProgressUnknownTotal(String done, String speed) {
    return '$done - $speed';
  }

  @override
  String videoToolsSelectFileTitle(String tool) {
    return '$tool ایگزیکیوٹیبل منتخب کریں';
  }

  @override
  String get videoToolsAnalyzeDisabledHint =>
      'ویڈیو کا تجزیہ اور ڈاؤن لوڈ کرنے کے لیے اوپر yt-dlp اور ffmpeg انسٹال کریں۔';

  @override
  String videoToolsPathUpdated(String tool) {
    return '$tool کا راستہ اپ ڈیٹ ہو گیا۔';
  }

  @override
  String get optCardVideoToolsTitle => 'ویڈیو معاون ٹولز';

  @override
  String get optCardVideoToolsSubtitle =>
      'ویڈیو تجزیہ اور اسٹریم ضم کرنے کے لیے yt-dlp اور ffmpeg کا نظم کریں۔';

  @override
  String get btnCheckForUpdate => 'اپ ڈیٹ چیک کریں';

  @override
  String get btnUpdatingYtDlp => 'اپ ڈیٹ ہو رہا ہے...';

  @override
  String get btnRemoveTools => 'ٹولز ہٹائیں';

  @override
  String get videoToolsRemoveConfirmTitle => 'ویڈیو ٹولز ہٹائیں؟';

  @override
  String get videoToolsRemoveConfirmBody =>
      'NovaDrop کے tools فولڈر سے yt-dlp اور ffmpeg حذف کریں؟ آپ انہیں کسی بھی وقت دوبارہ انسٹال کر سکتے ہیں۔';

  @override
  String get videoToolsNotInstalled => 'انسٹال نہیں';

  @override
  String videoToolsUpdateResult(String message) {
    return 'yt-dlp: $message';
  }

  @override
  String get aboutThirdPartyTitle => 'فریق ثالث کے ٹولز';

  @override
  String get aboutThirdPartyBody =>
      'اختیاری ویڈیو ڈاؤن لوڈز yt-dlp (The Unlicense) اور FFmpeg (GPL/LGPL، yt-dlp FFmpeg-Builds کی تیار کردہ) استعمال کرتے ہیں، جو صرف علیحدہ پروگراموں کے طور پر چلتے ہیں۔ مکمل لائسنس اور سورس تفصیلات کے لیے docs/third-party.md دیکھیں۔';

  @override
  String get captureReadingFileInfo => 'فائل کی معلومات پڑھی جا رہی ہیں...';

  @override
  String get captureProbeFailedWarning => 'فائل کی معلومات نہیں پڑھی جا سکیں';

  @override
  String get videoReadingInfo => 'ویڈیو کی معلومات پڑھی جا رہی ہیں...';

  @override
  String get tabDownloadStatus => 'ڈاؤن لوڈ کی حالت';

  @override
  String get tabSpeedLimit => 'رفتار کی حد';

  @override
  String get tabWhenFinished => 'مکمل ہونے پر';

  @override
  String get statusReceivingData => 'ڈیٹا موصول ہو رہا ہے';

  @override
  String get metricFileSize => 'فائل کا سائز';

  @override
  String get metricResumeCapability => 'دوبارہ شروع کرنے کی سہولت';

  @override
  String get metricSavingTo => 'محفوظ کرنے کا مقام';

  @override
  String get metricPeers => 'پیئرز';

  @override
  String get metricSeeds => 'سیڈز';

  @override
  String get metricStage => 'مرحلہ';

  @override
  String get valueYes => 'ہاں';

  @override
  String get valueNo => 'نہیں';

  @override
  String get tooltipHideDownloadKeepsRunning => 'ڈاؤن لوڈ جاری رہے گا';

  @override
  String get labelLimitSpeedForDownload => 'اس ڈاؤن لوڈ کی رفتار محدود کریں';

  @override
  String get radioShowCompletionDialog => 'تکمیل کا ڈائیلاگ دکھائیں';

  @override
  String get radioCloseThisWindow => 'یہ ونڈو بند کریں';

  @override
  String get checkOpenFileWhenDone => 'فائل کھولیں';

  @override
  String get checkOpenFolderWhenDone => 'فولڈر کھولیں';

  @override
  String get footerShowWindowOnStart => 'ڈاؤن لوڈ شروع ہونے پر یہ ونڈو دکھائیں';

  @override
  String get progressCompleteHeading => 'ڈاؤن لوڈ مکمل';

  @override
  String get metricTimeTaken => 'لگا وقت';

  @override
  String get metricAverageSpeed => 'اوسط رفتار';

  @override
  String get progressFailedHeading => 'ڈاؤن لوڈ ناکام';

  @override
  String get progressDaemonNotRunning => 'NovaDrop چل نہیں رہا';

  @override
  String get actionShowProgressWindow => 'پیش رفت ونڈو دکھائیں';

  @override
  String get optShowProgressWindow =>
      'ڈاؤن لوڈ شروع ہونے پر پیش رفت ونڈو دکھائیں';

  @override
  String get optShowCompletionDialog => 'تکمیل کا ڈائیلاگ دکھائیں';

  @override
  String get optKeepProgressStandby =>
      'فوری ڈسپلے کے لیے پیش رفت ونڈو تیار رکھیں';

  @override
  String get optMaxProgressWindows =>
      'ایک وقت میں زیادہ سے زیادہ پیش رفت ونڈوز';

  @override
  String get videoStageDownloadingVideo => 'ویڈیو ڈاؤن لوڈ ہو رہی ہے';

  @override
  String get videoStageDownloadingAudio => 'آڈیو ڈاؤن لوڈ ہو رہی ہے';

  @override
  String get videoStageMerging => 'ویڈیو اور آڈیو ضم ہو رہی ہیں';

  @override
  String get statusPausing => 'روکا جا رہا ہے...';

  @override
  String get statusCancelling => 'منسوخ کیا جا رہا ہے...';

  @override
  String get statusCancelled => 'منسوخ';

  @override
  String get statusDiskSlowWaiting => 'ڈسک سست ہے، انتظار جاری ہے...';

  @override
  String get bannerDaemonNotResponding => 'NovaDrop ڈیمن جواب نہیں دے رہا';

  @override
  String get btnRestartDaemon => 'ڈیمن دوبارہ شروع کریں';

  @override
  String get btnOpenDiagnostics => 'تشخیص کھولیں';

  @override
  String get optStartAtLogin => 'لاگ ان کرتے وقت NovaDrop شروع کریں';

  @override
  String get optUseCustomTitleBar => 'کسٹم ٹائٹل بار استعمال کریں';

  @override
  String get optAssociateMagnetTorrent =>
      'magnet: لنکس اور .torrent فائلیں منسلک کریں';

  @override
  String get optAssociateSuccess =>
      'NovaDrop اب magnet: لنکس اور .torrent فائلوں کا ڈیفالٹ ہینڈلر ہے۔';

  @override
  String get optAssociateFailed =>
      'ڈیفالٹ ہینڈلرز اپ ڈیٹ نہیں ہو سکے (xdg-mime دستیاب نہیں یا ناکام)۔';

  @override
  String get dialogTorrentAllowBodyLinux =>
      'ٹورینٹس نیٹ ورک پر براہ راست دوسرے صارفین سے جڑتے ہیں۔ اگر ڈاؤن لوڈز رک جائیں تو یقینی بنائیں کہ آپ کا فائر وال پیئر ٹو پیئر کنکشن کی اجازت دیتا ہے۔ یہ پیغام صرف ایک بار دکھایا جاتا ہے۔';

  @override
  String get linuxTrayMissingTitle => 'سسٹم ٹرے دستیاب نہیں ہے';

  @override
  String get linuxTrayMissingBody =>
      'اس ڈیسک ٹاپ سیشن میں کوئی سسٹم ٹرے ہوسٹ نہیں ملا۔ ونڈو بند کرنے پر NovaDrop ٹرے میں چھپنے کے بجائے بند ہو جائے گا۔ GNOME پر ٹرے آئیکن فعال کرنے کے لیے AppIndicator اور KStatusNotifierItem Support ایکسٹینشن انسٹال اور فعال کریں۔';

  @override
  String linuxBrowserSandboxedNote(String kind) {
    return 'سینڈ باکس براؤزر ($kind): Snap اور Flatpak براؤزرز ہوسٹ پروگراموں تک رسائی محدود کرتے ہیں اور NovaDrop کے نیٹو میسجنگ ہوسٹ تک نہیں پہنچ سکتے۔';
  }

  @override
  String get linuxAppImageMenuTitle => 'ایپلیکیشن مینو میں NovaDrop شامل کریں؟';

  @override
  String get linuxAppImageMenuBody =>
      'ڈیسک ٹاپ لانچر بنائیں تاکہ NovaDrop ایپلیکیشن مینو میں نظر آئے اور magnet: لنکس اور .torrent فائلیں کھول سکے۔';

  @override
  String get linuxAppImageMenuAdd => 'مینو میں شامل کریں';

  @override
  String get linuxAppImageMenuAdded =>
      'NovaDrop کو آپ کے ایپلیکیشن مینو میں شامل کر دیا گیا ہے۔';
}
