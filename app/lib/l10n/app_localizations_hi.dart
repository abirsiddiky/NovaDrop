// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Hindi (`hi`).
class AppLocalizationsHi extends AppLocalizations {
  AppLocalizationsHi([String locale = 'hi']) : super(locale);

  @override
  String get appTitle => 'NovaDrop';

  @override
  String get menuTasks => 'कार्य';

  @override
  String get menuTasksAccel => 'कार्य';

  @override
  String get menuFile => 'फ़ाइल';

  @override
  String get menuFileAccel => 'फ़ाइल';

  @override
  String get menuDownloads => 'डाउनलोड';

  @override
  String get menuDownloadsAccel => 'डाउनलोड';

  @override
  String get menuView => 'दृश्य';

  @override
  String get menuViewAccel => 'दृश्य';

  @override
  String get menuHelp => 'सहायता';

  @override
  String get menuHelpAccel => 'सहायता';

  @override
  String get menuTheme => 'थीम';

  @override
  String get menuLanguage => 'भाषा';

  @override
  String get actionAddUrl => 'URL जोड़ें';

  @override
  String get actionVideo => 'वीडियो';

  @override
  String get actionDownloadVideo => 'वीडियो डाउनलोड करें...';

  @override
  String get actionTorrent => 'टोरेंट';

  @override
  String get actionAddTorrent => 'टोरेंट जोड़ें...';

  @override
  String get actionResume => 'फिर से शुरू करें';

  @override
  String get actionPause => 'रोकें';

  @override
  String get actionStop => 'बंद करें';

  @override
  String get actionStopAll => 'सभी बंद करें';

  @override
  String get actionPauseAll => 'सभी रोकें';

  @override
  String get actionResumeAll => 'सभी शुरू करें';

  @override
  String get actionDelete => 'हटाएं';

  @override
  String get actionDeleteCompleted => 'पूर्ण हटाएं';

  @override
  String get actionOptions => 'विकल्प';

  @override
  String get actionScheduler => 'शेड्यूलर';

  @override
  String get actionStartQueue => 'कतार शुरू करें';

  @override
  String get actionStopQueue => 'कतार रोकें';

  @override
  String get actionOpen => 'खोलें';

  @override
  String get actionOpenFolder => 'फ़ोल्डर खोलें';

  @override
  String get actionRedownload => 'फिर से डाउनलोड करें';

  @override
  String get actionMoveToQueue => 'कतार में ले जाएं';

  @override
  String actionMoveToQueueNamed(String queueName) {
    return 'कतार में ले जाएं: $queueName';
  }

  @override
  String get actionCopyAddress => 'पता कॉपी करें';

  @override
  String get actionProperties => 'गुण';

  @override
  String get actionRefresh => 'रिफ्रेश करें';

  @override
  String get actionExit => 'बाहर निकलें';

  @override
  String get actionAbout => 'NovaDrop के बारे में';

  @override
  String get actionKeyboardShortcuts => 'कीबोर्ड शॉर्टकट';

  @override
  String get categoryAll => 'सभी डाउनलोड';

  @override
  String get categoryCompressed => 'संपीड़ित';

  @override
  String get categoryDocuments => 'दस्तावेज़';

  @override
  String get categoryMusic => 'संगीत';

  @override
  String get categoryPrograms => 'प्रोग्राम';

  @override
  String get categoryVideo => 'वीडियो';

  @override
  String get categoryGeneral => 'सामान्य';

  @override
  String get filterUnfinished => 'अपूर्ण';

  @override
  String get filterFinished => 'पूर्ण';

  @override
  String get sectionCategories => 'श्रेणियाँ';

  @override
  String get sectionQueues => 'कतारें';

  @override
  String get queueMainDefault => 'मुख्य';

