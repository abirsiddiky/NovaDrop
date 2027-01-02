// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Bengali Bangla (`bn`).
class AppLocalizationsBn extends AppLocalizations {
  AppLocalizationsBn([String locale = 'bn']) : super(locale);

  @override
  String get appTitle => 'NovaDrop';

  @override
  String get menuTasks => 'কাজসমূহ';

  @override
  String get menuTasksAccel => 'কাজসমূহ';

  @override
  String get menuFile => 'ফাইল';

  @override
  String get menuFileAccel => 'ফাইল';

  @override
  String get menuDownloads => 'ডাউনলোডসমূহ';

  @override
  String get menuDownloadsAccel => 'ডাউনলোডসমূহ';

  @override
  String get menuView => 'দেখুন';

  @override
  String get menuViewAccel => 'দেখুন';

  @override
  String get menuHelp => 'সহায়তা';

  @override
  String get menuHelpAccel => 'সহায়তা';

  @override
  String get menuTheme => 'থিম';

  @override
  String get menuLanguage => 'ভাষা';

  @override
  String get actionAddUrl => 'URL যোগ করুন';

  @override
  String get actionVideo => 'ভিডিও';

  @override
  String get actionDownloadVideo => 'ভিডিও ডাউনলোড...';

  @override
  String get actionTorrent => 'টরেন্ট';

  @override
  String get actionAddTorrent => 'টরেন্ট যোগ করুন...';

  @override
  String get actionResume => 'পুনরায় শুরু';

  @override
  String get actionPause => 'বিরতি';

  @override
  String get actionStop => 'থামান';

  @override
  String get actionStopAll => 'সব থামান';

  @override
  String get actionPauseAll => 'সব বিরতি দিন';

  @override
  String get actionResumeAll => 'সব চালু করুন';

  @override
  String get actionDelete => 'মুছুন';

  @override
  String get actionDeleteCompleted => 'সম্পন্নগুলো মুছুন';

  @override
  String get actionOptions => 'অপশন';

  @override
  String get actionScheduler => 'সময়সূচী';

  @override
  String get actionStartQueue => 'কিউ শুরু করুন';

  @override
  String get actionStopQueue => 'কিউ থামান';

  @override
  String get actionOpen => 'খুলুন';

  @override
  String get actionOpenFolder => 'ফোল্ডার খুলুন';

  @override
  String get actionRedownload => 'পুনরায় ডাউনলোড';

  @override
  String get actionMoveToQueue => 'কিউতে সরান';

  @override
  String actionMoveToQueueNamed(String queueName) {
    return 'কিউতে সরান: $queueName';
  }

  @override
  String get actionCopyAddress => 'ঠিকানা কপি করুন';

  @override
  String get actionProperties => 'বৈশিষ্ট্য';

  @override
  String get actionRefresh => 'রিফ্রেশ';

  @override
  String get actionExit => 'প্রস্থান';

  @override
  String get actionAbout => 'NovaDrop সম্পর্কে';

  @override
  String get actionKeyboardShortcuts => 'কীবোর্ড শর্টকাট';

  @override
  String get categoryAll => 'সব ডাউনলোড';

  @override
  String get categoryCompressed => 'সংকুচিত ফাইল';

  @override
  String get categoryDocuments => 'নথিপত্র';

  @override
  String get categoryMusic => 'সঙ্গীত';

  @override
  String get categoryPrograms => 'প্রোগ্রাম';

  @override
  String get categoryVideo => 'ভিডিও';

  @override
  String get categoryGeneral => 'সাধারণ';

  @override
  String get filterUnfinished => 'অসম্পূর্ণ';

  @override
  String get filterFinished => 'সম্পন্ন';

  @override
  String get sectionCategories => 'বিভাগসমূহ';

  @override
  String get sectionQueues => 'কিউসমূহ';

  @override
  String get queueMainDefault => 'প্রধান';

