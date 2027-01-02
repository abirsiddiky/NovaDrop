// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appTitle => 'NovaDrop';

  @override
  String get menuTasks => 'المهام';

  @override
  String get menuTasksAccel => 'المهام';

  @override
  String get menuFile => 'ملف';

  @override
  String get menuFileAccel => 'ملف';

  @override
  String get menuDownloads => 'التنزيلات';

  @override
  String get menuDownloadsAccel => 'التنزيلات';

  @override
  String get menuView => 'عرض';

  @override
  String get menuViewAccel => 'عرض';

  @override
  String get menuHelp => 'مساعدة';

  @override
  String get menuHelpAccel => 'مساعدة';

  @override
  String get menuTheme => 'المظهر';

  @override
  String get menuLanguage => 'اللغة';

  @override
  String get actionAddUrl => 'إضافة رابط';

  @override
  String get actionVideo => 'فيديو';

  @override
  String get actionDownloadVideo => 'تنزيل فيديو...';

  @override
  String get actionTorrent => 'تورنت';

  @override
  String get actionAddTorrent => 'إضافة تورنت...';

  @override
  String get actionResume => 'استئناف';

  @override
  String get actionPause => 'إيقاف مؤقت';

  @override
  String get actionStop => 'إيقاف';

  @override
  String get actionStopAll => 'إيقاف الكل';

  @override
  String get actionPauseAll => 'إيقاف الكل مؤقتاً';

  @override
  String get actionResumeAll => 'استئناف الكل';

  @override
  String get actionDelete => 'حذف';

  @override
  String get actionDeleteCompleted => 'حذف المكتمل';

  @override
  String get actionOptions => 'خيارات';

  @override
  String get actionScheduler => 'المجدول';

  @override
  String get actionStartQueue => 'بدء القائمة';

  @override
  String get actionStopQueue => 'إيقاف القائمة';

  @override
  String get actionOpen => 'فتح';

  @override
  String get actionOpenFolder => 'فتح المجلد';

  @override
  String get actionRedownload => 'إعادة التنزيل';

  @override
  String get actionMoveToQueue => 'نقل إلى قائمة';

  @override
  String actionMoveToQueueNamed(String queueName) {
    return 'نقل إلى القائمة: $queueName';
  }

  @override
  String get actionCopyAddress => 'نسخ الرابط';

  @override
  String get actionProperties => 'الخصائص';

  @override
  String get actionRefresh => 'تحديث';

  @override
  String get actionExit => 'خروج';

  @override
  String get actionAbout => 'حول NovaDrop';

  @override
  String get actionKeyboardShortcuts => 'اختصارات لوحة المفاتيح';

  @override
  String get categoryAll => 'كل التنزيلات';

  @override
  String get categoryCompressed => 'ملفات مضغوطة';

  @override
  String get categoryDocuments => 'مستندات';

  @override
  String get categoryMusic => 'موسيقى';

  @override
  String get categoryPrograms => 'برامج';

  @override
  String get categoryVideo => 'فيديو';

  @override
  String get categoryGeneral => 'عام';

  @override
  String get filterUnfinished => 'غير مكتمل';

  @override
  String get filterFinished => 'مكتمل';

  @override
  String get sectionCategories => 'الفئات';

  @override
  String get sectionQueues => 'قوائم الانتظار';

  @override
  String get queueMainDefault => 'الرئيسية';

  @override
  String sidebarRowSemantics(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تنزيلات',
      two: 'تنزيلان',
      one: 'تنزيل واحد',
      zero: 'لا توجد تنزيلات',
    );
    return '$label، $_temp0';
  }

  @override
  String get colFileName => 'اسم الملف';

  @override
  String get colSize => 'الحجم';

  @override
  String get colStatus => 'الحالة';

  @override
  String get colTimeLeft => 'الوقت المتبقي';

  @override
  String get colTransferRate => 'سرعة النقل';

  @override
  String get colLastTry => 'آخر محاولة';

  @override
  String get colDescription => 'الوصف';

  @override
  String get emptyDownloadsView => 'لا توجد تنزيلات في هذا العرض';

  @override
  String get statusDownloading => 'جارٍ التنزيل';

  @override
  String get statusPaused => 'متوقف مؤقتاً';

  @override
  String get statusQueued => 'في الانتظار';

  @override
  String get statusCompleted => 'مكتمل';

  @override
  String get statusError => 'خطأ';

  @override
  String get statusRunning => 'قيد التشغيل';

  @override
  String get statusPending => 'معلق';

  @override
  String get statusDoneShort => 'تم';

  @override
  String get statusErrorShort => 'خطأ';

  @override
  String statusProgressBadge(String percent, String status) {
    return '$percent% $status';
  }

  @override
  String get sizeUnknown => 'غير معروف';

  @override
  String get statusConnected => 'الخدمة متصلة';

  @override
  String get statusConnecting => 'جارٍ الاتصال';

  @override
  String get statusDisconnected => 'الخدمة غير متصلة';

  @override
  String statusRetryHint(String status) {
    return '$status (انقر لإعادة المحاولة)';
  }

  @override
  String statusActiveTotal(int activeCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      activeCount,
      locale: localeName,
      other: '$activeCount نشط',
      one: '1 نشط',
    );
    String _temp1 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: '$totalCount تنزيلات',
      one: 'تنزيل واحد',
      zero: '0 تنزيلات',
    );
    return '$_temp0  |  $_temp1';
  }

  @override
  String statusSpeedLabel(String speed) {
    return 'السرعة: $speed';
  }

  @override
  String get speedZero => '0 B/s';

  @override
  String btnCancelAction(String action) {
    return 'إلغاء $action';
  }

  @override
  String get snackCopiedUrl => 'تم نسخ الرابط إلى الحافظة';

  @override
  String snackFileNotFound(String path) {
    return 'الملف غير موجود على القرص: $path';
  }

  @override
  String deleteConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'حذف $count تنزيلات',
      one: 'حذف التنزيل',
    );
    return '$_temp0';
  }

  @override
  String deleteConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'هل تريد إزالة $count عناصر من قائمة التنزيلات؟',
      one: 'هل تريد إزالة هذا العنصر من قائمة التنزيلات؟',
    );
    return '$_temp0';
  }

  @override
  String get deleteAlsoFromDisk => 'حذف الملفات المنزلة من القرص أيضاً';

  @override
  String get dialogPropertiesTitle => 'خصائص التنزيل';

  @override
  String get propFileName => 'اسم الملف';

  @override
  String get propUrl => 'الرابط';

  @override
  String get propFinalUrl => 'الرابط النهائي';

  @override
  String get propSavedPath => 'مسار الحفظ';

  @override
  String get propCategory => 'الفئة';

  @override
  String get propQueue => 'القائمة';

  @override
  String get propStatus => 'الحالة';

  @override
  String get propSize => 'الحجم';

  @override
  String get propConnections => 'الاتصالات';

  @override
  String get propCreated => 'تاريخ الإنشاء';

  @override
  String get propError => 'الخطأ';

  @override
  String aboutBody(String version) {
    return 'NovaDrop $version\n\nمدير تنزيلات سطح مكتب مجاني ومفتوح المصدر متعدد الأجزاء مبني بمحرك Go وواجهة Flutter Material 3.';
  }

  @override
  String get dialogShortcutsTitle => 'اختصارات لوحة المفاتيح';

  @override
  String get shortcutAddUrl => 'إضافة رابط';

  @override
  String get shortcutPauseResume => 'إيقاف مؤقت / استئناف المحدد';

  @override
  String get shortcutOpenOrProgress => 'فتح الملف / نافذة التقدم';

  @override
  String get shortcutDeleteSelected => 'حذف التنزيلات المحددة';

  @override
  String get shortcutSelectAll => 'تحديد جميع التنزيلات الظاهرة';

  @override
  String get shortcutRefreshList => 'تحديث القائمة من الخدمة';

  @override
  String get shortcutOpenMenuBar => 'فتح شريط القوائم العلوي';

  @override
  String get btnStartNow => 'ابدأ الآن';

  @override
  String get btnStartDownload => 'بدء التنزيل';

  @override
  String get btnDownloadLater => 'تنزيل لاحقاً';

  @override
  String get btnCancel => 'إلغاء';

  @override
  String get btnHide => 'إخفاء';

  @override
  String get btnSave => 'حفظ';

  @override
  String get btnClose => 'إغلاق';

  @override
  String get btnBrowse => 'استعراض';

  @override
  String get btnApply => 'تطبيق';

  @override
  String get btnResumeExisting => 'استئناف الموجود';

  @override
  String get btnAddAnyway => 'إضافة على أي حال';

  @override
  String get btnNew => 'جديد';

  @override
  String get btnLoad => 'تحميل';

  @override
  String get btnLoading => 'جارٍ التحميل...';

  @override
  String get btnStart => 'بدء';

  @override
  String get btnStarting => 'جارٍ البدء...';

  @override
  String get btnAnalyze => 'تحليل';

  @override
  String get btnAnalyzing => 'جارٍ التحليل...';

  @override
  String get btnInstallTools => 'تثبيت الأدوات';

  @override
  String get btnInstalling => 'جارٍ التثبيت...';

  @override
  String get btnSelectAll => 'تحديد الكل';

  @override
  String get btnClear => 'مسح';

  @override
  String get btnStartTorrent => 'بدء التورنت';

  @override
  String get btnContinue => 'متابعة';

  @override
  String get errDaemonNotConnected => 'الخدمة غير متصلة';

  @override
  String get dialogAddUrlTitle => 'إضافة رابط';

  @override
  String get labelDownloadUrl => 'رابط التنزيل';

  @override
  String get labelAddressUrl => 'العنوان (URL)';

  @override
  String get errEnterUrl => 'أدخل رابطاً';

  @override
  String get errEnterValidHttpUrl => 'أدخل رابط http:// أو https:// صالحاً';

  @override
  String get labelFileName => 'اسم الملف';

  @override
  String get labelCategory => 'الفئة';

  @override
  String get labelSaveTo => 'الحفظ في';

  @override
  String get labelSaveToFolder => 'مجلد الحفظ';

  @override
  String get labelDescription => 'الوصف';

  @override
  String get labelDescriptionOptional => 'الوصف (اختياري)';

  @override
  String get btnLoginAndHeaders => 'تسجيل الدخول والترويسات المخصصة';

  @override
  String get labelUsername => 'اسم المستخدم';

  @override
  String get labelPassword => 'كلمة المرور';

  @override
  String get labelReferer => 'المُحيل (Referer)';

  @override
  String get labelCookie => 'ملف الارتباط (Cookie)';

  @override
  String get labelExtraHeaders => 'ترويسات إضافية (Key: Value في كل سطر)';

  @override
  String get dialogSelectDownloadFolder => 'اختر مجلد التنزيل';

  @override
  String get probeInProgress => 'جارٍ فحص الملف البعيد...';

  @override
  String probeFailed(String error) {
    return 'فشل الفحص: $error';
  }

  @override
  String probeSize(String size) {
    return 'الحجم: $size';
  }

  @override
  String probeResumeSupported(String supported) {
    String _temp0 = intl.Intl.selectLogic(supported, {
      'yes': 'نعم',
      'other': 'لا',
    });
    return 'دعم الاستئناف: $_temp0';
  }

  @override
  String get dialogDuplicateTitle => 'تنزيل مكرر';

  @override
  String dialogDuplicateBody(String fileName) {
    return 'يوجد بالفعل تنزيل غير مكتمل لـ \"$fileName\". هل تريد استئناف التنزيل الموجود أم إضافة نسخة جديدة؟';
  }

  @override
  String get dialogCaptureTitle => 'معلومات ملف التنزيل';

  @override
  String get dialogChooseDownloadFolder => 'اختر مجلد التنزيل';

  @override
  String get labelSavePath => 'مسار الحفظ';

  @override
  String captureDontAskSite(String host) {
    return 'عدم السؤال مجدداً للموقع $host';
  }

  @override
  String get captureDontAskThisSite => 'عدم السؤال مجدداً لهذا الموقع';

  @override
  String get captureAlwaysStartImmediately => 'بدء التنزيل فوراً دائماً';

  @override
  String get dialogProgressTitle => 'تقدم التنزيل';

  @override
  String get progressDownloadMissing =>
      'هذا التنزيل لم يعد موجوداً في القائمة.';

  @override
  String get metricStatus => 'الحالة';

  @override
  String get metricConnections => 'الاتصالات';

  @override
  String get metricDownloaded => 'تم تنزيله';

  @override
  String get metricTransferRate => 'سرعة النقل';

  @override
  String get metricTimeLeft => 'الوقت المتبقي';

  @override
  String get metricSegments => 'الأجزاء';

  @override
  String get labelConnectionSegments => 'أجزاء الاتصال';

  @override
  String get segmentsSingleStream => 'تدفق واحد';

  @override
  String segmentsSliceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count أجزاء',
      one: 'جزء واحد',
    );
    return '$_temp0';
  }

  @override
  String segmentsBarSemantics(int count, String percent) {
    return 'شريط الأجزاء يعرض $count أجزاء، اكتمل $percent بالمائة';
  }

  @override
  String get labelOpenWhenDone => 'فتح عند الاكتمال';

  @override
  String get labelSpeedLimitKBs => 'حد السرعة (KB/s):';

  @override
  String get semanticsPerDownloadSpeedLimit =>
      'حد السرعة لكل تنزيل بالكيلوبايت في الثانية';

  @override
  String get dialogSchedulerTitle => 'المجدول';

  @override
  String queueDefaultName(int number) {
    return 'قائمة $number';
  }

  @override
  String get errStartTimeFormat =>
      'وقت البدء يجب أن يكون HH:MM (24 ساعة) أو فارغاً';

  @override
  String get errStopTimeFormat =>
      'وقت الإيقاف يجب أن يكون HH:MM (24 ساعة) أو فارغاً';

  @override
  String get tooltipDeleteQueue => 'حذف القائمة';

  @override
  String get labelNoQueues => 'لا توجد قوائم متاحة';

  @override
  String get labelQueueName => 'اسم القائمة';

  @override
  String get labelEnabled => 'مفعّل';

  @override
  String get labelStartTime => 'وقت البدء (HH:MM)';

  @override
  String get labelStopTime => 'وقت الإيقاف (HH:MM)';

  @override
  String get labelActiveDays => 'الأيام النشطة';

  @override
  String get weekdaySun => 'أحد';

  @override
  String get weekdayMon => 'إثنين';

  @override
  String get weekdayTue => 'ثلاثاء';

  @override
  String get weekdayWed => 'أربعاء';

  @override
  String get weekdayThu => 'خميس';

  @override
  String get weekdayFri => 'جمعة';

  @override
  String get weekdaySat => 'سبت';

  @override
  String get labelMaxConcurrent => 'أقصى عدد للتنزيلات المتزامنة:';

  @override
  String get labelWhenQueueFinishes => 'عند انتهاء القائمة';

  @override
  String get finishActionNone => 'عدم فعل شيء';

  @override
  String get finishActionExitApp => 'إغلاق NovaDrop';

  @override
  String get finishActionSleep => 'وضع السكون للكمبيوتر (تحذير 60 ثانية)';

  @override
  String get finishActionHibernate => 'إسبات الكمبيوتر (تحذير 60 ثانية)';

  @override
  String get finishActionShutdown => 'إيقاف تشغيل الكمبيوتر (تحذير 60 ثانية)';

  @override
  String get btnStartQueueNow => 'بدء القائمة الآن';

  @override
  String get btnStopQueue => 'إيقاف القائمة';

  @override
  String get dialogOptionsTitle => 'خيارات';

  @override
  String get tabGeneral => 'عام';

  @override
  String get tabConnection => 'الاتصال';

  @override
  String get tabFileTypes => 'أنواع الملفات';

  @override
  String get tabSaveTo => 'الحفظ في';

  @override
  String get tabAppearance => 'المظهر';

  @override
  String get dialogSelectFolder => 'اختر مجلداً';

  @override
  String get labelDefaultDownloadsFolder => 'مجلد التنزيلات الافتراضي';

  @override
  String get optStartWithWindows => 'تشغيل NovaDrop مع Windows';

  @override
  String get optMinimizeToTray => 'التصغير إلى شريط المهام عند إغلاق النافذة';

  @override
  String get optAskBeforeStart => 'إظهار نافذة معلومات التنزيل قبل البدء';

  @override
  String get optKeepDaemonRunning =>
      'إبقاء الخدمة تعمل في الخلفية عند إغلاق الواجهة';

  @override
  String get optDefaultMaxConns => 'الحد الأقصى الافتراضي للاتصالات لكل تنزيل:';

  @override
  String get optGlobalSpeedLimit => 'حد السرعة العام (KB/s، 0 = غير محدود)';

  @override
  String get optPerDownloadLimit => 'حد كل تنزيل (KB/s، 0 = غير محدود)';

  @override
  String get labelProxy => 'الوكيل (Proxy)';

  @override
  String get proxyNone => 'بدون وكيل (مباشر)';

  @override
  String get proxySystem => 'استخدام وكيل النظام';

  @override
  String get proxyCustom => 'وكيل مخصص';

  @override
  String get labelProxyAddress => 'عنوان الوكيل (host:port)';

  @override
  String get labelDefaultUserAgent => 'User-Agent الافتراضي';

  @override
  String get sectionBitTorrent => 'إعدادات BitTorrent';

  @override
  String get optTorrentEnabled => 'تفعيل تنزيلات BitTorrent';

  @override
  String get errTorrentsDisabled => 'تنزيلات BitTorrent معطلة في الخيارات.';

  @override
  String get dialogTorrentAllowTitle => 'السماح باتصالات التورنت؟';

  @override
  String get dialogTorrentAllowBody =>
      'يتصل التورنت مباشرةً بأشخاص آخرين. قد يطلب منك Windows السماح لـ NovaDrop عبر جدار الحماية. اختر \'Private networks\' (الشبكات الخاصة في المنزل أو العمل). ستظهر هذه الرسالة مرة واحدة فقط.';

  @override
  String get optTorrentListenPort => 'منفذ الاستماع (0 = عشوائي)';

  @override
  String get optTorrentUploadLimit => 'حد الرفع (KB/s، 0 = غير محدود)';

  @override
  String get optSeedAfterFinish =>
      'المشاركة بعد الاكتمال حتى النسبة أو الوقت المحدد';

  @override
  String get optStopAtRatio => 'إيقاف عند النسبة';

  @override
  String get optStopAfterMinutes => 'إيقاف بعد دقائق (0 = بدون)';

  @override
  String get optCapturedExtensions =>
      'امتدادات الملفات الملتقطة (مفصولة بفاصلة)';

  @override
  String get optMinCaptureSize => 'الحد الأدنى لحجم الملف للالتقاط (KB)';

  @override
  String get optExcludedHosts => 'المواقع المستبعدة (واحد في كل سطر)';

  @override
  String hintDefaultCategoryFolder(String category) {
    return 'افتراضي (مجلد $category الفرعي)';
  }

  @override
  String get themeSystem => 'النظام';

  @override
  String get themeFollowSystem => 'اتباع النظام';

  @override
  String get themeLight => 'فاتح';

  @override
  String get themeDark => 'داكن';

  @override
  String get dialogVideoTitle => 'تنزيل فيديو';

  @override
  String get errValidVideoUrl =>
      'أدخل رابط صفحة فيديو http:// أو https:// صالحاً';

  @override
  String get dialogSelectVideoFolder => 'اختر مجلد حفظ الفيديو';

  @override
  String videoToolsMissing(String tools) {
    return 'أدوات الفيديو الخارجية مفقودة ($tools).';
  }

  @override
  String get labelVideoPageUrl => 'رابط صفحة الفيديو';

  @override
  String get videoUntitled => 'فيديو بدون عنوان';

  @override
  String videoFormatsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم العثور على $count خيارات جودة',
      one: 'تم العثور على خيار جودة واحد',
    );
    return '$_temp0';
  }

  @override
  String get labelFormatQuality => 'الصيغة / الجودة';

  @override
  String get labelSaveFolder => 'مجلد الحفظ';

  @override
  String get dialogAddTorrentTitle => 'إضافة تورنت';

  @override
  String get errValidMagnetOrTorrent =>
      'أدخل رابط magnet:? صالحاً أو اختر ملف .torrent';

  @override
  String get dialogSelectTorrentFile => 'اختر ملف .torrent';

  @override
  String get dialogSelectDestFolder => 'اختر مجلد الوجهة';

  @override
  String get errSelectAtLeastOneFile => 'اختر ملفاً واحداً على الأقل للتنزيل';

  @override
  String get labelMagnetUri => 'رابط Magnet';

  @override
  String get labelMagnetLink => 'رابط Magnet';

  @override
  String get btnTorrentFile => '.torrent...';

  @override
  String torrentSelectedSize(String size) {
    return 'المحدد: $size';
  }

  @override
  String torrentPeersSummary(int peers, int seeds) {
    return 'الأقران: $peers (البذور: $seeds)';
  }

  @override
  String torrentDownSpeed(String speed) {
    return 'تنزيل: $speed';
  }

  @override
  String torrentUpSpeed(String speed) {
    return 'رفع: $speed';
  }

  @override
  String torrentRatio(String ratio) {
    return 'النسبة: $ratio';
  }

  @override
  String get tabFiles => 'الملفات';

  @override
  String get tabPeers => 'الأقران';

  @override
  String get tabTrackers => 'المتتبعات';

  @override
  String get torrentNoFiles => 'لا توجد ملفات';

  @override
  String get torrentNoPeers => 'لا يوجد أقران نشطون متصلون';

  @override
  String get torrentUnknownClient => 'عميل غير معروف';

  @override
  String get torrentNoTrackers => 'لا توجد متتبعات (DHT / PEX فقط)';

  @override
  String get trayShowApp => 'إظهار NovaDrop';

  @override
  String get traySpeedLimit => 'حد السرعة';

  @override
  String get trayUnlimited => 'غير محدود';

  @override
  String get dialogLanguagePickerTitle => 'اختر لغتك';

  @override
  String get dialogLanguagePickerSubtitle =>
      'اختر لغة واجهة NovaDrop. يمكنك تغييرها في أي وقت من الخيارات.';

  @override
  String get langMachineNote =>
      'الترجمات غير الإنجليزية مُنشأة بمساعدة آلية ونرحب بمراجعة المتحدثين الأصليين.';

  @override
  String get emptyDownloadsTitle => 'لا توجد تنزيلات بعد';

  @override
  String get emptyDownloadsSubtitle =>
      'الصق رابطًا أو انقر على إضافة رابط للبدء';

  @override
  String get btnPasteFromClipboard => 'لصق من الحافظة';

  @override
  String get snackClipboardNoUrl => 'لم يتم العثور على رابط صالح في الحافظة';

  @override
  String get dropZoneTitle => 'أفلت للتنزيل';

  @override
  String get dropZoneSubtitle =>
      'أفلت ملف .torrent أو رابطًا في أي مكان على النافذة';

  @override
  String get tooltipMinimize => 'تصغير';

  @override
  String get tooltipMaximize => 'تكبير';

  @override
  String get tooltipRestore => 'استعادة';

  @override
  String get tooltipClose => 'إغلاق';

  @override
  String get tooltipCollapseSidebar => 'طي الشريط الجانبي';

  @override
  String get tooltipExpandSidebar => 'توسيع الشريط الجانبي';

  @override
  String get statusChipConnected => 'متصل';

  @override
  String get statusChipConnecting => 'جارٍ الاتصال...';

  @override
  String get statusChipOffline => 'غير متصل — انقر لإعادة المحاولة';

  @override
  String statusActiveCount(int count) {
    return '$count نشط';
  }

  @override
  String statusTotalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count تنزيلات',
      one: 'تنزيل واحد',
    );
    return '$_temp0';
  }

  @override
  String get timeJustNow => 'الآن';

  @override
  String timeMinutesAgo(int count) {
    return 'منذ $count د';
  }

  @override
  String timeHoursAgo(int count) {
    return 'منذ $count س';
  }

  @override
  String timeDaysAgo(int count) {
    return 'منذ $count ي';
  }

  @override
  String get menuColumnsHeader => 'الأعمدة المرئية';

  @override
  String get sectionStatus => 'الحالة';

  @override
  String get optCardStorageTitle => 'التخزين';

  @override
  String get optCardStorageSubtitle =>
      'اختر مكان حفظ التنزيلات الجديدة افتراضيًا.';

  @override
  String get optCardBehaviorTitle => 'بدء التشغيل والسلوك';

  @override
  String get optCardBehaviorSubtitle =>
      'تحكم في كيفية بدء وإغلاق NovaDrop وتأكيد التقاط المتصفح.';

  @override
  String get optCardSpeedTitle => 'الاتصالات والسرعة';

  @override
  String get optCardSpeedSubtitle =>
      'اضبط الاتصالات المتوازية وحدود النطاق الترددي للتنزيلات.';

  @override
  String get optCardNetworkTitle => 'الوكيل والهوية';

  @override
  String get optCardNetworkSubtitle =>
      'قم بتكوين توجيه وكيل HTTP وترويسات الطلب الافتراضية.';

  @override
  String get optCardTorrentSubtitle =>
      'إدارة منفذ الاستماع وحد الرفع وحدود البذر.';

  @override
  String get optCardCaptureTitle => 'قواعد التقاط المتصفح';

  @override
  String get optCardCaptureSubtitle =>
      'حدد امتدادات الملفات والحد الأدنى للحجم والمواقع المستثناة.';

  @override
  String get optCardSaveToTitle => 'مجلدات الفئات';

  @override
  String get optCardSaveToSubtitle =>
      'تخصيص مجلد الوجهة لكل فئة من أنواع الملفات.';

  @override
  String get optCardAppearanceTitle => 'المظهر واللغة';

  @override
  String get optCardAppearanceSubtitle =>
      'بدّل المظهر الفاتح أو الداكن ولغة الواجهة فورًا.';

  @override
  String get actionBrowserIntegration => 'تكامل المتصفح...';

  @override
  String get tabBrowser => 'المتصفح';

  @override
  String get dialogBrowserSetupTitle => 'التقاط التنزيلات من متصفحك';

  @override
  String get dialogBrowserSetupSubtitle =>
      'أضف إضافة NovaDrop لتفتح التنزيلات ومقاطع الفيديو هنا تلقائيًا.';

  @override
  String get browserStatusConnected => 'متصل';

  @override
  String get browserStatusNotAdded => 'غير مضاف';

  @override
  String btnAddToBrowser(String browser) {
    return 'إضافة إلى $browser';
  }

  @override
  String get btnSetUpManually => 'إعداد يدوي';

  @override
  String get btnHideSteps => 'إخفاء الخطوات';

  @override
  String get btnOpenExtensionsPage => 'فتح صفحة الإضافات';

  @override
  String get browserStepTurnOnDevMode => 'فعّل وضع المطور (Developer mode)';

  @override
  String get btnCopyExtensionPath => 'نسخ مسار مجلد الإضافة';

  @override
  String get btnOpenExtensionFolder => 'فتح مجلد الإضافة';

  @override
  String get browserStepLoadUnpacked =>
      'انقر على \'Load unpacked\' واختر هذا المجلد';

  @override
  String get browserStepLoadTemporary =>
      'انقر على \'Load Temporary Add-on\' واختر manifest.json في هذا المجلد';

  @override
  String get browserWaitingForExtension => 'بانتظار الإضافة...';

  @override
  String get browserConnectedTryDownload => 'تم الاتصال! جرّب تنزيل ملف.';

  @override
  String get btnTestBrowser => 'اختبار';

  @override
  String get tooltipTestDownloadDisabled =>
      'رابط التنزيل التجريبي غير مُعدّ بعد';

  @override
  String get btnRemindMeLater => 'ذكّرني لاحقًا';

  @override
  String get btnDontShowAgain => 'عدم الإظهار مجددًا';

  @override
  String get btnDone => 'تم';

  @override
  String get browserHostMissingWarning =>
      'تسجيل مضيف المراسلة الأصلية للمتصفح مفقود أو قديم.';

  @override
  String get btnRepairHost => 'إصلاح';

  @override
  String get btnRepairingHost => 'جارٍ الإصلاح...';

  @override
  String get browserHostRepaired => 'تم إصلاح تسجيل مضيف المتصفح.';

  @override
  String get browserNoneDetected =>
      'لم يتم العثور على متصفحات مدعومة تلقائيًا.';

  @override
  String get snackExtensionPathCopied => 'تم نسخ مسار مجلد الإضافة إلى الحافظة';

  @override
  String snackExtensionFolderMissing(String path) {
    return 'لم يتم العثور على مجلد الإضافة: $path';
  }

  @override
  String get nudgeBrowserNotSetUp => 'لم يتم إعداد تكامل المتصفح بعد.';

  @override
  String get btnSetUpNow => 'إعداد الآن';

  @override
  String get tooltipDismissBanner => 'إخفاء لمدة 7 أيام';

  @override
  String get optCardBrowserCaptureTitle => 'التقاط المتصفح';

  @override
  String get optCardBrowserCaptureSubtitle =>
      'التقاط تنزيلات المتصفح تلقائيًا ومزامنة القواعد مع الإضافة.';

  @override
  String get optBrowserCaptureEnabled => 'تمكين التقاط تنزيلات المتصفح';

  @override
  String get optBrowserRulesLink =>
      'اضبط الامتدادات والحد الأدنى للحجم والمواقع المستثناة في أنواع الملفات';

  @override
  String get btnOpenFileTypes => 'فتح أنواع الملفات';

  @override
  String get optCardBrowsersTitle => 'المتصفحات المكتشفة';

  @override
  String get optCardBrowsersSubtitle =>
      'وصّل إضافة NovaDrop في كل متصفح تستخدمه.';

  @override
  String get btnOpenSetupGuide => 'دليل الإعداد';

  @override
  String get tabVideo => 'فيديو';

  @override
  String get videoToolsHelperIntro =>
      'تحتاج تنزيلات الفيديو إلى أداتين مساعدتين صغيرتين (yt-dlp و ffmpeg، بحجم إجمالي يقارب 90 ميغابايت).';

  @override
  String get btnInstallNow => 'تثبيت الآن';

  @override
  String get btnRetry => 'إعادة المحاولة';

  @override
  String get btnChooseFileManually => 'اختيار الملف يدويًا...';

  @override
  String get videoToolsStateReady => 'جاهز';

  @override
  String videoToolsStateDownloading(String tool) {
    return 'جارٍ تنزيل $tool...';
  }

  @override
  String videoToolsStateExtracting(String tool) {
    return 'جارٍ استخراج $tool...';
  }

  @override
  String videoToolsStateVerifying(String tool) {
    return 'جارٍ التحقق من $tool...';
  }

  @override
  String videoToolsProgressLine(String done, String total, String speed) {
    return '$done من $total - $speed';
  }

  @override
  String videoToolsProgressUnknownTotal(String done, String speed) {
    return '$done - $speed';
  }

  @override
  String videoToolsSelectFileTitle(String tool) {
    return 'اختر الملف التنفيذي لـ $tool';
  }

  @override
  String get videoToolsAnalyzeDisabledHint =>
      'ثبّت yt-dlp و ffmpeg أعلاه لتحليل مقاطع الفيديو وتنزيلها.';

  @override
  String videoToolsPathUpdated(String tool) {
    return 'تم تحديث مسار $tool.';
  }

  @override
  String get optCardVideoToolsTitle => 'أدوات الفيديو المساعدة';

  @override
  String get optCardVideoToolsSubtitle =>
      'إدارة yt-dlp و ffmpeg المستخدمتين لتحليل الفيديو ودمج البث.';

  @override
  String get btnCheckForUpdate => 'التحقق من التحديث';

  @override
  String get btnUpdatingYtDlp => 'جارٍ التحديث...';

  @override
  String get btnRemoveTools => 'إزالة الأدوات';

  @override
  String get videoToolsRemoveConfirmTitle => 'إزالة أدوات الفيديو؟';

  @override
  String get videoToolsRemoveConfirmBody =>
      'هل تريد حذف yt-dlp و ffmpeg من مجلد أدوات NovaDrop؟ يمكنك إعادة تثبيتهما في أي وقت.';

  @override
  String get videoToolsNotInstalled => 'غير مثبّت';

  @override
  String videoToolsUpdateResult(String message) {
    return 'yt-dlp: $message';
  }

  @override
  String get aboutThirdPartyTitle => 'أدوات الطرف الثالث';

  @override
  String get aboutThirdPartyBody =>
      'تستخدم تنزيلات الفيديو الاختيارية yt-dlp (رخصة The Unlicense) و FFmpeg (رخصة GPL/LGPL، من بناء مشروع yt-dlp FFmpeg-Builds)، ويتم تشغيلهما كبرامج منفصلة تمامًا. راجع docs/third-party.md للتفاصيل الكاملة للرخص والمصادر.';

  @override
  String get captureReadingFileInfo => 'جارٍ قراءة معلومات الملف...';

  @override
  String get captureProbeFailedWarning => 'تعذّرت قراءة معلومات الملف';

  @override
  String get videoReadingInfo => 'جارٍ قراءة معلومات الفيديو...';

  @override
  String get tabDownloadStatus => 'حالة التنزيل';

  @override
  String get tabSpeedLimit => 'حد السرعة';

  @override
  String get tabWhenFinished => 'عند الانتهاء';

  @override
  String get statusReceivingData => 'جارٍ استلام البيانات';

  @override
  String get metricFileSize => 'حجم الملف';

  @override
  String get metricResumeCapability => 'دعم الاستئناف';

  @override
  String get metricSavingTo => 'الحفظ في';

  @override
  String get metricPeers => 'الأقران';

  @override
  String get metricSeeds => 'البذور';

  @override
  String get metricStage => 'المرحلة';

  @override
  String get valueYes => 'نعم';

  @override
  String get valueNo => 'لا';

  @override
  String get tooltipHideDownloadKeepsRunning => 'يستمر التنزيل في الخلفية';

  @override
  String get labelLimitSpeedForDownload => 'تحديد السرعة لهذا التنزيل';

  @override
  String get radioShowCompletionDialog => 'إظهار نافذة الاكتمال';

  @override
  String get radioCloseThisWindow => 'إغلاق هذه النافذة';

  @override
  String get checkOpenFileWhenDone => 'فتح الملف';

  @override
  String get checkOpenFolderWhenDone => 'فتح المجلد';

  @override
  String get footerShowWindowOnStart => 'إظهار هذه النافذة عند بدء التنزيل';

  @override
  String get progressCompleteHeading => 'اكتمل التنزيل';

  @override
  String get metricTimeTaken => 'الوقت المستغرق';

  @override
  String get metricAverageSpeed => 'متوسط السرعة';

  @override
  String get progressFailedHeading => 'فشل التنزيل';

  @override
  String get progressDaemonNotRunning => 'NovaDrop غير قيد التشغيل';

  @override
  String get actionShowProgressWindow => 'إظهار نافذة التقدم';

  @override
  String get optShowProgressWindow => 'إظهار نافذة التقدم عند بدء التنزيل';

  @override
  String get optShowCompletionDialog => 'إظهار نافذة الاكتمال';

  @override
  String get optKeepProgressStandby => 'إبقاء نافذة التقدم جاهزة للعرض الفوري';

  @override
  String get optMaxProgressWindows => 'الحد الأقصى لنوافذ التقدم في وقت واحد';

  @override
  String get videoStageDownloadingVideo => 'جارٍ تنزيل الفيديو';

  @override
  String get videoStageDownloadingAudio => 'جارٍ تنزيل الصوت';

  @override
  String get videoStageMerging => 'جارٍ دمج الفيديو والصوت';

  @override
  String get statusPausing => 'جارٍ الإيقاف المؤقت...';

  @override
  String get statusCancelling => 'جارٍ الإلغاء...';

  @override
  String get statusCancelled => 'ملغى';

  @override
  String get statusDiskSlowWaiting => 'القرص بطيء، جارٍ الانتظار...';

  @override
  String get bannerDaemonNotResponding => 'خدمة NovaDrop لا تستجيب';

  @override
  String get btnRestartDaemon => 'إعادة تشغيل الخدمة';

  @override
  String get btnOpenDiagnostics => 'فتح التشخيص';

  @override
  String get optStartAtLogin => 'بدء تشغيل NovaDrop عند تسجيل الدخول';

  @override
  String get optUseCustomTitleBar => 'استخدام شريط عنوان مخصص';

  @override
  String get optAssociateMagnetTorrent => 'ربط روابط magnet: وملفات .torrent';

  @override
  String get optAssociateSuccess =>
      'أصبح NovaDrop الآن المعالج الافتراضي لروابط magnet: وملفات .torrent.';

  @override
  String get optAssociateFailed =>
      'تعذّر تحديث المعالجات الافتراضية (xdg-mime غير متاح أو فشل).';

  @override
  String get dialogTorrentAllowBodyLinux =>
      'تتصل التورنتات مباشرة بأشخاص آخرين عبر الشبكة. تأكد من أن جدار الحماية يسمح باتصالات الند للند إذا توقفت التنزيلات. ستظهر هذه الرسالة مرة واحدة فقط.';

  @override
  String get linuxTrayMissingTitle => 'شريط النظام غير متاح';

  @override
  String get linuxTrayMissingBody =>
      'لم يتم العثور على مضيف لشريط النظام في هذه الجلسة. سيؤدي إغلاق النافذة إلى إنهاء NovaDrop بدلاً من إخفائه. على GNOME، ثبّت وفعّل إضافة AppIndicator و KStatusNotifierItem Support لتفعيل أيقونة الشريط.';

  @override
  String linuxBrowserSandboxedNote(String kind) {
    return 'متصفح معزول ($kind): تقيد متصفحات Snap و Flatpak الوصول إلى برامج النظام وقد لا تصل إلى مضيف الرسائل الأصلي لـ NovaDrop.';
  }

  @override
  String get linuxAppImageMenuTitle => 'إضافة NovaDrop إلى قائمة التطبيقات؟';

  @override
  String get linuxAppImageMenuBody =>
      'أنشئ مشغّل سطح مكتب ليظهر NovaDrop في قائمة التطبيقات ويتمكن من فتح روابط magnet: وملفات .torrent.';

  @override
  String get linuxAppImageMenuAdd => 'إضافة إلى القائمة';

  @override
  String get linuxAppImageMenuAdded =>
      'تمت إضافة NovaDrop إلى قائمة التطبيقات.';
}