  @override
  String sidebarRowSemantics(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count डाउनलोड',
      one: '1 डाउनलोड',
      zero: 'कोई डाउनलोड नहीं',
    );
    return '$label, $_temp0';
  }

  @override
  String get colFileName => 'फ़ाइल नाम';

  @override
  String get colSize => 'आकार';

  @override
  String get colStatus => 'स्थिति';

  @override
  String get colTimeLeft => 'शेष समय';

  @override
  String get colTransferRate => 'स्थानांतरण गति';

  @override
  String get colLastTry => 'अंतिम प्रयास';

  @override
  String get colDescription => 'विवरण';

  @override
  String get emptyDownloadsView => 'इस दृश्य में कोई डाउनलोड नहीं है';

  @override
  String get statusDownloading => 'डाउनलोड हो रहा है';

  @override
  String get statusPaused => 'रुका हुआ';

  @override
  String get statusQueued => 'कतार में';

  @override
  String get statusCompleted => 'पूर्ण';

  @override
  String get statusError => 'त्रुटि';

  @override
  String get statusRunning => 'चल रहा है';

  @override
  String get statusPending => 'लंबित';

  @override
  String get statusDoneShort => 'पूर्ण';

  @override
  String get statusErrorShort => 'त्रुटि';

  @override
  String statusProgressBadge(String percent, String status) {
    return '$percent% $status';
  }

  @override
  String get sizeUnknown => 'अज्ञात';

  @override
  String get statusConnected => 'डेमन जुड़ा हुआ है';

  @override
  String get statusConnecting => 'कनेक्ट हो रहा है';

  @override
  String get statusDisconnected => 'डेमन डिस्कनेक्ट है';

  @override
  String statusRetryHint(String status) {
    return '$status (पुनः प्रयास के लिए क्लिक करें)';
  }

  @override
  String statusActiveTotal(int activeCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      activeCount,
      locale: localeName,
      other: '$activeCount सक्रिय',
      one: '1 सक्रिय',
    );
    String _temp1 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: '$totalCount डाउनलोड',
      one: '1 डाउनलोड',
      zero: '0 डाउनलोड',
    );
    return '$_temp0  |  $_temp1';
  }

  @override
  String statusSpeedLabel(String speed) {
    return 'गति: $speed';
  }

  @override
  String get speedZero => '0 B/s';

  @override
  String btnCancelAction(String action) {
    return '$action रद्द करें';
  }

  @override
  String get snackCopiedUrl => 'URL क्लिपबोर्ड पर कॉपी किया गया';

  @override
  String snackFileNotFound(String path) {
    return 'डिस्क पर फ़ाइल नहीं मिली: $path';
  }

  @override
  String deleteConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count डाउनलोड हटाएं',
      one: 'डाउनलोड हटाएं',
    );
    return '$_temp0';
  }

  @override
  String deleteConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'क्या $count प्रविष्टियों को डाउनलोड सूची से हटाना है?',
      one: 'क्या इस प्रविष्टि को डाउनलोड सूची से हटाना है?',
    );
    return '$_temp0';
  }

  @override
  String get deleteAlsoFromDisk => 'डिस्क से डाउनलोड की गई फ़ाइलें भी हटाएं';

  @override
  String get dialogPropertiesTitle => 'डाउनलोड गुण';

  @override
  String get propFileName => 'फ़ाइल नाम';

  @override
  String get propUrl => 'URL';

  @override
  String get propFinalUrl => 'अंतिम URL';

  @override
  String get propSavedPath => 'सहेजा गया पथ';

  @override
  String get propCategory => 'श्रेणी';

  @override
  String get propQueue => 'कतार';

  @override
  String get propStatus => 'स्थिति';

  @override
  String get propSize => 'आकार';

  @override
  String get propConnections => 'कनेक्शन';

  @override
  String get propCreated => 'बनाया गया';

  @override
  String get propError => 'त्रुटि';

  @override
  String aboutBody(String version) {
    return 'NovaDrop $version\n\nGo डेमन इंजन और Flutter Material 3 इंटरफ़ेस के साथ निर्मित एक निःशुल्क, ओपन-सोर्स मल्टी-सेगमेंट डेस्कटॉप डाउनलोड मैनेजर।';
  }

  @override
  String get dialogShortcutsTitle => 'कीबोर्ड शॉर्टकट';

  @override
  String get shortcutAddUrl => 'URL जोड़ें';

  @override
  String get shortcutPauseResume => 'चयनित को रोकें / फिर से शुरू करें';

  @override
  String get shortcutOpenOrProgress => 'फ़ाइल खोलें / प्रगति संवाद';

  @override
  String get shortcutDeleteSelected => 'चयनित डाउनलोड हटाएं';

  @override
  String get shortcutSelectAll => 'सभी दृश्यमान डाउनलोड चुनें';

  @override
  String get shortcutRefreshList => 'डेमन से सूची रिफ्रेश करें';

  @override
  String get shortcutOpenMenuBar => 'शीर्ष मेनू बार खोलें';

  @override
  String get btnStartNow => 'अभी शुरू करें';

  @override
  String get btnStartDownload => 'डाउनलोड शुरू करें';

  @override
  String get btnDownloadLater => 'बाद में डाउनलोड करें';

  @override
  String get btnCancel => 'रद्द करें';

  @override
  String get btnHide => 'छिपाएं';

  @override
  String get btnSave => 'सहेजें';

  @override
  String get btnClose => 'बंद करें';

  @override
  String get btnBrowse => 'ब्राउज़ करें';

  @override
  String get btnApply => 'लागू करें';

  @override
  String get btnResumeExisting => 'मौजूदा को फिर से शुरू करें';

  @override
  String get btnAddAnyway => 'फिर भी जोड़ें';

  @override
  String get btnNew => 'नया';

  @override
  String get btnLoad => 'लोड करें';

  @override
  String get btnLoading => 'लोड हो रहा है...';

  @override
  String get btnStart => 'शुरू करें';

  @override
  String get btnStarting => 'शुरू हो रहा है...';

  @override
  String get btnAnalyze => 'विश्लेषण करें';

  @override
  String get btnAnalyzing => 'विश्लेषण हो रहा है...';

  @override
  String get btnInstallTools => 'टूल इंस्टॉल करें';

  @override
  String get btnInstalling => 'इंस्टॉल हो रहा है...';

  @override
  String get btnSelectAll => 'सभी चुनें';

  @override
  String get btnClear => 'साफ़ करें';

  @override
  String get btnStartTorrent => 'टोरेंट शुरू करें';

  @override
  String get btnContinue => 'जारी रखें';

  @override
  String get errDaemonNotConnected => 'डेमन जुड़ा नहीं है';

  @override
  String get dialogAddUrlTitle => 'URL जोड़ें';

  @override
  String get labelDownloadUrl => 'डाउनलोड URL';

  @override
  String get labelAddressUrl => 'पता (URL)';

  @override
  String get errEnterUrl => 'एक URL दर्ज करें';

  @override
  String get errEnterValidHttpUrl =>
      'एक मान्य http:// या https:// URL दर्ज करें';

  @override
  String get labelFileName => 'फ़ाइल नाम';

  @override
  String get labelCategory => 'श्रेणी';

  @override
  String get labelSaveTo => 'इसमें सहेजें';

  @override
  String get labelSaveToFolder => 'सहेजने का फ़ोल्डर';

  @override
  String get labelDescription => 'विवरण';

  @override
  String get labelDescriptionOptional => 'विवरण (वैकल्पिक)';

  @override
  String get btnLoginAndHeaders => 'लॉगिन और कस्टम हेडर';

  @override
  String get labelUsername => 'उपयोगकर्ता नाम';

  @override
  String get labelPassword => 'पासवर्ड';

  @override
  String get labelReferer => 'रेफ़रर';

  @override
  String get labelCookie => 'कुकी';

  @override
  String get labelExtraHeaders => 'अतिरिक्त हेडर (प्रति पंक्ति Key: Value)';

  @override
  String get dialogSelectDownloadFolder => 'डाउनलोड फ़ोल्डर चुनें';

  @override
  String get probeInProgress => 'दूरस्थ फ़ाइल की जाँच की जा रही है...';

  @override
  String probeFailed(String error) {
    return 'जाँच विफल: $error';
  }

  @override
  String probeSize(String size) {
    return 'आकार: $size';
  }

  @override
  String probeResumeSupported(String supported) {
    String _temp0 = intl.Intl.selectLogic(supported, {
      'yes': 'हाँ',
      'other': 'नहीं',
    });
    return 'रिज़्यूम समर्थित: $_temp0';
  }

  @override
  String get dialogDuplicateTitle => 'डुप्लिकेट डाउनलोड';

  @override
  String dialogDuplicateBody(String fileName) {
    return '\"$fileName\" के लिए एक अधूरा डाउनलोड पहले से मौजूद है। क्या आप मौजूदा प्रविष्टि को फिर से शुरू करना चाहते हैं या नई प्रति जोड़ना चाहते हैं?';
  }

  @override
  String get dialogCaptureTitle => 'डाउनलोड फ़ाइल जानकारी';

  @override
  String get dialogChooseDownloadFolder => 'डाउनलोड फ़ोल्डर चुनें';

  @override
  String get labelSavePath => 'सहेजने का पथ';

  @override
  String captureDontAskSite(String host) {
    return '$host के लिए फिर न पूछें';
  }

  @override
  String get captureDontAskThisSite => 'इस साइट के लिए फिर न पूछें';

  @override
  String get captureAlwaysStartImmediately => 'हमेशा तुरंत शुरू करें';

  @override
  String get dialogProgressTitle => 'डाउनलोड प्रगति';

  @override
  String get progressDownloadMissing => 'यह डाउनलोड अब सूची में नहीं है।';

  @override
  String get metricStatus => 'स्थिति';

  @override
  String get metricConnections => 'कनेक्शन';

  @override
  String get metricDownloaded => 'डाउनलोड किया गया';

  @override
  String get metricTransferRate => 'स्थानांतरण गति';

  @override
  String get metricTimeLeft => 'शेष समय';

  @override
  String get metricSegments => 'सेगमेंट';

  @override
  String get labelConnectionSegments => 'कनेक्शन सेगमेंट';

  @override
  String get segmentsSingleStream => 'सिंगल स्ट्रीम';

  @override
  String segmentsSliceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count भाग',
      one: '1 भाग',
    );
    return '$_temp0';
  }

  @override
  String segmentsBarSemantics(int count, String percent) {
    return 'सेगमेंट बार $count भाग दिखा रहा है, $percent प्रतिशत पूर्ण';
  }

  @override
  String get labelOpenWhenDone => 'पूर्ण होने पर खोलें';

  @override
  String get labelSpeedLimitKBs => 'गति सीमा (KB/s):';

  @override
  String get semanticsPerDownloadSpeedLimit =>
      'प्रति डाउनलोड गति सीमा किलोबाइट प्रति सेकंड में';

  @override
  String get dialogSchedulerTitle => 'शेड्यूलर';

  @override
  String queueDefaultName(int number) {
    return 'कतार $number';
  }

  @override
  String get errStartTimeFormat =>
      'शुरू समय HH:MM (24-घंटे) या खाली होना चाहिए';

  @override
  String get errStopTimeFormat => 'बंद समय HH:MM (24-घंटे) या खाली होना चाहिए';

  @override
  String get tooltipDeleteQueue => 'कतार हटाएं';

  @override
  String get labelNoQueues => 'कोई कतार उपलब्ध नहीं';

  @override
  String get labelQueueName => 'कतार का नाम';

  @override
  String get labelEnabled => 'सक्षम';

  @override
  String get labelStartTime => 'शुरू समय (HH:MM)';

  @override
  String get labelStopTime => 'बंद समय (HH:MM)';

  @override
  String get labelActiveDays => 'सक्रिय दिन';

  @override
  String get weekdaySun => 'रवि';

  @override
  String get weekdayMon => 'सोम';

  @override
  String get weekdayTue => 'मंगल';

  @override
  String get weekdayWed => 'बुध';

  @override
  String get weekdayThu => 'गुरु';

  @override
  String get weekdayFri => 'शुक्र';

  @override
  String get weekdaySat => 'शनि';

  @override
  String get labelMaxConcurrent => 'अधिकतम समवर्ती डाउनलोड:';

  @override
  String get labelWhenQueueFinishes => 'कतार समाप्त होने पर';

  @override
  String get finishActionNone => 'कुछ न करें';

  @override
  String get finishActionExitApp => 'NovaDrop बंद करें';

  @override
  String get finishActionSleep => 'कंप्यूटर स्लीप करें (60 सेकंड चेतावनी)';

  @override
  String get finishActionHibernate =>
      'कंप्यूटर हाइबरनेट करें (60 सेकंड चेतावनी)';

  @override
  String get finishActionShutdown => 'कंप्यूटर शट डाउन करें (60 सेकंड चेतावनी)';

  @override
  String get btnStartQueueNow => 'कतार अभी शुरू करें';

  @override
  String get btnStopQueue => 'कतार रोकें';

  @override
  String get dialogOptionsTitle => 'विकल्प';

  @override
  String get tabGeneral => 'सामान्य';

  @override
  String get tabConnection => 'कनेक्शन';

  @override
  String get tabFileTypes => 'फ़ाइल प्रकार';

  @override
  String get tabSaveTo => 'सहेजने का स्थान';

  @override
  String get tabAppearance => 'दिखावट';

  @override
  String get dialogSelectFolder => 'फ़ोल्डर चुनें';

  @override
  String get labelDefaultDownloadsFolder => 'डिफ़ॉल्ट डाउनलोड फ़ोल्डर';

  @override
  String get optStartWithWindows => 'Windows के साथ NovaDrop शुरू करें';

  @override
  String get optMinimizeToTray => 'विंडो बंद करने पर सिस्टम ट्रे में छोटा करें';

  @override
  String get optAskBeforeStart =>
      'शुरू करने से पहले डाउनलोड जानकारी संवाद दिखाएं';

  @override
  String get optKeepDaemonRunning => 'UI बंद होने पर पृष्ठभूमि डेमन चालू रखें';

  @override
  String get optDefaultMaxConns => 'प्रति डाउनलोड डिफ़ॉल्ट अधिकतम कनेक्शन:';

  @override
  String get optGlobalSpeedLimit => 'वैश्विक गति सीमा (KB/s, 0 = असीमित)';

  @override
  String get optPerDownloadLimit => 'प्रति डाउनलोड सीमा (KB/s, 0 = असीमित)';

  @override
  String get labelProxy => 'प्रॉक्सी';

  @override
  String get proxyNone => 'कोई प्रॉक्सी नहीं (सीधा)';

  @override
  String get proxySystem => 'सिस्टम प्रॉक्सी उपयोग करें';

  @override
  String get proxyCustom => 'कस्टम प्रॉक्सी';

  @override
  String get labelProxyAddress => 'प्रॉक्सी पता (host:port)';

  @override
  String get labelDefaultUserAgent => 'डिफ़ॉल्ट User-Agent';

  @override
  String get sectionBitTorrent => 'BitTorrent सेटिंग्स';

  @override
  String get optTorrentEnabled => 'BitTorrent डाउनलोड सक्षम करें';

  @override
  String get errTorrentsDisabled =>
      'विकल्पों में BitTorrent डाउनलोड अक्षम हैं।';

  @override
  String get dialogTorrentAllowTitle => 'टोरेंट कनेक्शन की अनुमति दें?';

  @override
  String get dialogTorrentAllowBody =>
      'टोरेंट सीधे अन्य लोगों से जुड़ते हैं। Windows आपसे फ़ायरवॉल के माध्यम से NovaDrop को अनुमति देने के लिए कह सकता है। \'Private networks\' (घर या कार्यस्थल) चुनें। आप यह संदेश केवल एक बार देखेंगे।';

  @override
  String get optTorrentListenPort => 'लिसन पोर्ट (0 = यादृच्छिक)';

  @override
  String get optTorrentUploadLimit => 'अपलोड सीमा (KB/s, 0 = असीमित)';

  @override
  String get optSeedAfterFinish =>
      'पूर्ण होने के बाद अनुपात या समय सीमा तक सीड करें';

  @override
  String get optStopAtRatio => 'अनुपात पर रुकें';

  @override
  String get optStopAfterMinutes => 'मिनट बाद रुकें (0 = कोई नहीं)';

  @override
  String get optCapturedExtensions =>
      'कैप्चर किए गए फ़ाइल एक्सटेंशन (अल्पविराम से अलग)';

  @override
  String get optMinCaptureSize => 'कैप्चर के लिए न्यूनतम फ़ाइल आकार (KB)';

  @override
  String get optExcludedHosts => 'अपवर्जित होस्ट (प्रति पंक्ति एक)';

  @override
  String hintDefaultCategoryFolder(String category) {
    return 'डिफ़ॉल्ट ($category उपफ़ोल्डर)';
  }

  @override
  String get themeSystem => 'सिस्टम';

  @override
  String get themeFollowSystem => 'सिस्टम का अनुसरण करें';

  @override
  String get themeLight => 'हल्का';

  @override
  String get themeDark => 'गहरा';

  @override
  String get dialogVideoTitle => 'वीडियो डाउनलोड करें';

  @override
  String get errValidVideoUrl =>
      'एक मान्य http:// या https:// वीडियो पृष्ठ URL दर्ज करें';

  @override
  String get dialogSelectVideoFolder => 'वीडियो सहेजने का फ़ोल्डर चुनें';

  @override
  String videoToolsMissing(String tools) {
    return 'बाहरी वीडियो टूल अनुपलब्ध हैं ($tools)।';
  }

  @override
  String get labelVideoPageUrl => 'वीडियो पृष्ठ URL';

  @override
  String get videoUntitled => 'शीर्षकहीन वीडियो';

  @override
  String videoFormatsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count गुणवत्ता विकल्प मिले',
      one: '1 गुणवत्ता विकल्प मिला',
    );
    return '$_temp0';
  }

  @override
  String get labelFormatQuality => 'फ़ॉर्मेट / गुणवत्ता';

  @override
  String get labelSaveFolder => 'सहेजने का फ़ोल्डर';

  @override
  String get dialogAddTorrentTitle => 'टोरेंट जोड़ें';

  @override
  String get errValidMagnetOrTorrent =>
      'एक मान्य magnet:? URI दर्ज करें या .torrent फ़ाइल चुनें';

  @override
  String get dialogSelectTorrentFile => '.torrent फ़ाइल चुनें';

  @override
  String get dialogSelectDestFolder => 'गंतव्य फ़ोल्डर चुनें';

  @override
  String get errSelectAtLeastOneFile =>
      'डाउनलोड करने के लिए कम से कम एक फ़ाइल चुनें';

  @override
  String get labelMagnetUri => 'मैग्नेट URI';

  @override
  String get labelMagnetLink => 'मैग्नेट लिंक';

  @override
  String get btnTorrentFile => '.torrent...';

  @override
  String torrentSelectedSize(String size) {
    return 'चयनित: $size';
  }

  @override
  String torrentPeersSummary(int peers, int seeds) {
    return 'पीयर: $peers (सीड: $seeds)';
  }

  @override
  String torrentDownSpeed(String speed) {
    return 'डाउन: $speed';
  }

  @override
  String torrentUpSpeed(String speed) {
    return 'अप: $speed';
  }

  @override
  String torrentRatio(String ratio) {
    return 'अनुपात: $ratio';
  }

  @override
  String get tabFiles => 'फ़ाइलें';

  @override
  String get tabPeers => 'पीयर';

  @override
  String get tabTrackers => 'ट्रैकर';

  @override
  String get torrentNoFiles => 'कोई फ़ाइल नहीं';

  @override
  String get torrentNoPeers => 'कोई सक्रिय पीयर जुड़ा नहीं है';

  @override
  String get torrentUnknownClient => 'अज्ञात क्लाइंट';

  @override
  String get torrentNoTrackers => 'कोई ट्रैकर नहीं (केवल DHT / PEX)';

  @override
  String get trayShowApp => 'NovaDrop दिखाएं';

  @override
  String get traySpeedLimit => 'गति सीमा';

  @override
  String get trayUnlimited => 'असीमित';

  @override
  String get dialogLanguagePickerTitle => 'अपनी भाषा चुनें';

  @override
  String get dialogLanguagePickerSubtitle =>
      'NovaDrop के लिए इंटरफ़ेस भाषा चुनें। आप इसे विकल्पों में कभी भी बदल सकते हैं।';

  @override
  String get langMachineNote =>
      'अंग्रेज़ी के अलावा अन्य अनुवाद मशीन-सहायता प्राप्त हैं और मूल भाषियों की समीक्षा का स्वागत है।';

  @override
  String get emptyDownloadsTitle => 'अभी तक कोई डाउनलोड नहीं';

  @override
  String get emptyDownloadsSubtitle =>
      'शुरू करने के लिए लिंक पेस्ट करें या URL जोड़ें पर क्लिक करें';

  @override
  String get btnPasteFromClipboard => 'क्लिपबोर्ड से पेस्ट करें';

  @override
  String get snackClipboardNoUrl => 'क्लिपबोर्ड में कोई मान्य लिंक नहीं मिला';

  @override
  String get dropZoneTitle => 'डाउनलोड करने के लिए यहाँ छोड़ें';

  @override
  String get dropZoneSubtitle =>
      'विंडो पर कहीं भी .torrent फ़ाइल या लिंक छोड़ें';

  @override
  String get tooltipMinimize => 'मिनीमाइज़';

  @override
  String get tooltipMaximize => 'मैक्सिमाइज़';

  @override
  String get tooltipRestore => 'पुनर्स्थापित करें';

  @override
  String get tooltipClose => 'बंद करें';

  @override
  String get tooltipCollapseSidebar => 'साइडबार संक्षिप्त करें';

  @override
  String get tooltipExpandSidebar => 'साइडबार विस्तृत करें';

  @override
  String get statusChipConnected => 'कनेक्टेड';

  @override
  String get statusChipConnecting => 'कनेक्ट हो रहा है...';

  @override
  String get statusChipOffline => 'ऑफ़लाइन — पुनः प्रयास के लिए क्लिक करें';

  @override
  String statusActiveCount(int count) {
    return '$count सक्रिय';
  }

  @override
  String statusTotalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count डाउनलोड',
      one: '1 डाउनलोड',
    );
    return '$_temp0';
  }

  @override
  String get timeJustNow => 'अभी';

  @override
  String timeMinutesAgo(int count) {
    return '$count मि पहले';
  }

  @override
  String timeHoursAgo(int count) {
    return '$count घं पहले';
  }

  @override
  String timeDaysAgo(int count) {
    return '$count दि पहले';
  }

  @override
  String get menuColumnsHeader => 'दिखाई देने वाले कॉलम';

  @override
  String get sectionStatus => 'स्थिति';

  @override
  String get optCardStorageTitle => 'संग्रहण';

  @override
  String get optCardStorageSubtitle =>
      'चुनें कि नए डाउनलोड डिफ़ॉल्ट रूप से कहाँ सहेजे जाएं।';

  @override
  String get optCardBehaviorTitle => 'स्टार्टअप और व्यवहार';

  @override
  String get optCardBehaviorSubtitle =>
      'नियंत्रित करें कि NovaDrop कैसे शुरू, बंद और ब्राउज़र कैप्चर की पुष्टि करता है।';

  @override
  String get optCardSpeedTitle => 'कनेक्शन और गति';

  @override
  String get optCardSpeedSubtitle =>
      'समानांतर कनेक्शन और बैंडविड्थ सीमा समायोजित करें।';

  @override
  String get optCardNetworkTitle => 'प्रॉक्सी और पहचान';

  @override
  String get optCardNetworkSubtitle =>
      'HTTP प्रॉक्सी रूटिंग और डिफ़ॉल्ट अनुरोध हेडर कॉन्फ़िगर करें।';

  @override
  String get optCardTorrentSubtitle =>
      'पीयर-टू-पीयर पोर्ट, अपलोड सीमा और सीडिंग सीमाएं प्रबंधित करें।';

  @override
  String get optCardCaptureTitle => 'ब्राउज़र कैप्चर नियम';

  @override
  String get optCardCaptureSubtitle =>
      'फ़ाइल एक्सटेंशन, न्यूनतम आकार और छोड़ी जाने वाली साइटें सेट करें।';

  @override
  String get optCardSaveToTitle => 'श्रेणी फ़ोल्डर';

  @override
  String get optCardSaveToSubtitle =>
      'प्रत्येक फ़ाइल प्रकार श्रेणी के लिए गंतव्य फ़ोल्डर बदलें।';

  @override
  String get optCardAppearanceTitle => 'थीम और भाषा';

  @override
  String get optCardAppearanceSubtitle =>
      'लाइट या डार्क थीम और इंटरफ़ेस भाषा तुरंत बदलें।';

  @override
  String get actionBrowserIntegration => 'ब्राउज़र एकीकरण...';

  @override
  String get tabBrowser => 'ब्राउज़र';

  @override
  String get dialogBrowserSetupTitle => 'अपने ब्राउज़र से डाउनलोड पकड़ें';

  @override
  String get dialogBrowserSetupSubtitle =>
      'NovaDrop एक्सटेंशन जोड़ें ताकि डाउनलोड और वीडियो अपने आप यहाँ खुलें।';

  @override
  String get browserStatusConnected => 'कनेक्टेड';

  @override
  String get browserStatusNotAdded => 'जोड़ा नहीं गया';

  @override
  String btnAddToBrowser(String browser) {
    return '$browser में जोड़ें';
  }

  @override
  String get btnSetUpManually => 'मैन्युअल रूप से सेटअप करें';

  @override
  String get btnHideSteps => 'चरण छिपाएं';

  @override
  String get btnOpenExtensionsPage => 'एक्सटेंशन पेज खोलें';

  @override
  String get browserStepTurnOnDevMode => 'Developer mode चालू करें';

  @override
  String get btnCopyExtensionPath => 'एक्सटेंशन फ़ोल्डर पाथ कॉपी करें';

  @override
  String get btnOpenExtensionFolder => 'एक्सटेंशन फ़ोल्डर खोलें';

  @override
  String get browserStepLoadUnpacked =>
      '\'Load unpacked\' पर क्लिक करें और इस फ़ोल्डर को चुनें';

  @override
  String get browserStepLoadTemporary =>
      '\'Load Temporary Add-on\' पर क्लिक करें और इस फ़ोल्डर में manifest.json चुनें';

  @override
  String get browserWaitingForExtension =>
      'एक्सटेंशन की प्रतीक्षा की जा रही है...';

  @override
  String get browserConnectedTryDownload =>
      'कनेक्ट हो गया! कोई फ़ाइल डाउनलोड करके देखें।';

  @override
  String get btnTestBrowser => 'टेस्ट करें';

  @override
  String get tooltipTestDownloadDisabled =>
      'टेस्ट डाउनलोड लिंक अभी कॉन्फ़िगर नहीं है';

  @override
  String get btnRemindMeLater => 'बाद में याद दिलाएं';

  @override
  String get btnDontShowAgain => 'दोबारा न दिखाएं';

  @override
  String get btnDone => 'पूर्ण';

  @override
  String get browserHostMissingWarning =>
      'ब्राउज़र मैसेजिंग होस्ट पंजीकरण गायब या पुराना है।';

  @override
  String get btnRepairHost => 'सुधारें';

  @override
  String get btnRepairingHost => 'सुधारा जा रहा है...';

  @override
  String get browserHostRepaired =>
      'ब्राउज़र मैसेजिंग होस्ट ठीक कर दिया गया है।';

  @override
  String get browserNoneDetected =>
      'कोई समर्थित ब्राउज़र स्वचालित रूप से नहीं मिला।';

  @override
  String get snackExtensionPathCopied =>
      'एक्सटेंशन फ़ोल्डर पाथ क्लिपबोर्ड पर कॉपी हो गया';

  @override
  String snackExtensionFolderMissing(String path) {
    return 'एक्सटेंशन फ़ोल्डर नहीं मिला: $path';
  }

  @override
  String get nudgeBrowserNotSetUp => 'ब्राउज़र एकीकरण सेटअप नहीं है।';

  @override
  String get btnSetUpNow => 'अभी सेटअप करें';

  @override
  String get tooltipDismissBanner => '7 दिनों के लिए छिपाएं';

  @override
  String get optCardBrowserCaptureTitle => 'ब्राउज़र कैप्चर';

  @override
  String get optCardBrowserCaptureSubtitle =>
      'ब्राउज़र डाउनलोड स्वतः पकड़ें और एक्सटेंशन के साथ नियम सिंक करें।';

  @override
  String get optBrowserCaptureEnabled => 'ब्राउज़र डाउनलोड कैप्चर सक्षम करें';

  @override
  String get optBrowserRulesLink =>
      'फ़ाइल प्रकार टैब में एक्सटेंशन, न्यूनतम आकार और बहिष्कृत होस्ट कॉन्फ़िगर करें';

  @override
  String get btnOpenFileTypes => 'फ़ाइल प्रकार खोलें';

  @override
  String get optCardBrowsersTitle => 'पाए गए ब्राउज़र';

  @override
  String get optCardBrowsersSubtitle =>
      'अपने प्रत्येक ब्राउज़र में NovaDrop एक्सटेंशन कनेक्ट करें।';

  @override
  String get btnOpenSetupGuide => 'सेटअप गाइड';

  @override
  String get tabVideo => 'वीडियो';

  @override
  String get videoToolsHelperIntro =>
      'वीडियो डाउनलोड के लिए दो छोटे सहायक टूल आवश्यक हैं (yt-dlp और ffmpeg, कुल लगभग 90 MB)।';

  @override
  String get btnInstallNow => 'अभी इंस्टॉल करें';

  @override
  String get btnRetry => 'पुनः प्रयास करें';

  @override
  String get btnChooseFileManually => 'मैन्युअल रूप से फ़ाइल चुनें...';

  @override
  String get videoToolsStateReady => 'तैयार';

  @override
  String videoToolsStateDownloading(String tool) {
    return '$tool डाउनलोड हो रहा है...';
  }

  @override
  String videoToolsStateExtracting(String tool) {
    return '$tool एक्सट्रैक्ट हो रहा है...';
  }

  @override
  String videoToolsStateVerifying(String tool) {
    return '$tool सत्यापित हो रहा है...';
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
    return '$tool निष्पादन फ़ाइल चुनें';
  }

  @override
  String get videoToolsAnalyzeDisabledHint =>
      'वीडियो विश्लेषण और डाउनलोड के लिए ऊपर yt-dlp और ffmpeg इंस्टॉल करें।';

  @override
  String videoToolsPathUpdated(String tool) {
    return '$tool पाथ अपडेट किया गया।';
  }

  @override
  String get optCardVideoToolsTitle => 'वीडियो सहायक टूल';

  @override
  String get optCardVideoToolsSubtitle =>
      'वीडियो विश्लेषण और स्ट्रीम मर्ज करने के लिए yt-dlp और ffmpeg प्रबंधित करें।';

  @override
  String get btnCheckForUpdate => 'अपडेट जांचें';

  @override
  String get btnUpdatingYtDlp => 'अपडेट हो रहा है...';

  @override
  String get btnRemoveTools => 'टूल हटाएं';

  @override
  String get videoToolsRemoveConfirmTitle => 'वीडियो टूल हटाएं?';

  @override
  String get videoToolsRemoveConfirmBody =>
      'NovaDrop के tools फ़ोल्डर से yt-dlp और ffmpeg हटाएं? आप इन्हें कभी भी फिर से इंस्टॉल कर सकते हैं।';

  @override
  String get videoToolsNotInstalled => 'इंस्टॉल नहीं है';

  @override
  String videoToolsUpdateResult(String message) {
    return 'yt-dlp: $message';
  }

  @override
  String get aboutThirdPartyTitle => 'तृतीय-पक्ष टूल';

  @override
  String get aboutThirdPartyBody =>
      'वैकल्पिक वीडियो डाउनलोड yt-dlp (The Unlicense) और FFmpeg (GPL/LGPL, yt-dlp FFmpeg-Builds द्वारा निर्मित) का उपयोग करते हैं, जिन्हें केवल अलग प्रोग्राम के रूप में चलाया जाता है। पूर्ण लाइसेंस और स्रोत विवरण के लिए docs/third-party.md देखें।';

  @override
  String get captureReadingFileInfo => 'फ़ाइल की जानकारी पढ़ी जा रही है...';

  @override
  String get captureProbeFailedWarning => 'फ़ाइल की जानकारी नहीं पढ़ी जा सकी';

  @override
  String get videoReadingInfo => 'वीडियो की जानकारी पढ़ी जा रही है...';

  @override
  String get tabDownloadStatus => 'डाउनलोड स्थिति';

  @override
  String get tabSpeedLimit => 'गति सीमा';

  @override
  String get tabWhenFinished => 'पूर्ण होने पर';

  @override
  String get statusReceivingData => 'डेटा प्राप्त हो रहा है';

  @override
  String get metricFileSize => 'फ़ाइल आकार';

  @override
  String get metricResumeCapability => 'फिर से शुरू करने की क्षमता';

  @override
  String get metricSavingTo => 'सहेजने का स्थान';

  @override
  String get metricPeers => 'पीयर्स';

  @override
  String get metricSeeds => 'सीड्स';

  @override
  String get metricStage => 'चरण';

  @override
  String get valueYes => 'हाँ';

  @override
  String get valueNo => 'नहीं';

  @override
  String get tooltipHideDownloadKeepsRunning => 'डाउनलोड चलता रहेगा';

  @override
  String get labelLimitSpeedForDownload => 'इस डाउनलोड की गति सीमित करें';

  @override
  String get radioShowCompletionDialog => 'पूर्ण होने का संवाद दिखाएं';

  @override
  String get radioCloseThisWindow => 'यह विंडो बंद करें';

  @override
  String get checkOpenFileWhenDone => 'फ़ाइल खोलें';

  @override
  String get checkOpenFolderWhenDone => 'फ़ोल्डर खोलें';

  @override
  String get footerShowWindowOnStart => 'डाउनलोड शुरू होने पर यह विंडो दिखाएं';

  @override
  String get progressCompleteHeading => 'डाउनलोड पूर्ण';

  @override
  String get metricTimeTaken => 'लगा समय';

  @override
  String get metricAverageSpeed => 'औसत गति';

  @override
  String get progressFailedHeading => 'डाउनलोड विफल';

  @override
  String get progressDaemonNotRunning => 'NovaDrop चल नहीं रहा है';

  @override
  String get actionShowProgressWindow => 'प्रगति विंडो दिखाएं';

  @override
  String get optShowProgressWindow =>
      'डाउनलोड शुरू होने पर प्रगति विंडो दिखाएं';

  @override
  String get optShowCompletionDialog => 'पूर्ण होने का संवाद दिखाएं';

  @override
  String get optKeepProgressStandby =>
      'तुरंत दिखाने के लिए एक प्रगति विंडो तैयार रखें';

  @override
  String get optMaxProgressWindows => 'एक साथ अधिकतम प्रगति विंडो';

  @override
  String get videoStageDownloadingVideo => 'वीडियो डाउनलोड हो रहा है';

  @override
  String get videoStageDownloadingAudio => 'ऑडियो डाउनलोड हो रहा है';

  @override
  String get videoStageMerging => 'वीडियो और ऑडियो मर्ज हो रहे हैं';

  @override
  String get statusPausing => 'रोका जा रहा है...';

  @override
  String get statusCancelling => 'रद्द किया जा रहा है...';

  @override
  String get statusCancelled => 'रद्द किया गया';

  @override
  String get statusDiskSlowWaiting => 'डिस्क धीमी है, प्रतीक्षा कर रहा है...';

  @override
  String get bannerDaemonNotResponding => 'NovaDrop डेमन जवाब नहीं दे रहा है';

  @override
  String get btnRestartDaemon => 'डेमन पुनरारंभ करें';

  @override
  String get btnOpenDiagnostics => 'डायग्नोस्टिक्स खोलें';

  @override
  String get optStartAtLogin => 'लॉग इन करते समय NovaDrop शुरू करें';

  @override
  String get optUseCustomTitleBar => 'कस्टम टाइटल बार का उपयोग करें';

  @override
  String get optAssociateMagnetTorrent =>
      'magnet: लिंक और .torrent फ़ाइलें संबद्ध करें';

  @override
  String get optAssociateSuccess =>
      'NovaDrop अब magnet: लिंक और .torrent फ़ाइलों के लिए डिफ़ॉल्ट हैंडलर है।';

  @override
  String get optAssociateFailed =>
      'डिफ़ॉल्ट हैंडलर अपडेट नहीं हो सके (xdg-mime अनुपलब्ध या विफल)।';

  @override
  String get dialogTorrentAllowBodyLinux =>
      'टोरेंट नेटवर्क पर सीधे अन्य लोगों से जुड़ते हैं। यदि डाउनलोड रुक जाएं तो सुनिश्चित करें कि आपका फ़ायरवॉल पीयर-टू-पीयर कनेक्शन की अनुमति देता है। यह संदेश केवल एक बार दिखता है।';

  @override
  String get linuxTrayMissingTitle => 'सिस्टम ट्रे उपलब्ध नहीं है';

  @override
  String get linuxTrayMissingBody =>
      'इस डेस्कटॉप सत्र में कोई सिस्टम ट्रे होस्ट नहीं मिला। विंडो बंद करने पर NovaDrop ट्रे में छिपने के बजाय बंद हो जाएगा। GNOME पर ट्रे आइकन सक्षम करने के लिए AppIndicator और KStatusNotifierItem Support एक्सटेंशन इंस्टॉल और सक्षम करें।';

  @override
  String linuxBrowserSandboxedNote(String kind) {
    return 'सैंडबॉक्स ब्राउज़र ($kind): Snap और Flatpak ब्राउज़र होस्ट प्रोग्राम तक पहुंच सीमित करते हैं और NovaDrop के नेटिव मैसेजिंग होस्ट तक नहीं पहुंच पाते हैं।';
  }

  @override
  String get linuxAppImageMenuTitle =>
      'क्या एप्लिकेशन मेनू में NovaDrop जोड़ें?';

  @override
  String get linuxAppImageMenuBody =>
      'एक डेस्कटॉप लॉन्चर बनाएं ताकि NovaDrop एप्लिकेशन मेनू में दिखे और magnet: लिंक व .torrent फ़ाइलें खोल सके।';

  @override
  String get linuxAppImageMenuAdd => 'मेनू में जोड़ें';

  @override
  String get linuxAppImageMenuAdded =>
      'NovaDrop को आपके एप्लिकेशन मेनू में जोड़ दिया गया है।';
}