  @override
  String sidebarRowSemantics(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি ডাউনলোড',
      one: '১টি ডাউনলোড',
      zero: 'কোনো ডাউনলোড নেই',
    );
    return '$label, $_temp0';
  }

  @override
  String get colFileName => 'ফাইলের নাম';

  @override
  String get colSize => 'আকার';

  @override
  String get colStatus => 'অবস্থা';

  @override
  String get colTimeLeft => 'বাকি সময়';

  @override
  String get colTransferRate => 'গতি';

  @override
  String get colLastTry => 'শেষ চেষ্টা';

  @override
  String get colDescription => 'বিবরণ';

  @override
  String get emptyDownloadsView => 'এই তালিকায় কোনো ডাউনলোড নেই';

  @override
  String get statusDownloading => 'ডাউনলোড হচ্ছে';

  @override
  String get statusPaused => 'বিরতিতে';

  @override
  String get statusQueued => 'কিউতে আছে';

  @override
  String get statusCompleted => 'সম্পন্ন';

  @override
  String get statusError => 'ত্রুটি';

  @override
  String get statusRunning => 'চলছে';

  @override
  String get statusPending => 'অপেক্ষমাণ';

  @override
  String get statusDoneShort => 'সম্পন্ন';

  @override
  String get statusErrorShort => 'ত্রুটি';

  @override
  String statusProgressBadge(String percent, String status) {
    return '$percent% $status';
  }

  @override
  String get sizeUnknown => 'অজানা';

  @override
  String get statusConnected => 'ডেমন সংযুক্ত';

  @override
  String get statusConnecting => 'সংযোগ করা হচ্ছে';

  @override
  String get statusDisconnected => 'ডেমন বিচ্ছিন্ন';

  @override
  String statusRetryHint(String status) {
    return '$status (আবার চেষ্টা করতে ক্লিক করুন)';
  }

  @override
  String statusActiveTotal(int activeCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      activeCount,
      locale: localeName,
      other: '$activeCountটি সক্রিয়',
      one: '১টি সক্রিয়',
    );
    String _temp1 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: '$totalCountটি ডাউনলোড',
      one: '১টি ডাউনলোড',
      zero: '০টি ডাউনলোড',
    );
    return '$_temp0  |  $_temp1';
  }

  @override
  String statusSpeedLabel(String speed) {
    return 'গতি: $speed';
  }

  @override
  String get speedZero => '0 B/s';

  @override
  String btnCancelAction(String action) {
    return '$action বাতিল করুন';
  }

  @override
  String get snackCopiedUrl => 'URL ক্লিপবোর্ডে কপি হয়েছে';

  @override
  String snackFileNotFound(String path) {
    return 'ডিস্কে ফাইল পাওয়া যায়নি: $path';
  }

  @override
  String deleteConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি ডাউনলোড মুছুন',
      one: 'ডাউনলোড মুছুন',
    );
    return '$_temp0';
  }

  @override
  String deleteConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি এন্ট্রি ডাউনলোড তালিকা থেকে সরাবেন?',
      one: 'এই এন্ট্রিটি ডাউনলোড তালিকা থেকে সরাবেন?',
    );
    return '$_temp0';
  }

  @override
  String get deleteAlsoFromDisk => 'ডিস্ক থেকে ডাউনলোড করা ফাইলও মুছুন';

  @override
  String get dialogPropertiesTitle => 'ডাউনলোডের বৈশিষ্ট্য';

  @override
  String get propFileName => 'ফাইলের নাম';

  @override
  String get propUrl => 'URL';

  @override
  String get propFinalUrl => 'চূড়ান্ত URL';

  @override
  String get propSavedPath => 'সংরক্ষণের পথ';

  @override
  String get propCategory => 'বিভাগ';

  @override
  String get propQueue => 'কিউ';

  @override
  String get propStatus => 'অবস্থা';

  @override
  String get propSize => 'আকার';

  @override
  String get propConnections => 'সংযোগ';

  @override
  String get propCreated => 'তৈরির সময়';

  @override
  String get propError => 'ত্রুটি';

  @override
  String aboutBody(String version) {
    return 'NovaDrop $version\n\nGo ডেমন ইঞ্জিন এবং Flutter Material 3 ইন্টারফেস দিয়ে নির্মিত একটি মুক্ত, ওপেন-সোর্স মাল্টি-সেগমেন্ট ডেস্কটপ ডাউনলোড ম্যানেজার।';
  }

  @override
  String get dialogShortcutsTitle => 'কীবোর্ড শর্টকাট';

  @override
  String get shortcutAddUrl => 'URL যোগ করুন';

  @override
  String get shortcutPauseResume => 'নির্বাচিত ডাউনলোড বিরতি / চালু করুন';

  @override
  String get shortcutOpenOrProgress => 'ফাইল খুলুন / অগ্রগতি ডায়ালগ';

  @override
  String get shortcutDeleteSelected => 'নির্বাচিত ডাউনলোড মুছুন';

  @override
  String get shortcutSelectAll => 'দৃশ্যমান সব ডাউনলোড নির্বাচন করুন';

  @override
  String get shortcutRefreshList => 'ডেমন থেকে তালিকা রিফ্রেশ করুন';

  @override
  String get shortcutOpenMenuBar => 'শীর্ষ মেনু বার খুলুন';

  @override
  String get btnStartNow => 'এখনই শুরু করুন';

  @override
  String get btnStartDownload => 'ডাউনলোড শুরু করুন';

  @override
  String get btnDownloadLater => 'পরে ডাউনলোড';

  @override
  String get btnCancel => 'বাতিল';

  @override
  String get btnHide => 'লুকান';

  @override
  String get btnSave => 'সংরক্ষণ';

  @override
  String get btnClose => 'বন্ধ করুন';

  @override
  String get btnBrowse => 'ব্রাউজ করুন';

  @override
  String get btnApply => 'প্রয়োগ করুন';

  @override
  String get btnResumeExisting => 'বিদ্যমানটি চালু করুন';

  @override
  String get btnAddAnyway => 'তবুও যোগ করুন';

  @override
  String get btnNew => 'নতুন';

  @override
  String get btnLoad => 'লোড করুন';

  @override
  String get btnLoading => 'লোড হচ্ছে...';

  @override
  String get btnStart => 'শুরু করুন';

  @override
  String get btnStarting => 'শুরু হচ্ছে...';

  @override
  String get btnAnalyze => 'বিশ্লেষণ করুন';

  @override
  String get btnAnalyzing => 'বিশ্লেষণ হচ্ছে...';

  @override
  String get btnInstallTools => 'টুল ইনস্টল করুন';

  @override
  String get btnInstalling => 'ইনস্টল হচ্ছে...';

  @override
  String get btnSelectAll => 'সব নির্বাচন';

  @override
  String get btnClear => 'মুছে ফেলুন';

  @override
  String get btnStartTorrent => 'টরেন্ট শুরু করুন';

  @override
  String get btnContinue => 'চালিয়ে যান';

  @override
  String get errDaemonNotConnected => 'ডেমন সংযুক্ত নয়';

  @override
  String get dialogAddUrlTitle => 'URL যোগ করুন';

  @override
  String get labelDownloadUrl => 'ডাউনলোড URL';

  @override
  String get labelAddressUrl => 'ঠিকানা (URL)';

  @override
  String get errEnterUrl => 'একটি URL লিখুন';

  @override
  String get errEnterValidHttpUrl => 'একটি বৈধ http:// বা https:// URL লিখুন';

  @override
  String get labelFileName => 'ফাইলের নাম';

  @override
  String get labelCategory => 'বিভাগ';

  @override
  String get labelSaveTo => 'সংরক্ষণ করুন';

  @override
  String get labelSaveToFolder => 'সংরক্ষণ ফোল্ডার';

  @override
  String get labelDescription => 'বিবরণ';

  @override
  String get labelDescriptionOptional => 'বিবরণ (ঐচ্ছিক)';

  @override
  String get btnLoginAndHeaders => 'লগইন ও কাস্টম হেডার';

  @override
  String get labelUsername => 'ব্যবহারকারীর নাম';

  @override
  String get labelPassword => 'পাসওয়ার্ড';

  @override
  String get labelReferer => 'রেফারার';

  @override
  String get labelCookie => 'কুকি';

  @override
  String get labelExtraHeaders => 'অতিরিক্ত হেডার (প্রতি লাইনে Key: Value)';

  @override
  String get dialogSelectDownloadFolder => 'ডাউনলোড ফোল্ডার নির্বাচন করুন';

  @override
  String get probeInProgress => 'দূরবর্তী ফাইল যাচাই করা হচ্ছে...';

  @override
  String probeFailed(String error) {
    return 'যাচাই ব্যর্থ হয়েছে: $error';
  }

  @override
  String probeSize(String size) {
    return 'আকার: $size';
  }

  @override
  String probeResumeSupported(String supported) {
    String _temp0 = intl.Intl.selectLogic(supported, {
      'yes': 'হ্যাঁ',
      'other': 'না',
    });
    return 'রিজিউম সমর্থিত: $_temp0';
  }

  @override
  String get dialogDuplicateTitle => 'ডুপ্লিকেট ডাউনলোড';

  @override
  String dialogDuplicateBody(String fileName) {
    return '\"$fileName\" এর একটি অসম্পূর্ণ ডাউনলোড ইতিমধ্যেই রয়েছে। আপনি কি বিদ্যমানটি পুনরায় শুরু করবেন নাকি নতুন কপি যোগ করবেন?';
  }

  @override
  String get dialogCaptureTitle => 'ডাউনলোড ফাইলের তথ্য';

  @override
  String get dialogChooseDownloadFolder => 'ডাউনলোড ফোল্ডার বেছে নিন';

  @override
  String get labelSavePath => 'সংরক্ষণের পথ';

  @override
  String captureDontAskSite(String host) {
    return '$host-এর জন্য আর জিজ্ঞাসা করবেন না';
  }

  @override
  String get captureDontAskThisSite => 'এই সাইটের জন্য আর জিজ্ঞাসা করবেন না';

  @override
  String get captureAlwaysStartImmediately => 'সর্বদা সাথে সাথে শুরু করুন';

  @override
  String get dialogProgressTitle => 'ডাউনলোডের অগ্রগতি';

  @override
  String get progressDownloadMissing => 'এই ডাউনলোডটি আর তালিকায় নেই।';

  @override
  String get metricStatus => 'অবস্থা';

  @override
  String get metricConnections => 'সংযোগ';

  @override
  String get metricDownloaded => 'ডাউনলোড হয়েছে';

  @override
  String get metricTransferRate => 'গতি';

  @override
  String get metricTimeLeft => 'বাকি সময়';

  @override
  String get metricSegments => 'সেগমেন্ট';

  @override
  String get labelConnectionSegments => 'সংযোগ সেগমেন্টসমূহ';

  @override
  String get segmentsSingleStream => 'একক স্ট্রিম';

  @override
  String segmentsSliceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি অংশ',
      one: '১টি অংশ',
    );
    return '$_temp0';
  }

  @override
  String segmentsBarSemantics(int count, String percent) {
    return 'সেগমেন্ট বার $countটি অংশ দেখাচ্ছে, $percent শতাংশ সম্পন্ন';
  }

  @override
  String get labelOpenWhenDone => 'সম্পন্ন হলে খুলুন';

  @override
  String get labelSpeedLimitKBs => 'গতির সীমা (KB/s):';

  @override
  String get semanticsPerDownloadSpeedLimit =>
      'প্রতি ডাউনলোডের গতির সীমা কিলোবাইট প্রতি সেকেন্ডে';

  @override
  String get dialogSchedulerTitle => 'সময়সূচী';

  @override
  String queueDefaultName(int number) {
    return 'কিউ $number';
  }

  @override
  String get errStartTimeFormat =>
      'শুরুর সময় HH:MM (২৪-ঘণ্টা) বা খালি হতে হবে';

  @override
  String get errStopTimeFormat => 'শেষের সময় HH:MM (২৪-ঘণ্টা) বা খালি হতে হবে';

  @override
  String get tooltipDeleteQueue => 'কিউ মুছুন';

  @override
  String get labelNoQueues => 'কোনো কিউ উপলব্ধ নেই';

  @override
  String get labelQueueName => 'কিউয়ের নাম';

  @override
  String get labelEnabled => 'সক্রিয়';

  @override
  String get labelStartTime => 'শুরুর সময় (HH:MM)';

  @override
  String get labelStopTime => 'শেষের সময় (HH:MM)';

  @override
  String get labelActiveDays => 'সক্রিয় দিনসমূহ';

  @override
  String get weekdaySun => 'রবি';

  @override
  String get weekdayMon => 'সোম';

  @override
  String get weekdayTue => 'মঙ্গল';

  @override
  String get weekdayWed => 'বুধ';

  @override
  String get weekdayThu => 'বৃহঃ';

  @override
  String get weekdayFri => 'শুক্র';

  @override
  String get weekdaySat => 'শনি';

  @override
  String get labelMaxConcurrent => 'সর্বোচ্চ একসাথে ডাউনলোড:';

  @override
  String get labelWhenQueueFinishes => 'কিউ শেষ হলে';

  @override
  String get finishActionNone => 'কিছু করবেন না';

  @override
  String get finishActionExitApp => 'NovaDrop বন্ধ করুন';

  @override
  String get finishActionSleep => 'কম্পিউটার স্লিপ করুন (৬০ সেকেন্ড সতর্কতা)';

  @override
  String get finishActionHibernate =>
      'কম্পিউটার হাইবারনেট করুন (৬০ সেকেন্ড সতর্কতা)';

  @override
  String get finishActionShutdown =>
      'কম্পিউটার শাট ডাউন করুন (৬০ সেকেন্ড সতর্কতা)';

  @override
  String get btnStartQueueNow => 'এখনই কিউ শুরু করুন';

  @override
  String get btnStopQueue => 'কিউ থামান';

  @override
  String get dialogOptionsTitle => 'অপশন';

  @override
  String get tabGeneral => 'সাধারণ';

  @override
  String get tabConnection => 'সংযোগ';

  @override
  String get tabFileTypes => 'ফাইলের ধরন';

  @override
  String get tabSaveTo => 'সংরক্ষণ স্থান';

  @override
  String get tabAppearance => 'চেহারা';

  @override
  String get dialogSelectFolder => 'ফোল্ডার নির্বাচন করুন';

  @override
  String get labelDefaultDownloadsFolder => 'ডিফল্ট ডাউনলোড ফোল্ডার';

  @override
  String get optStartWithWindows => 'Windows-এর সাথে NovaDrop চালু করুন';

  @override
  String get optMinimizeToTray => 'উইন্ডো বন্ধ করলে সিস্টেম ট্রেতে লুকান';

  @override
  String get optAskBeforeStart => 'শুরু করার আগে ডাউনলোড তথ্যের ডায়ালগ দেখান';

  @override
  String get optKeepDaemonRunning =>
      'UI বন্ধ করলেও ব্যাকগ্রাউন্ড ডেমন চালু রাখুন';

  @override
  String get optDefaultMaxConns => 'প্রতি ডাউনলোডে সর্বোচ্চ সংযোগ:';

  @override
  String get optGlobalSpeedLimit => 'সামগ্রিক গতির সীমা (KB/s, 0 = সীমাহীন)';

  @override
  String get optPerDownloadLimit => 'প্রতি ডাউনলোড সীমা (KB/s, 0 = সীমাহীন)';

  @override
  String get labelProxy => 'প্রক্সি';

  @override
  String get proxyNone => 'প্রক্সি নেই (সরাসরি)';

  @override
  String get proxySystem => 'সিস্টেম প্রক্সি ব্যবহার করুন';

  @override
  String get proxyCustom => 'কাস্টম প্রক্সি';

  @override
  String get labelProxyAddress => 'প্রক্সি ঠিকানা (host:port)';

  @override
  String get labelDefaultUserAgent => 'ডিফল্ট User-Agent';

  @override
  String get sectionBitTorrent => 'BitTorrent সেটিংস';

  @override
  String get optTorrentEnabled => 'BitTorrent ডাউনলোড সক্রিয় করুন';

  @override
  String get errTorrentsDisabled =>
      'অপশনে BitTorrent ডাউনলোড নিষ্ক্রিয় করা আছে।';

  @override
  String get dialogTorrentAllowTitle => 'টরেন্ট সংযোগের অনুমতি দেবেন?';

  @override
  String get dialogTorrentAllowBody =>
      'টরেন্ট সরাসরি অন্যান্য ব্যবহারকারীদের সাথে সংযুক্ত হয়। Windows আপনাকে ফায়ারওয়ালের মাধ্যমে NovaDrop-কে অনুমতি দিতে বলতে পারে। \'Private networks\' (বাড়ি বা অফিস) নির্বাচন করুন। আপনি এটি কেবল একবারই দেখবেন।';

  @override
  String get optTorrentListenPort => 'লিসেন পোর্ট (0 = স্বয়ংক্রিয়)';

  @override
  String get optTorrentUploadLimit => 'আপলোড সীমা (KB/s, 0 = সীমাহীন)';

  @override
  String get optSeedAfterFinish =>
      'সম্পন্ন হওয়ার পর অনুপাত বা সময়সীমা পর্যন্ত সিড করুন';

  @override
  String get optStopAtRatio => 'অনুপাতে থামান';

  @override
  String get optStopAfterMinutes => 'মিনিট পর থামান (0 = সীমাহীন)';

  @override
  String get optCapturedExtensions =>
      'ক্যাপচার করা এক্সটেনশন (কমা দ্বারা পৃথক)';

  @override
  String get optMinCaptureSize => 'ক্যাপচারের ন্যূনতম আকার (KB)';

  @override
  String get optExcludedHosts => 'বাদ দেওয়া হোস্ট (প্রতি লাইনে একটি)';

  @override
  String hintDefaultCategoryFolder(String category) {
    return 'ডিফল্ট ($category সাবফোল্ডার)';
  }

  @override
  String get themeSystem => 'সিস্টেম';

  @override
  String get themeFollowSystem => 'সিস্টেম অনুসরণ করুন';

  @override
  String get themeLight => 'হালকা';

  @override
  String get themeDark => 'গাঢ়';

  @override
  String get dialogVideoTitle => 'ভিডিও ডাউনলোড';

  @override
  String get errValidVideoUrl =>
      'একটি বৈধ http:// বা https:// ভিডিও পেজ URL লিখুন';

  @override
  String get dialogSelectVideoFolder => 'ভিডিও সংরক্ষণ ফোল্ডার নির্বাচন করুন';

  @override
  String videoToolsMissing(String tools) {
    return 'বাহ্যিক ভিডিও টুল অনুপস্থিত ($tools)।';
  }

  @override
  String get labelVideoPageUrl => 'ভিডিও পেজ URL';

  @override
  String get videoUntitled => 'শিরোনামহীন ভিডিও';

  @override
  String videoFormatsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি মানের বিকল্প পাওয়া গেছে',
      one: '১টি মানের বিকল্প পাওয়া গেছে',
    );
    return '$_temp0';
  }

  @override
  String get labelFormatQuality => 'ফরম্যাট / মান';

  @override
  String get labelSaveFolder => 'সংরক্ষণ ফোল্ডার';

  @override
  String get dialogAddTorrentTitle => 'টরেন্ট যোগ করুন';

  @override
  String get errValidMagnetOrTorrent =>
      'একটি বৈধ magnet:? URI লিখুন বা .torrent ফাইল নির্বাচন করুন';

  @override
  String get dialogSelectTorrentFile => '.torrent ফাইল নির্বাচন করুন';

  @override
  String get dialogSelectDestFolder => 'গন্তব্য ফোল্ডার নির্বাচন করুন';

  @override
  String get errSelectAtLeastOneFile =>
      'ডাউনলোডের জন্য অন্তত একটি ফাইল নির্বাচন করুন';

  @override
  String get labelMagnetUri => 'ম্যাগনেট URI';

  @override
  String get labelMagnetLink => 'ম্যাগনেট লিংক';

  @override
  String get btnTorrentFile => '.torrent...';

  @override
  String torrentSelectedSize(String size) {
    return 'নির্বাচিত: $size';
  }

  @override
  String torrentPeersSummary(int peers, int seeds) {
    return 'পিয়ার: $peers (সিড: $seeds)';
  }

  @override
  String torrentDownSpeed(String speed) {
    return 'ডাউন: $speed';
  }

  @override
  String torrentUpSpeed(String speed) {
    return 'আপ: $speed';
  }

  @override
  String torrentRatio(String ratio) {
    return 'অনুপাত: $ratio';
  }

  @override
  String get tabFiles => 'ফাইলসমূহ';

  @override
  String get tabPeers => 'পিয়ারসমূহ';

  @override
  String get tabTrackers => 'ট্র্যাকারসমূহ';

  @override
  String get torrentNoFiles => 'কোনো ফাইল নেই';

  @override
  String get torrentNoPeers => 'কোনো সক্রিয় পিয়ার সংযুক্ত নেই';

  @override
  String get torrentUnknownClient => 'অজানা ক্লায়েন্ট';

  @override
  String get torrentNoTrackers => 'কোনো ট্র্যাকার নেই (শুধুমাত্র DHT / PEX)';

  @override
  String get trayShowApp => 'NovaDrop দেখান';

  @override
  String get traySpeedLimit => 'গতির সীমা';

  @override
  String get trayUnlimited => 'সীমাহীন';

  @override
  String get dialogLanguagePickerTitle => 'আপনার ভাষা নির্বাচন করুন';

  @override
  String get dialogLanguagePickerSubtitle =>
      'NovaDrop-এর ইন্টারফেস ভাষা বেছে নিন। আপনি যেকোনো সময় অপশন থেকে এটি পরিবর্তন করতে পারবেন।';

  @override
  String get langMachineNote =>
      'ইংরেজি ব্যতীত অন্যান্য অনুবাদ যন্ত্র-সহায়তায় তৈরি এবং মাতৃভাষী পর্যালোচনা স্বাগত।';

  @override
  String get emptyDownloadsTitle => 'এখনো কোনো ডাউনলোড নেই';

  @override
  String get emptyDownloadsSubtitle =>
      'শুরু করতে একটি লিঙ্ক পেস্ট করুন অথবা URL যোগ করুন-এ ক্লিক করুন';

  @override
  String get btnPasteFromClipboard => 'ক্লিপবোর্ড থেকে পেস্ট করুন';

  @override
  String get snackClipboardNoUrl => 'ক্লিপবোর্ডে কোনো বৈধ লিঙ্ক পাওয়া যায়নি';

  @override
  String get dropZoneTitle => 'ডাউনলোড করতে এখানে ছাড়ুন';

  @override
  String get dropZoneSubtitle =>
      'উইন্ডোর যেকোনো জায়গায় .torrent ফাইল বা লিঙ্ক ছাড়ুন';

  @override
  String get tooltipMinimize => 'মিনিমাইজ';

  @override
  String get tooltipMaximize => 'ম্যাক্সিমাইজ';

  @override
  String get tooltipRestore => 'পুনরুদ্ধার';

  @override
  String get tooltipClose => 'বন্ধ করুন';

  @override
  String get tooltipCollapseSidebar => 'সাইডবার সংকুচিত করুন';

  @override
  String get tooltipExpandSidebar => 'সাইডবার প্রসারিত করুন';

  @override
  String get statusChipConnected => 'সংযুক্ত';

  @override
  String get statusChipConnecting => 'সংযোগ হচ্ছে...';

  @override
  String get statusChipOffline => 'অফলাইন — পুনরায় চেষ্টা করতে ক্লিক করুন';

  @override
  String statusActiveCount(int count) {
    return '$count সক্রিয়';
  }

  @override
  String statusTotalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countটি ডাউনলোড',
      one: '১টি ডাউনলোড',
    );
    return '$_temp0';
  }

  @override
  String get timeJustNow => 'এইমাত্র';

  @override
  String timeMinutesAgo(int count) {
    return '$count মিনিট আগে';
  }

  @override
  String timeHoursAgo(int count) {
    return '$count ঘণ্টা আগে';
  }

  @override
  String timeDaysAgo(int count) {
    return '$count দিন আগে';
  }

  @override
  String get menuColumnsHeader => 'দৃশ্যমান কলাম';

  @override
  String get sectionStatus => 'অবস্থা';

  @override
  String get optCardStorageTitle => 'সংরক্ষণ';

  @override
  String get optCardStorageSubtitle =>
      'নতুন ডাউনলোডগুলো ডিফল্টভাবে কোথায় সংরক্ষিত হবে তা নির্ধারণ করুন।';

  @override
  String get optCardBehaviorTitle => 'স্টার্টআপ ও আচরণ';

  @override
  String get optCardBehaviorSubtitle =>
      'NovaDrop কীভাবে চালু, বন্ধ ও ব্রাউজার ক্যাপচার নিশ্চিত করবে তা নিয়ন্ত্রণ করুন।';

  @override
  String get optCardSpeedTitle => 'সংযোগ ও গতি';

  @override
  String get optCardSpeedSubtitle =>
      'সমান্তরাল সংযোগ এবং ব্যান্ডউইথ সীমা সামঞ্জস্য করুন।';

  @override
  String get optCardNetworkTitle => 'প্রক্সি ও পরিচয়';

  @override
  String get optCardNetworkSubtitle =>
      'HTTP প্রক্সি রাউটিং এবং ডিফল্ট রিকোয়েস্ট হেডার কনফিগার করুন।';

  @override
  String get optCardTorrentSubtitle =>
      'পিয়ার-টু-পিয়ার পোর্ট, আপলোড সীমা এবং সিডিং নিয়ন্ত্রণ করুন।';

  @override
  String get optCardCaptureTitle => 'ব্রাউজার ক্যাপচার নিয়ম';

  @override
  String get optCardCaptureSubtitle =>
      'ফাইল এক্সটেনশন, ন্যূনতম আকার এবং এড়িয়ে যাওয়ার সাইট নির্ধারণ করুন।';

  @override
  String get optCardSaveToTitle => 'বিভাগ ফোল্ডার';

  @override
  String get optCardSaveToSubtitle =>
      'প্রতিটি ফাইল বিভাগের জন্য গন্তব্য ফোল্ডার কাস্টমাইজ করুন।';

  @override
  String get optCardAppearanceTitle => 'থিম ও ভাষা';

  @override
  String get optCardAppearanceSubtitle =>
      'লাইট বা ডার্ক থিম এবং ইন্টারফেসের ভাষা তাৎক্ষণিকভাবে পরিবর্তন করুন।';

  @override
  String get actionBrowserIntegration => 'ব্রাউজার ইন্টিগ্রেশন...';

  @override
  String get tabBrowser => 'ব্রাউজার';

  @override
  String get dialogBrowserSetupTitle => 'আপনার ব্রাউজার থেকে ডাউনলোড ধরুন';

  @override
  String get dialogBrowserSetupSubtitle =>
      'NovaDrop এক্সটেনশন যোগ করুন যাতে ডাউনলোড ও ভিডিও স্বয়ংক্রিয়ভাবে এখানে খোলে।';

  @override
  String get browserStatusConnected => 'সংযুক্ত';

  @override
  String get browserStatusNotAdded => 'যোগ করা হয়নি';

  @override
  String btnAddToBrowser(String browser) {
    return '$browser-এ যোগ করুন';
  }

  @override
  String get btnSetUpManually => 'ম্যানুয়ালি সেট আপ করুন';

  @override
  String get btnHideSteps => 'ধাপ লুকান';

  @override
  String get btnOpenExtensionsPage => 'এক্সটেনশন পৃষ্ঠা খুলুন';

  @override
  String get browserStepTurnOnDevMode => 'Developer mode চালু করুন';

  @override
  String get btnCopyExtensionPath => 'এক্সটেনশন ফোল্ডারের পাথ কপি করুন';

  @override
  String get btnOpenExtensionFolder => 'এক্সটেনশন ফোল্ডার খুলুন';

  @override
  String get browserStepLoadUnpacked =>
      '\'Load unpacked\'-এ ক্লিক করুন এবং এই ফোল্ডারটি বেছে নিন';

  @override
  String get browserStepLoadTemporary =>
      '\'Load Temporary Add-on\'-এ ক্লিক করুন এবং এই ফোল্ডারের manifest.json বেছে নিন';

  @override
  String get browserWaitingForExtension =>
      'এক্সটেনশনের জন্য অপেক্ষা করা হচ্ছে...';

  @override
  String get browserConnectedTryDownload =>
      'সংযুক্ত! একটি ফাইল ডাউনলোড করে চেষ্টা করুন।';

  @override
  String get btnTestBrowser => 'পরীক্ষা করুন';

  @override
  String get tooltipTestDownloadDisabled =>
      'পরীক্ষার ডাউনলোড লিঙ্ক এখনো কনফিগার করা হয়নি';

  @override
  String get btnRemindMeLater => 'পরে মনে করিয়ে দিন';

  @override
  String get btnDontShowAgain => 'আর দেখাবেন না';

  @override
  String get btnDone => 'সম্পন্ন';

  @override
  String get browserHostMissingWarning =>
      'ব্রাউজার মেসেজিং হোস্ট নিবন্ধন অনুপস্থিত বা পুরানো।';

  @override
  String get btnRepairHost => 'মেরামত করুন';

  @override
  String get btnRepairingHost => 'মেরামত হচ্ছে...';

  @override
  String get browserHostRepaired => 'ব্রাউজার মেসেজিং হোস্ট মেরামত করা হয়েছে।';

  @override
  String get browserNoneDetected =>
      'স্বয়ংক্রিয়ভাবে কোনো সমর্থিত ব্রাউজার শনাক্ত হয়নি।';

  @override
  String get snackExtensionPathCopied =>
      'এক্সটেনশন ফোল্ডারের পাথ ক্লিপবোর্ডে কপি করা হয়েছে';

  @override
  String snackExtensionFolderMissing(String path) {
    return 'এক্সটেনশন ফোল্ডার পাওয়া যায়নি: $path';
  }

  @override
  String get nudgeBrowserNotSetUp => 'ব্রাউজার ইন্টিগ্রেশন সেট আপ করা হয়নি।';

  @override
  String get btnSetUpNow => 'এখনই সেট আপ করুন';

  @override
  String get tooltipDismissBanner => '৭ দিনের জন্য লুকান';

  @override
  String get optCardBrowserCaptureTitle => 'ব্রাউজার ক্যাপচার';

  @override
  String get optCardBrowserCaptureSubtitle =>
      'স্বয়ংক্রিয়ভাবে ব্রাউজার ডাউনলোড ধরুন এবং এক্সটেনশনের সাথে নিয়ম সিঙ্ক করুন।';

  @override
  String get optBrowserCaptureEnabled => 'ব্রাউজার ডাউনলোড ক্যাপচার চালু করুন';

  @override
  String get optBrowserRulesLink =>
      'ফাইলের ধরন ট্যাবে এক্সটেনশন, ন্যূনতম আকার এবং বাদ দেওয়া হোস্ট কনফিগার করুন';

  @override
  String get btnOpenFileTypes => 'ফাইলের ধরন খুলুন';

  @override
  String get optCardBrowsersTitle => 'শনাক্তকৃত ব্রাউজার';

  @override
  String get optCardBrowsersSubtitle =>
      'আপনি যেসব ব্রাউজার ব্যবহার করেন সেগুলোতে NovaDrop এক্সটেনশন সংযুক্ত করুন।';

  @override
  String get btnOpenSetupGuide => 'সেটআপ গাইড';

  @override
  String get tabVideo => 'ভিডিও';

  @override
  String get videoToolsHelperIntro =>
      'ভিডিও ডাউনলোডের জন্য দুটি ছোট সহায়ক টুল প্রয়োজন (yt-dlp এবং ffmpeg, মোট প্রায় ৯০ MB)।';

  @override
  String get btnInstallNow => 'এখনই ইনস্টল করুন';

  @override
  String get btnRetry => 'আবার চেষ্টা করুন';

  @override
  String get btnChooseFileManually => 'ম্যানুয়ালি ফাইল বেছে নিন...';

  @override
  String get videoToolsStateReady => 'প্রস্তুত';

  @override
  String videoToolsStateDownloading(String tool) {
    return '$tool ডাউনলোড হচ্ছে...';
  }

  @override
  String videoToolsStateExtracting(String tool) {
    return '$tool এক্সট্র্যাক্ট হচ্ছে...';
  }

  @override
  String videoToolsStateVerifying(String tool) {
    return '$tool যাচাই হচ্ছে...';
  }

  @override
  String videoToolsProgressLine(String done, String total, String speed) {
    return '$done / $total - $speed';
  }

  @override
  String videoToolsProgressUnknownTotal(String done, String speed) {
    return '$done - $speed';
  }

  @override
  String videoToolsSelectFileTitle(String tool) {
    return '$tool এক্সিকিউটেবল বেছে নিন';
  }

  @override
  String get videoToolsAnalyzeDisabledHint =>
      'ভিডিও বিশ্লেষণ ও ডাউনলোড করতে উপরে yt-dlp এবং ffmpeg ইনস্টল করুন।';

  @override
  String videoToolsPathUpdated(String tool) {
    return '$tool পাথ আপডেট করা হয়েছে।';
  }

  @override
  String get optCardVideoToolsTitle => 'ভিডিও সহায়ক টুল';

  @override
  String get optCardVideoToolsSubtitle =>
      'ভিডিও বিশ্লেষণ ও স্ট্রিম মার্জ করার জন্য yt-dlp এবং ffmpeg পরিচালনা করুন।';

  @override
  String get btnCheckForUpdate => 'আপডেট খুঁজুন';

  @override
  String get btnUpdatingYtDlp => 'আপডেট হচ্ছে...';

  @override
  String get btnRemoveTools => 'টুল মুছে ফেলুন';

  @override
  String get videoToolsRemoveConfirmTitle => 'ভিডিও টুল মুছে ফেলবেন?';

  @override
  String get videoToolsRemoveConfirmBody =>
      'NovaDrop-এর tools ফোল্ডার থেকে yt-dlp এবং ffmpeg মুছে ফেলবেন? আপনি যেকোনো সময় আবার ইনস্টল করতে পারবেন।';

  @override
  String get videoToolsNotInstalled => 'ইনস্টল করা নেই';

  @override
  String videoToolsUpdateResult(String message) {
    return 'yt-dlp: $message';
  }

  @override
  String get aboutThirdPartyTitle => 'তৃতীয়-পক্ষের টুল';

  @override
  String get aboutThirdPartyBody =>
      'ঐচ্ছিক ভিডিও ডাউনলোডের জন্য yt-dlp (The Unlicense) এবং FFmpeg (GPL/LGPL, yt-dlp FFmpeg-Builds দ্বারা নির্মিত) সম্পূর্ণ আলাদা প্রোগ্রাম হিসেবে চালানো হয়। লাইসেন্স ও সোর্সের বিস্তারিত docs/third-party.md ফাইলে দেখুন।';

  @override
  String get captureReadingFileInfo => 'ফাইলের তথ্য পড়া হচ্ছে...';

  @override
  String get captureProbeFailedWarning => 'ফাইলের তথ্য পড়া যায়নি';

  @override
  String get videoReadingInfo => 'ভিডিওর তথ্য পড়া হচ্ছে...';

  @override
  String get tabDownloadStatus => 'ডাউনলোডের অবস্থা';

  @override
  String get tabSpeedLimit => 'গতির সীমা';

  @override
  String get tabWhenFinished => 'সম্পন্ন হলে';

  @override
  String get statusReceivingData => 'ডেটা গ্রহণ করা হচ্ছে';

  @override
  String get metricFileSize => 'ফাইলের আকার';

  @override
  String get metricResumeCapability => 'রিজিউম সুবিধা';

  @override
  String get metricSavingTo => 'সংরক্ষণ অবস্থান';

  @override
  String get metricPeers => 'পিয়ার';

  @override
  String get metricSeeds => 'সিড';

  @override
  String get metricStage => 'ধাপ';

  @override
  String get valueYes => 'হ্যাঁ';

  @override
  String get valueNo => 'না';

  @override
  String get tooltipHideDownloadKeepsRunning => 'ডাউনলোড চলতে থাকবে';

  @override
  String get labelLimitSpeedForDownload => 'এই ডাউনলোডের গতি সীমিত করুন';

  @override
  String get radioShowCompletionDialog => 'সম্পন্ন হওয়ার ডায়ালগ দেখান';

  @override
  String get radioCloseThisWindow => 'এই উইন্ডো বন্ধ করুন';

  @override
  String get checkOpenFileWhenDone => 'ফাইল খুলুন';

  @override
  String get checkOpenFolderWhenDone => 'ফোল্ডার খুলুন';

  @override
  String get footerShowWindowOnStart => 'ডাউনলোড শুরু হলে এই উইন্ডো দেখান';

  @override
  String get progressCompleteHeading => 'ডাউনলোড সম্পন্ন';

  @override
  String get metricTimeTaken => 'সময় লেগেছে';

  @override
  String get metricAverageSpeed => 'গড় গতি';

  @override
  String get progressFailedHeading => 'ডাউনলোড ব্যর্থ হয়েছে';

  @override
  String get progressDaemonNotRunning => 'NovaDrop চালু নেই';

  @override
  String get actionShowProgressWindow => 'অগ্রগতি উইন্ডো দেখান';

  @override
  String get optShowProgressWindow => 'ডাউনলোড শুরু হলে অগ্রগতি উইন্ডো দেখান';

  @override
  String get optShowCompletionDialog => 'সম্পন্ন হওয়ার ডায়ালগ দেখান';

  @override
  String get optKeepProgressStandby =>
      'তাৎক্ষণিক প্রদর্শনের জন্য একটি অগ্রগতি উইন্ডো প্রস্তুত রাখুন';

  @override
  String get optMaxProgressWindows => 'একসাথে সর্বোচ্চ অগ্রগতি উইন্ডো';

  @override
  String get videoStageDownloadingVideo => 'ভিডিও ডাউনলোড হচ্ছে';

  @override
  String get videoStageDownloadingAudio => 'অডিও ডাউনলোড হচ্ছে';

  @override
  String get videoStageMerging => 'ভিডিও ও অডিও একত্রিত হচ্ছে';

  @override
  String get statusPausing => 'বিরতি দেওয়া হচ্ছে...';

  @override
  String get statusCancelling => 'বাতিল করা হচ্ছে...';

  @override
  String get statusCancelled => 'বাতিল';

  @override
  String get statusDiskSlowWaiting => 'ডিস্ক ধীর, অপেক্ষা করা হচ্ছে...';

  @override
  String get bannerDaemonNotResponding => 'NovaDrop ডিমেন সাড়া দিচ্ছে না';

  @override
  String get btnRestartDaemon => 'ডিমেন পুনরায় চালু করুন';

  @override
  String get btnOpenDiagnostics => 'ডায়াগনস্টিকস খুলুন';

  @override
  String get optStartAtLogin => 'লগ ইন করার সময় NovaDrop চালু করুন';

  @override
  String get optUseCustomTitleBar => 'কাস্টম টাইটেল বার ব্যবহার করুন';

  @override
  String get optAssociateMagnetTorrent =>
      'magnet: লিঙ্ক ও .torrent ফাইল যুক্ত করুন';

  @override
  String get optAssociateSuccess =>
      'NovaDrop এখন magnet: লিঙ্ক ও .torrent ফাইলের ডিফল্ট হ্যান্ডলার।';

  @override
  String get optAssociateFailed =>
      'ডিফল্ট হ্যান্ডলার আপডেট করা যায়নি (xdg-mime পাওয়া যায়নি বা ব্যর্থ হয়েছে)।';

  @override
  String get dialogTorrentAllowBodyLinux =>
      'টরেন্ট নেটওয়ার্কের মাধ্যমে সরাসরি অন্য ব্যবহারকারীদের সাথে যুক্ত হয়। ডাউনলোড আটকে থাকলে নিশ্চিত করুন আপনার ফায়ারওয়াল পিয়ার-টু-পিয়ার সংযোগ অনুমোদন করে। এটি আপনি কেবল একবারই দেখবেন।';

  @override
  String get linuxTrayMissingTitle => 'সিস্টেম ট্রে উপলব্ধ নয়';

  @override
  String get linuxTrayMissingBody =>
      'এই ডেস্কটপ সেশনে কোনো সিস্টেম ট্রে হোস্ট পাওয়া যায়নি। উইন্ডো বন্ধ করলে ট্রেতে লুকানোর বদলে NovaDrop বন্ধ হয়ে যাবে। GNOME-এ ট্রে আইকন চালু করতে AppIndicator এবং KStatusNotifierItem Support এক্সটেনশন ইনস্টল ও সক্রিয় করুন।';

  @override
  String linuxBrowserSandboxedNote(String kind) {
    return 'স্যান্ডবক্সড ব্রাউজার ($kind): Snap এবং Flatpak ব্রাউজার হোস্ট বাইনারিতে অ্যাক্সেস সীমিত করে এবং NovaDrop-এর নেটিভ মেসেজিং হোস্টে পৌঁছাতে নাও পারে।';
  }

  @override
  String get linuxAppImageMenuTitle =>
      'অ্যাপ্লিকেশন মেনুতে NovaDrop যোগ করবেন?';

  @override
  String get linuxAppImageMenuBody =>
      'একটি ডেস্কটপ লঞ্চার তৈরি করুন যাতে NovaDrop অ্যাপ্লিকেশন মেনুতে দেখা যায় এবং magnet: লিঙ্ক ও .torrent ফাইল খুলতে পারে।';

  @override
  String get linuxAppImageMenuAdd => 'মেনুতে যোগ করুন';

  @override
  String get linuxAppImageMenuAdded =>
      'NovaDrop আপনার অ্যাপ্লিকেশন মেনুতে যোগ করা হয়েছে।';
}
