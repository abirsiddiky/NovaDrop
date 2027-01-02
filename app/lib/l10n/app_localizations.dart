import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_bn.dart';
import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_ur.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('bn'),
    Locale('en'),
    Locale('hi'),
    Locale('ur'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop'**
  String get appTitle;

  /// No description provided for @menuTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get menuTasks;

  /// No description provided for @menuTasksAccel.
  ///
  /// In en, this message translates to:
  /// **'&Tasks'**
  String get menuTasksAccel;

  /// No description provided for @menuFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get menuFile;

  /// No description provided for @menuFileAccel.
  ///
  /// In en, this message translates to:
  /// **'&File'**
  String get menuFileAccel;

  /// No description provided for @menuDownloads.
  ///
  /// In en, this message translates to:
  /// **'Downloads'**
  String get menuDownloads;

  /// No description provided for @menuDownloadsAccel.
  ///
  /// In en, this message translates to:
  /// **'&Downloads'**
  String get menuDownloadsAccel;

  /// No description provided for @menuView.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get menuView;

  /// No description provided for @menuViewAccel.
  ///
  /// In en, this message translates to:
  /// **'&View'**
  String get menuViewAccel;

  /// No description provided for @menuHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get menuHelp;

  /// No description provided for @menuHelpAccel.
  ///
  /// In en, this message translates to:
  /// **'&Help'**
  String get menuHelpAccel;

  /// No description provided for @menuTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get menuTheme;

  /// No description provided for @menuLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get menuLanguage;

  /// No description provided for @actionAddUrl.
  ///
  /// In en, this message translates to:
  /// **'Add URL'**
  String get actionAddUrl;

  /// No description provided for @actionVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get actionVideo;

  /// No description provided for @actionDownloadVideo.
  ///
  /// In en, this message translates to:
  /// **'Download video...'**
  String get actionDownloadVideo;

  /// No description provided for @actionTorrent.
  ///
  /// In en, this message translates to:
  /// **'Torrent'**
  String get actionTorrent;

  /// No description provided for @actionAddTorrent.
  ///
  /// In en, this message translates to:
  /// **'Add torrent...'**
  String get actionAddTorrent;

  /// No description provided for @actionResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get actionResume;

  /// No description provided for @actionPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get actionPause;

  /// No description provided for @actionStop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get actionStop;

  /// No description provided for @actionStopAll.
  ///
  /// In en, this message translates to:
  /// **'Stop All'**
  String get actionStopAll;

  /// No description provided for @actionPauseAll.
  ///
  /// In en, this message translates to:
  /// **'Pause all'**
  String get actionPauseAll;

  /// No description provided for @actionResumeAll.
  ///
  /// In en, this message translates to:
  /// **'Resume all'**
  String get actionResumeAll;

  /// No description provided for @actionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get actionDelete;

  /// No description provided for @actionDeleteCompleted.
  ///
  /// In en, this message translates to:
  /// **'Delete Completed'**
  String get actionDeleteCompleted;

  /// No description provided for @actionOptions.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get actionOptions;

  /// No description provided for @actionScheduler.
  ///
  /// In en, this message translates to:
  /// **'Scheduler'**
  String get actionScheduler;

  /// No description provided for @actionStartQueue.
  ///
  /// In en, this message translates to:
  /// **'Start Queue'**
  String get actionStartQueue;

  /// No description provided for @actionStopQueue.
  ///
  /// In en, this message translates to:
  /// **'Stop Queue'**
  String get actionStopQueue;

  /// No description provided for @actionOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get actionOpen;

  /// No description provided for @actionOpenFolder.
  ///
  /// In en, this message translates to:
  /// **'Open folder'**
  String get actionOpenFolder;

  /// No description provided for @actionRedownload.
  ///
  /// In en, this message translates to:
  /// **'Redownload'**
  String get actionRedownload;

  /// No description provided for @actionMoveToQueue.
  ///
  /// In en, this message translates to:
  /// **'Move to queue'**
  String get actionMoveToQueue;

  /// No description provided for @actionMoveToQueueNamed.
  ///
  /// In en, this message translates to:
  /// **'Move to queue: {queueName}'**
  String actionMoveToQueueNamed(String queueName);

  /// No description provided for @actionCopyAddress.
  ///
  /// In en, this message translates to:
  /// **'Copy address'**
  String get actionCopyAddress;

  /// No description provided for @actionProperties.
  ///
  /// In en, this message translates to:
  /// **'Properties'**
  String get actionProperties;

  /// No description provided for @actionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get actionRefresh;

  /// No description provided for @actionExit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get actionExit;

  /// No description provided for @actionAbout.
  ///
  /// In en, this message translates to:
  /// **'About NovaDrop'**
  String get actionAbout;

  /// No description provided for @actionKeyboardShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get actionKeyboardShortcuts;

  /// No description provided for @categoryAll.
  ///
  /// In en, this message translates to:
  /// **'All Downloads'**
  String get categoryAll;

  /// No description provided for @categoryCompressed.
  ///
  /// In en, this message translates to:
  /// **'Compressed'**
  String get categoryCompressed;

  /// No description provided for @categoryDocuments.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get categoryDocuments;

  /// No description provided for @categoryMusic.
  ///
  /// In en, this message translates to:
  /// **'Music'**
  String get categoryMusic;

  /// No description provided for @categoryPrograms.
  ///
  /// In en, this message translates to:
  /// **'Programs'**
  String get categoryPrograms;

  /// No description provided for @categoryVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get categoryVideo;

  /// No description provided for @categoryGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get categoryGeneral;

  /// No description provided for @filterUnfinished.
  ///
  /// In en, this message translates to:
  /// **'Unfinished'**
  String get filterUnfinished;

  /// No description provided for @filterFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get filterFinished;

  /// No description provided for @sectionCategories.
  ///
  /// In en, this message translates to:
  /// **'Categories'**
  String get sectionCategories;

  /// No description provided for @sectionQueues.
  ///
  /// In en, this message translates to:
  /// **'Queues'**
  String get sectionQueues;

  /// No description provided for @queueMainDefault.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get queueMainDefault;

  /// No description provided for @sidebarRowSemantics.
  ///
  /// In en, this message translates to:
  /// **'{label}, {count, plural, =0{no downloads} =1{1 download} other{{count} downloads}}'**
  String sidebarRowSemantics(String label, int count);

  /// No description provided for @colFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get colFileName;

  /// No description provided for @colSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get colSize;

  /// No description provided for @colStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get colStatus;

  /// No description provided for @colTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get colTimeLeft;

  /// No description provided for @colTransferRate.
  ///
  /// In en, this message translates to:
  /// **'Transfer rate'**
  String get colTransferRate;

  /// No description provided for @colLastTry.
  ///
  /// In en, this message translates to:
  /// **'Last try'**
  String get colLastTry;

  /// No description provided for @colDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get colDescription;

  /// No description provided for @emptyDownloadsView.
  ///
  /// In en, this message translates to:
  /// **'No downloads in this view'**
  String get emptyDownloadsView;

  /// No description provided for @statusDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get statusDownloading;

  /// No description provided for @statusPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get statusPaused;

  /// No description provided for @statusQueued.
  ///
  /// In en, this message translates to:
  /// **'Queued'**
  String get statusQueued;

  /// No description provided for @statusCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get statusCompleted;

  /// No description provided for @statusError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get statusError;

  /// No description provided for @statusRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get statusRunning;

  /// No description provided for @statusPending.
  ///
  /// In en, this message translates to:
  /// **'Pending'**
  String get statusPending;

  /// No description provided for @statusDoneShort.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get statusDoneShort;

  /// No description provided for @statusErrorShort.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get statusErrorShort;

  /// No description provided for @statusProgressBadge.
  ///
  /// In en, this message translates to:
  /// **'{percent}% {status}'**
  String statusProgressBadge(String percent, String status);

  /// No description provided for @sizeUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get sizeUnknown;

  /// No description provided for @statusConnected.
  ///
  /// In en, this message translates to:
  /// **'Daemon connected'**
  String get statusConnected;

  /// No description provided for @statusConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting'**
  String get statusConnecting;

  /// No description provided for @statusDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Daemon disconnected'**
  String get statusDisconnected;

  /// No description provided for @statusRetryHint.
  ///
  /// In en, this message translates to:
  /// **'{status} (click to retry)'**
  String statusRetryHint(String status);

  /// No description provided for @statusActiveTotal.
  ///
  /// In en, this message translates to:
  /// **'{activeCount, plural, =1{1 active} other{{activeCount} active}}  |  {totalCount, plural, =0{0 downloads} =1{1 download} other{{totalCount} downloads}}'**
  String statusActiveTotal(int activeCount, int totalCount);

  /// No description provided for @statusSpeedLabel.
  ///
  /// In en, this message translates to:
  /// **'Speed: {speed}'**
  String statusSpeedLabel(String speed);

  /// No description provided for @speedZero.
  ///
  /// In en, this message translates to:
  /// **'0 B/s'**
  String get speedZero;

  /// No description provided for @btnCancelAction.
  ///
  /// In en, this message translates to:
  /// **'Cancel {action}'**
  String btnCancelAction(String action);

  /// No description provided for @snackCopiedUrl.
  ///
  /// In en, this message translates to:
  /// **'Copied URL to clipboard'**
  String get snackCopiedUrl;

  /// No description provided for @snackFileNotFound.
  ///
  /// In en, this message translates to:
  /// **'File not found on disk: {path}'**
  String snackFileNotFound(String path);

  /// No description provided for @deleteConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete download} other{Delete {count} downloads}}'**
  String deleteConfirmTitle(int count);

  /// No description provided for @deleteConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove this entry from the download list?} other{Remove {count} entries from the download list?}}'**
  String deleteConfirmBody(int count);

  /// No description provided for @deleteAlsoFromDisk.
  ///
  /// In en, this message translates to:
  /// **'Also delete downloaded files from disk'**
  String get deleteAlsoFromDisk;

  /// No description provided for @dialogPropertiesTitle.
  ///
  /// In en, this message translates to:
  /// **'Download Properties'**
  String get dialogPropertiesTitle;

  /// No description provided for @propFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get propFileName;

  /// No description provided for @propUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get propUrl;

  /// No description provided for @propFinalUrl.
  ///
  /// In en, this message translates to:
  /// **'Final URL'**
  String get propFinalUrl;

  /// No description provided for @propSavedPath.
  ///
  /// In en, this message translates to:
  /// **'Saved path'**
  String get propSavedPath;

  /// No description provided for @propCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get propCategory;

  /// No description provided for @propQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get propQueue;

  /// No description provided for @propStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get propStatus;

  /// No description provided for @propSize.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get propSize;

  /// No description provided for @propConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get propConnections;

  /// No description provided for @propCreated.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get propCreated;

  /// No description provided for @propError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get propError;

  /// No description provided for @aboutBody.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop {version}\n\nA free, open-source multi-segment desktop download manager built with a Go daemon engine and a Flutter Material 3 interface.'**
  String aboutBody(String version);

  /// No description provided for @dialogShortcutsTitle.
  ///
  /// In en, this message translates to:
  /// **'Keyboard shortcuts'**
  String get dialogShortcutsTitle;

  /// No description provided for @shortcutAddUrl.
  ///
  /// In en, this message translates to:
  /// **'Add URL'**
  String get shortcutAddUrl;

  /// No description provided for @shortcutPauseResume.
  ///
  /// In en, this message translates to:
  /// **'Pause / Resume selected'**
  String get shortcutPauseResume;

  /// No description provided for @shortcutOpenOrProgress.
  ///
  /// In en, this message translates to:
  /// **'Open file / Progress dialog'**
  String get shortcutOpenOrProgress;

  /// No description provided for @shortcutDeleteSelected.
  ///
  /// In en, this message translates to:
  /// **'Delete selected downloads'**
  String get shortcutDeleteSelected;

  /// No description provided for @shortcutSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all visible downloads'**
  String get shortcutSelectAll;

  /// No description provided for @shortcutRefreshList.
  ///
  /// In en, this message translates to:
  /// **'Refresh list from daemon'**
  String get shortcutRefreshList;

  /// No description provided for @shortcutOpenMenuBar.
  ///
  /// In en, this message translates to:
  /// **'Open top menu bar'**
  String get shortcutOpenMenuBar;

  /// No description provided for @btnStartNow.
  ///
  /// In en, this message translates to:
  /// **'Start now'**
  String get btnStartNow;

  /// No description provided for @btnStartDownload.
  ///
  /// In en, this message translates to:
  /// **'Start Download'**
  String get btnStartDownload;

  /// No description provided for @btnDownloadLater.
  ///
  /// In en, this message translates to:
  /// **'Download later'**
  String get btnDownloadLater;

  /// No description provided for @btnCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get btnCancel;

  /// No description provided for @btnHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get btnHide;

  /// No description provided for @btnSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get btnSave;

  /// No description provided for @btnClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get btnClose;

  /// No description provided for @btnBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get btnBrowse;

  /// No description provided for @btnApply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get btnApply;

  /// No description provided for @btnResumeExisting.
  ///
  /// In en, this message translates to:
  /// **'Resume existing'**
  String get btnResumeExisting;

  /// No description provided for @btnAddAnyway.
  ///
  /// In en, this message translates to:
  /// **'Add anyway'**
  String get btnAddAnyway;

  /// No description provided for @btnNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get btnNew;

  /// No description provided for @btnLoad.
  ///
  /// In en, this message translates to:
  /// **'Load'**
  String get btnLoad;

  /// No description provided for @btnLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get btnLoading;

  /// No description provided for @btnStart.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get btnStart;

  /// No description provided for @btnStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting...'**
  String get btnStarting;

  /// No description provided for @btnAnalyze.
  ///
  /// In en, this message translates to:
  /// **'Analyze'**
  String get btnAnalyze;

  /// No description provided for @btnAnalyzing.
  ///
  /// In en, this message translates to:
  /// **'Analyzing...'**
  String get btnAnalyzing;

  /// No description provided for @btnInstallTools.
  ///
  /// In en, this message translates to:
  /// **'Install tools'**
  String get btnInstallTools;

  /// No description provided for @btnInstalling.
  ///
  /// In en, this message translates to:
  /// **'Installing...'**
  String get btnInstalling;

  /// No description provided for @btnSelectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get btnSelectAll;

  /// No description provided for @btnClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get btnClear;

  /// No description provided for @btnStartTorrent.
  ///
  /// In en, this message translates to:
  /// **'Start Torrent'**
  String get btnStartTorrent;

  /// No description provided for @btnContinue.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get btnContinue;

  /// No description provided for @errDaemonNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Daemon is not connected'**
  String get errDaemonNotConnected;

  /// No description provided for @dialogAddUrlTitle.
  ///
  /// In en, this message translates to:
  /// **'Add URL'**
  String get dialogAddUrlTitle;

  /// No description provided for @labelDownloadUrl.
  ///
  /// In en, this message translates to:
  /// **'Download URL'**
  String get labelDownloadUrl;

  /// No description provided for @labelAddressUrl.
  ///
  /// In en, this message translates to:
  /// **'Address (URL)'**
  String get labelAddressUrl;

  /// No description provided for @errEnterUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a URL'**
  String get errEnterUrl;

  /// No description provided for @errEnterValidHttpUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid http:// or https:// URL'**
  String get errEnterValidHttpUrl;

  /// No description provided for @labelFileName.
  ///
  /// In en, this message translates to:
  /// **'File name'**
  String get labelFileName;

  /// No description provided for @labelCategory.
  ///
  /// In en, this message translates to:
  /// **'Category'**
  String get labelCategory;

  /// No description provided for @labelSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get labelSaveTo;

  /// No description provided for @labelSaveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Save to folder'**
  String get labelSaveToFolder;

  /// No description provided for @labelDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get labelDescription;

  /// No description provided for @labelDescriptionOptional.
  ///
  /// In en, this message translates to:
  /// **'Description (optional)'**
  String get labelDescriptionOptional;

  /// No description provided for @btnLoginAndHeaders.
  ///
  /// In en, this message translates to:
  /// **'Login and custom headers'**
  String get btnLoginAndHeaders;

  /// No description provided for @labelUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get labelUsername;

  /// No description provided for @labelPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get labelPassword;

  /// No description provided for @labelReferer.
  ///
  /// In en, this message translates to:
  /// **'Referer'**
  String get labelReferer;

  /// No description provided for @labelCookie.
  ///
  /// In en, this message translates to:
  /// **'Cookie'**
  String get labelCookie;

  /// No description provided for @labelExtraHeaders.
  ///
  /// In en, this message translates to:
  /// **'Extra headers (one Key: Value per line)'**
  String get labelExtraHeaders;

  /// No description provided for @dialogSelectDownloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Select download folder'**
  String get dialogSelectDownloadFolder;

  /// No description provided for @probeInProgress.
  ///
  /// In en, this message translates to:
  /// **'Probing remote file...'**
  String get probeInProgress;

  /// No description provided for @probeFailed.
  ///
  /// In en, this message translates to:
  /// **'Probe failed: {error}'**
  String probeFailed(String error);

  /// No description provided for @probeSize.
  ///
  /// In en, this message translates to:
  /// **'Size: {size}'**
  String probeSize(String size);

  /// No description provided for @probeResumeSupported.
  ///
  /// In en, this message translates to:
  /// **'Resume supported: {supported, select, yes{yes} other{no}}'**
  String probeResumeSupported(String supported);

  /// No description provided for @dialogDuplicateTitle.
  ///
  /// In en, this message translates to:
  /// **'Duplicate download'**
  String get dialogDuplicateTitle;

  /// No description provided for @dialogDuplicateBody.
  ///
  /// In en, this message translates to:
  /// **'An unfinished download for \"{fileName}\" already exists. Would you like to resume the existing entry or add a new copy?'**
  String dialogDuplicateBody(String fileName);

  /// No description provided for @dialogCaptureTitle.
  ///
  /// In en, this message translates to:
  /// **'Download File Info'**
  String get dialogCaptureTitle;

  /// No description provided for @dialogChooseDownloadFolder.
  ///
  /// In en, this message translates to:
  /// **'Choose download folder'**
  String get dialogChooseDownloadFolder;

  /// No description provided for @labelSavePath.
  ///
  /// In en, this message translates to:
  /// **'Save path'**
  String get labelSavePath;

  /// No description provided for @captureDontAskSite.
  ///
  /// In en, this message translates to:
  /// **'Don\'t ask again for {host}'**
  String captureDontAskSite(String host);

  /// No description provided for @captureDontAskThisSite.
  ///
  /// In en, this message translates to:
  /// **'Don\'t ask again for this site'**
  String get captureDontAskThisSite;

  /// No description provided for @captureAlwaysStartImmediately.
  ///
  /// In en, this message translates to:
  /// **'Always start immediately'**
  String get captureAlwaysStartImmediately;

  /// No description provided for @dialogProgressTitle.
  ///
  /// In en, this message translates to:
  /// **'Download Progress'**
  String get dialogProgressTitle;

  /// No description provided for @progressDownloadMissing.
  ///
  /// In en, this message translates to:
  /// **'This download is no longer in the list.'**
  String get progressDownloadMissing;

  /// No description provided for @metricStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get metricStatus;

  /// No description provided for @metricConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get metricConnections;

  /// No description provided for @metricDownloaded.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get metricDownloaded;

  /// No description provided for @metricTransferRate.
  ///
  /// In en, this message translates to:
  /// **'Transfer rate'**
  String get metricTransferRate;

  /// No description provided for @metricTimeLeft.
  ///
  /// In en, this message translates to:
  /// **'Time left'**
  String get metricTimeLeft;

  /// No description provided for @metricSegments.
  ///
  /// In en, this message translates to:
  /// **'Segments'**
  String get metricSegments;

  /// No description provided for @labelConnectionSegments.
  ///
  /// In en, this message translates to:
  /// **'Connection segments'**
  String get labelConnectionSegments;

  /// No description provided for @segmentsSingleStream.
  ///
  /// In en, this message translates to:
  /// **'Single stream'**
  String get segmentsSingleStream;

  /// No description provided for @segmentsSliceCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 slice} other{{count} slices}}'**
  String segmentsSliceCount(int count);

  /// No description provided for @segmentsBarSemantics.
  ///
  /// In en, this message translates to:
  /// **'Segments bar showing {count} slices, {percent} percent complete'**
  String segmentsBarSemantics(int count, String percent);

  /// No description provided for @labelOpenWhenDone.
  ///
  /// In en, this message translates to:
  /// **'Open when done'**
  String get labelOpenWhenDone;

  /// No description provided for @labelSpeedLimitKBs.
  ///
  /// In en, this message translates to:
  /// **'Speed limit (KB/s):'**
  String get labelSpeedLimitKBs;

  /// No description provided for @semanticsPerDownloadSpeedLimit.
  ///
  /// In en, this message translates to:
  /// **'Per-download speed limit in kilobytes per second'**
  String get semanticsPerDownloadSpeedLimit;

  /// No description provided for @dialogSchedulerTitle.
  ///
  /// In en, this message translates to:
  /// **'Scheduler'**
  String get dialogSchedulerTitle;

  /// No description provided for @queueDefaultName.
  ///
  /// In en, this message translates to:
  /// **'Queue {number}'**
  String queueDefaultName(int number);

  /// No description provided for @errStartTimeFormat.
  ///
  /// In en, this message translates to:
  /// **'Start time must be HH:MM (24-hour) or empty'**
  String get errStartTimeFormat;

  /// No description provided for @errStopTimeFormat.
  ///
  /// In en, this message translates to:
  /// **'Stop time must be HH:MM (24-hour) or empty'**
  String get errStopTimeFormat;

  /// No description provided for @tooltipDeleteQueue.
  ///
  /// In en, this message translates to:
  /// **'Delete queue'**
  String get tooltipDeleteQueue;

  /// No description provided for @labelNoQueues.
  ///
  /// In en, this message translates to:
  /// **'No queues available'**
  String get labelNoQueues;

  /// No description provided for @labelQueueName.
  ///
  /// In en, this message translates to:
  /// **'Queue name'**
  String get labelQueueName;

  /// No description provided for @labelEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get labelEnabled;

  /// No description provided for @labelStartTime.
  ///
  /// In en, this message translates to:
  /// **'Start time (HH:MM)'**
  String get labelStartTime;

  /// No description provided for @labelStopTime.
  ///
  /// In en, this message translates to:
  /// **'Stop time (HH:MM)'**
  String get labelStopTime;

  /// No description provided for @labelActiveDays.
  ///
  /// In en, this message translates to:
  /// **'Active days'**
  String get labelActiveDays;

  /// No description provided for @weekdaySun.
  ///
  /// In en, this message translates to:
  /// **'Sun'**
  String get weekdaySun;

  /// No description provided for @weekdayMon.
  ///
  /// In en, this message translates to:
  /// **'Mon'**
  String get weekdayMon;

  /// No description provided for @weekdayTue.
  ///
  /// In en, this message translates to:
  /// **'Tue'**
  String get weekdayTue;

  /// No description provided for @weekdayWed.
  ///
  /// In en, this message translates to:
  /// **'Wed'**
  String get weekdayWed;

  /// No description provided for @weekdayThu.
  ///
  /// In en, this message translates to:
  /// **'Thu'**
  String get weekdayThu;

  /// No description provided for @weekdayFri.
  ///
  /// In en, this message translates to:
  /// **'Fri'**
  String get weekdayFri;

  /// No description provided for @weekdaySat.
  ///
  /// In en, this message translates to:
  /// **'Sat'**
  String get weekdaySat;

  /// No description provided for @labelMaxConcurrent.
  ///
  /// In en, this message translates to:
  /// **'Max concurrent downloads:'**
  String get labelMaxConcurrent;

  /// No description provided for @labelWhenQueueFinishes.
  ///
  /// In en, this message translates to:
  /// **'When queue finishes'**
  String get labelWhenQueueFinishes;

  /// No description provided for @finishActionNone.
  ///
  /// In en, this message translates to:
  /// **'Do nothing'**
  String get finishActionNone;

  /// No description provided for @finishActionExitApp.
  ///
  /// In en, this message translates to:
  /// **'Exit NovaDrop'**
  String get finishActionExitApp;

  /// No description provided for @finishActionSleep.
  ///
  /// In en, this message translates to:
  /// **'Sleep computer (60s warning)'**
  String get finishActionSleep;

  /// No description provided for @finishActionHibernate.
  ///
  /// In en, this message translates to:
  /// **'Hibernate computer (60s warning)'**
  String get finishActionHibernate;

  /// No description provided for @finishActionShutdown.
  ///
  /// In en, this message translates to:
  /// **'Shut down computer (60s warning)'**
  String get finishActionShutdown;

  /// No description provided for @btnStartQueueNow.
  ///
  /// In en, this message translates to:
  /// **'Start queue now'**
  String get btnStartQueueNow;

  /// No description provided for @btnStopQueue.
  ///
  /// In en, this message translates to:
  /// **'Stop queue'**
  String get btnStopQueue;

  /// No description provided for @dialogOptionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get dialogOptionsTitle;

  /// No description provided for @tabGeneral.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get tabGeneral;

  /// No description provided for @tabConnection.
  ///
  /// In en, this message translates to:
  /// **'Connection'**
  String get tabConnection;

  /// No description provided for @tabFileTypes.
  ///
  /// In en, this message translates to:
  /// **'File types'**
  String get tabFileTypes;

  /// No description provided for @tabSaveTo.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get tabSaveTo;

  /// No description provided for @tabAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get tabAppearance;

  /// No description provided for @dialogSelectFolder.
  ///
  /// In en, this message translates to:
  /// **'Select folder'**
  String get dialogSelectFolder;

  /// No description provided for @labelDefaultDownloadsFolder.
  ///
  /// In en, this message translates to:
  /// **'Default downloads folder'**
  String get labelDefaultDownloadsFolder;

  /// No description provided for @optStartWithWindows.
  ///
  /// In en, this message translates to:
  /// **'Start NovaDrop with Windows'**
  String get optStartWithWindows;

  /// No description provided for @optMinimizeToTray.
  ///
  /// In en, this message translates to:
  /// **'Minimize to system tray when closing window'**
  String get optMinimizeToTray;

  /// No description provided for @optAskBeforeStart.
  ///
  /// In en, this message translates to:
  /// **'Show Download File Info dialog before starting'**
  String get optAskBeforeStart;

  /// No description provided for @optKeepDaemonRunning.
  ///
  /// In en, this message translates to:
  /// **'Keep background daemon running when exiting UI'**
  String get optKeepDaemonRunning;

  /// No description provided for @optDefaultMaxConns.
  ///
  /// In en, this message translates to:
  /// **'Default max connections per download:'**
  String get optDefaultMaxConns;

  /// No description provided for @optGlobalSpeedLimit.
  ///
  /// In en, this message translates to:
  /// **'Global speed limit (KB/s, 0 = unlimited)'**
  String get optGlobalSpeedLimit;

  /// No description provided for @optPerDownloadLimit.
  ///
  /// In en, this message translates to:
  /// **'Per-download limit (KB/s, 0 = unlimited)'**
  String get optPerDownloadLimit;

  /// No description provided for @labelProxy.
  ///
  /// In en, this message translates to:
  /// **'Proxy'**
  String get labelProxy;

  /// No description provided for @proxyNone.
  ///
  /// In en, this message translates to:
  /// **'No proxy (direct)'**
  String get proxyNone;

  /// No description provided for @proxySystem.
  ///
  /// In en, this message translates to:
  /// **'Use system proxy'**
  String get proxySystem;

  /// No description provided for @proxyCustom.
  ///
  /// In en, this message translates to:
  /// **'Custom proxy'**
  String get proxyCustom;

  /// No description provided for @labelProxyAddress.
  ///
  /// In en, this message translates to:
  /// **'Proxy address (host:port)'**
  String get labelProxyAddress;

  /// No description provided for @labelDefaultUserAgent.
  ///
  /// In en, this message translates to:
  /// **'Default User-Agent'**
  String get labelDefaultUserAgent;

  /// No description provided for @sectionBitTorrent.
  ///
  /// In en, this message translates to:
  /// **'BitTorrent settings'**
  String get sectionBitTorrent;

  /// No description provided for @optTorrentEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable BitTorrent downloads'**
  String get optTorrentEnabled;

  /// No description provided for @errTorrentsDisabled.
  ///
  /// In en, this message translates to:
  /// **'BitTorrent downloads are disabled in Options.'**
  String get errTorrentsDisabled;

  /// No description provided for @dialogTorrentAllowTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow torrent connections?'**
  String get dialogTorrentAllowTitle;

  /// No description provided for @dialogTorrentAllowBody.
  ///
  /// In en, this message translates to:
  /// **'Torrents connect directly to other people. Windows may ask you to allow NovaDrop through the firewall. Choose \'Private networks\' (home or work). You only see this once.'**
  String get dialogTorrentAllowBody;

  /// No description provided for @optTorrentListenPort.
  ///
  /// In en, this message translates to:
  /// **'Listen port (0 = random)'**
  String get optTorrentListenPort;

  /// No description provided for @optTorrentUploadLimit.
  ///
  /// In en, this message translates to:
  /// **'Upload limit (KB/s, 0 = unlimited)'**
  String get optTorrentUploadLimit;

  /// No description provided for @optSeedAfterFinish.
  ///
  /// In en, this message translates to:
  /// **'Seed after finish until ratio or time limit'**
  String get optSeedAfterFinish;

  /// No description provided for @optStopAtRatio.
  ///
  /// In en, this message translates to:
  /// **'Stop at ratio'**
  String get optStopAtRatio;

  /// No description provided for @optStopAfterMinutes.
  ///
  /// In en, this message translates to:
  /// **'Stop after minutes (0 = none)'**
  String get optStopAfterMinutes;

  /// No description provided for @optCapturedExtensions.
  ///
  /// In en, this message translates to:
  /// **'Captured file extensions (comma separated)'**
  String get optCapturedExtensions;

  /// No description provided for @optMinCaptureSize.
  ///
  /// In en, this message translates to:
  /// **'Minimum file size to capture (KB)'**
  String get optMinCaptureSize;

  /// No description provided for @optExcludedHosts.
  ///
  /// In en, this message translates to:
  /// **'Excluded hosts (one per line)'**
  String get optExcludedHosts;

  /// No description provided for @hintDefaultCategoryFolder.
  ///
  /// In en, this message translates to:
  /// **'Default ({category} subfolder)'**
  String hintDefaultCategoryFolder(String category);

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeFollowSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow system'**
  String get themeFollowSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @dialogVideoTitle.
  ///
  /// In en, this message translates to:
  /// **'Download video'**
  String get dialogVideoTitle;

  /// No description provided for @errValidVideoUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid http:// or https:// video page URL'**
  String get errValidVideoUrl;

  /// No description provided for @dialogSelectVideoFolder.
  ///
  /// In en, this message translates to:
  /// **'Select video save folder'**
  String get dialogSelectVideoFolder;

  /// No description provided for @videoToolsMissing.
  ///
  /// In en, this message translates to:
  /// **'External video tools missing ({tools}).'**
  String videoToolsMissing(String tools);

  /// No description provided for @labelVideoPageUrl.
  ///
  /// In en, this message translates to:
  /// **'Video page URL'**
  String get labelVideoPageUrl;

  /// No description provided for @videoUntitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled video'**
  String get videoUntitled;

  /// No description provided for @videoFormatsFound.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 quality option found} other{{count} quality options found}}'**
  String videoFormatsFound(int count);

  /// No description provided for @labelFormatQuality.
  ///
  /// In en, this message translates to:
  /// **'Format / Quality'**
  String get labelFormatQuality;

  /// No description provided for @labelSaveFolder.
  ///
  /// In en, this message translates to:
  /// **'Save folder'**
  String get labelSaveFolder;

  /// No description provided for @dialogAddTorrentTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Torrent'**
  String get dialogAddTorrentTitle;

  /// No description provided for @errValidMagnetOrTorrent.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid magnet:? URI or pick a .torrent file'**
  String get errValidMagnetOrTorrent;

  /// No description provided for @dialogSelectTorrentFile.
  ///
  /// In en, this message translates to:
  /// **'Select .torrent file'**
  String get dialogSelectTorrentFile;

  /// No description provided for @dialogSelectDestFolder.
  ///
  /// In en, this message translates to:
  /// **'Select destination folder'**
  String get dialogSelectDestFolder;

  /// No description provided for @errSelectAtLeastOneFile.
  ///
  /// In en, this message translates to:
  /// **'Select at least one file to download'**
  String get errSelectAtLeastOneFile;

  /// No description provided for @labelMagnetUri.
  ///
  /// In en, this message translates to:
  /// **'Magnet URI'**
  String get labelMagnetUri;

  /// No description provided for @labelMagnetLink.
  ///
  /// In en, this message translates to:
  /// **'Magnet link'**
  String get labelMagnetLink;

  /// No description provided for @btnTorrentFile.
  ///
  /// In en, this message translates to:
  /// **'.torrent...'**
  String get btnTorrentFile;

  /// No description provided for @torrentSelectedSize.
  ///
  /// In en, this message translates to:
  /// **'Selected: {size}'**
  String torrentSelectedSize(String size);

  /// No description provided for @torrentPeersSummary.
  ///
  /// In en, this message translates to:
  /// **'Peers: {peers} (Seeds: {seeds})'**
  String torrentPeersSummary(int peers, int seeds);

  /// No description provided for @torrentDownSpeed.
  ///
  /// In en, this message translates to:
  /// **'Down: {speed}'**
  String torrentDownSpeed(String speed);

  /// No description provided for @torrentUpSpeed.
  ///
  /// In en, this message translates to:
  /// **'Up: {speed}'**
  String torrentUpSpeed(String speed);

  /// No description provided for @torrentRatio.
  ///
  /// In en, this message translates to:
  /// **'Ratio: {ratio}'**
  String torrentRatio(String ratio);

  /// No description provided for @tabFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get tabFiles;

  /// No description provided for @tabPeers.
  ///
  /// In en, this message translates to:
  /// **'Peers'**
  String get tabPeers;

  /// No description provided for @tabTrackers.
  ///
  /// In en, this message translates to:
  /// **'Trackers'**
  String get tabTrackers;

  /// No description provided for @torrentNoFiles.
  ///
  /// In en, this message translates to:
  /// **'No files'**
  String get torrentNoFiles;

  /// No description provided for @torrentNoPeers.
  ///
  /// In en, this message translates to:
  /// **'No active peers connected'**
  String get torrentNoPeers;

  /// No description provided for @torrentUnknownClient.
  ///
  /// In en, this message translates to:
  /// **'Unknown client'**
  String get torrentUnknownClient;

  /// No description provided for @torrentNoTrackers.
  ///
  /// In en, this message translates to:
  /// **'No trackers (DHT / PEX only)'**
  String get torrentNoTrackers;

  /// No description provided for @trayShowApp.
  ///
  /// In en, this message translates to:
  /// **'Show NovaDrop'**
  String get trayShowApp;

  /// No description provided for @traySpeedLimit.
  ///
  /// In en, this message translates to:
  /// **'Speed limit'**
  String get traySpeedLimit;

  /// No description provided for @trayUnlimited.
  ///
  /// In en, this message translates to:
  /// **'Unlimited'**
  String get trayUnlimited;

  /// No description provided for @dialogLanguagePickerTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose your language'**
  String get dialogLanguagePickerTitle;

  /// No description provided for @dialogLanguagePickerSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Select the interface language for NovaDrop. You can change this anytime in Options.'**
  String get dialogLanguagePickerSubtitle;

  /// No description provided for @langMachineNote.
  ///
  /// In en, this message translates to:
  /// **'Non-English translations are machine-assisted and welcome native review.'**
  String get langMachineNote;

  /// No description provided for @emptyDownloadsTitle.
  ///
  /// In en, this message translates to:
  /// **'No downloads yet'**
  String get emptyDownloadsTitle;

  /// No description provided for @emptyDownloadsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Paste a link or click Add URL to start'**
  String get emptyDownloadsSubtitle;

  /// No description provided for @btnPasteFromClipboard.
  ///
  /// In en, this message translates to:
  /// **'Paste from clipboard'**
  String get btnPasteFromClipboard;

  /// No description provided for @snackClipboardNoUrl.
  ///
  /// In en, this message translates to:
  /// **'No valid link found in clipboard'**
  String get snackClipboardNoUrl;

  /// No description provided for @dropZoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop to download'**
  String get dropZoneTitle;

  /// No description provided for @dropZoneSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Release a .torrent file or link anywhere on the window'**
  String get dropZoneSubtitle;

  /// No description provided for @tooltipMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get tooltipMinimize;

  /// No description provided for @tooltipMaximize.
  ///
  /// In en, this message translates to:
  /// **'Maximize'**
  String get tooltipMaximize;

  /// No description provided for @tooltipRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get tooltipRestore;

  /// No description provided for @tooltipClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get tooltipClose;

  /// No description provided for @tooltipCollapseSidebar.
  ///
  /// In en, this message translates to:
  /// **'Collapse sidebar'**
  String get tooltipCollapseSidebar;

  /// No description provided for @tooltipExpandSidebar.
  ///
  /// In en, this message translates to:
  /// **'Expand sidebar'**
  String get tooltipExpandSidebar;

  /// No description provided for @statusChipConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get statusChipConnected;

  /// No description provided for @statusChipConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get statusChipConnecting;

  /// No description provided for @statusChipOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline — click to retry'**
  String get statusChipOffline;

  /// No description provided for @statusActiveCount.
  ///
  /// In en, this message translates to:
  /// **'{count} active'**
  String statusActiveCount(int count);

  /// No description provided for @statusTotalCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 download} other{{count} downloads}}'**
  String statusTotalCount(int count);

  /// No description provided for @timeJustNow.
  ///
  /// In en, this message translates to:
  /// **'Just now'**
  String get timeJustNow;

  /// No description provided for @timeMinutesAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} min ago'**
  String timeMinutesAgo(int count);

  /// No description provided for @timeHoursAgo.
  ///
  /// In en, this message translates to:
  /// **'{count} hr ago'**
  String timeHoursAgo(int count);

  /// No description provided for @timeDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String timeDaysAgo(int count);

  /// No description provided for @menuColumnsHeader.
  ///
  /// In en, this message translates to:
  /// **'Visible columns'**
  String get menuColumnsHeader;

  /// No description provided for @sectionStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get sectionStatus;

  /// No description provided for @optCardStorageTitle.
  ///
  /// In en, this message translates to:
  /// **'Storage'**
  String get optCardStorageTitle;

  /// No description provided for @optCardStorageSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Choose where new downloads are saved by default.'**
  String get optCardStorageSubtitle;

  /// No description provided for @optCardBehaviorTitle.
  ///
  /// In en, this message translates to:
  /// **'Startup & behavior'**
  String get optCardBehaviorTitle;

  /// No description provided for @optCardBehaviorSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Control how NovaDrop starts, closes, and confirms browser captures.'**
  String get optCardBehaviorSubtitle;

  /// No description provided for @optCardSpeedTitle.
  ///
  /// In en, this message translates to:
  /// **'Connections & speed'**
  String get optCardSpeedTitle;

  /// No description provided for @optCardSpeedSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Tune parallel connections and bandwidth caps across downloads.'**
  String get optCardSpeedSubtitle;

  /// No description provided for @optCardNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Proxy & identity'**
  String get optCardNetworkTitle;

  /// No description provided for @optCardNetworkSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Configure HTTP proxy routing and default request headers.'**
  String get optCardNetworkSubtitle;

  /// No description provided for @optCardTorrentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage peer-to-peer listening port, upload cap, and seeding limits.'**
  String get optCardTorrentSubtitle;

  /// No description provided for @optCardCaptureTitle.
  ///
  /// In en, this message translates to:
  /// **'Browser capture rules'**
  String get optCardCaptureTitle;

  /// No description provided for @optCardCaptureSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Set file extensions, minimum size, and sites to skip automatically.'**
  String get optCardCaptureSubtitle;

  /// No description provided for @optCardSaveToTitle.
  ///
  /// In en, this message translates to:
  /// **'Category folders'**
  String get optCardSaveToTitle;

  /// No description provided for @optCardSaveToSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Override the destination folder for each file type category.'**
  String get optCardSaveToSubtitle;

  /// No description provided for @optCardAppearanceTitle.
  ///
  /// In en, this message translates to:
  /// **'Theme & language'**
  String get optCardAppearanceTitle;

  /// No description provided for @optCardAppearanceSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Switch light or dark theme and interface language immediately.'**
  String get optCardAppearanceSubtitle;

  /// No description provided for @actionBrowserIntegration.
  ///
  /// In en, this message translates to:
  /// **'Browser integration...'**
  String get actionBrowserIntegration;

  /// No description provided for @tabBrowser.
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get tabBrowser;

  /// No description provided for @dialogBrowserSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Catch downloads from your browser'**
  String get dialogBrowserSetupTitle;

  /// No description provided for @dialogBrowserSetupSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Add the NovaDrop extension so downloads and videos open here automatically.'**
  String get dialogBrowserSetupSubtitle;

  /// No description provided for @browserStatusConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get browserStatusConnected;

  /// No description provided for @browserStatusNotAdded.
  ///
  /// In en, this message translates to:
  /// **'Not added'**
  String get browserStatusNotAdded;

  /// No description provided for @btnAddToBrowser.
  ///
  /// In en, this message translates to:
  /// **'Add to {browser}'**
  String btnAddToBrowser(String browser);

  /// No description provided for @btnSetUpManually.
  ///
  /// In en, this message translates to:
  /// **'Set up manually'**
  String get btnSetUpManually;

  /// No description provided for @btnHideSteps.
  ///
  /// In en, this message translates to:
  /// **'Hide steps'**
  String get btnHideSteps;

  /// No description provided for @btnOpenExtensionsPage.
  ///
  /// In en, this message translates to:
  /// **'Open extensions page'**
  String get btnOpenExtensionsPage;

  /// No description provided for @browserStepTurnOnDevMode.
  ///
  /// In en, this message translates to:
  /// **'Turn on Developer mode'**
  String get browserStepTurnOnDevMode;

  /// No description provided for @btnCopyExtensionPath.
  ///
  /// In en, this message translates to:
  /// **'Copy extension folder path'**
  String get btnCopyExtensionPath;

  /// No description provided for @btnOpenExtensionFolder.
  ///
  /// In en, this message translates to:
  /// **'Open extension folder'**
  String get btnOpenExtensionFolder;

  /// No description provided for @browserStepLoadUnpacked.
  ///
  /// In en, this message translates to:
  /// **'Click \'Load unpacked\' and pick this folder'**
  String get browserStepLoadUnpacked;

  /// No description provided for @browserStepLoadTemporary.
  ///
  /// In en, this message translates to:
  /// **'Click \'Load Temporary Add-on\' and pick manifest.json in this folder'**
  String get browserStepLoadTemporary;

  /// No description provided for @browserWaitingForExtension.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the extension...'**
  String get browserWaitingForExtension;

  /// No description provided for @browserConnectedTryDownload.
  ///
  /// In en, this message translates to:
  /// **'Connected! Try downloading a file.'**
  String get browserConnectedTryDownload;

  /// No description provided for @btnTestBrowser.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get btnTestBrowser;

  /// No description provided for @tooltipTestDownloadDisabled.
  ///
  /// In en, this message translates to:
  /// **'Test download link is not configured yet'**
  String get tooltipTestDownloadDisabled;

  /// No description provided for @btnRemindMeLater.
  ///
  /// In en, this message translates to:
  /// **'Remind me later'**
  String get btnRemindMeLater;

  /// No description provided for @btnDontShowAgain.
  ///
  /// In en, this message translates to:
  /// **'Don\'t show again'**
  String get btnDontShowAgain;

  /// No description provided for @btnDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get btnDone;

  /// No description provided for @browserHostMissingWarning.
  ///
  /// In en, this message translates to:
  /// **'Browser messaging host registration is missing or out of date.'**
  String get browserHostMissingWarning;

  /// No description provided for @btnRepairHost.
  ///
  /// In en, this message translates to:
  /// **'Repair'**
  String get btnRepairHost;

  /// No description provided for @btnRepairingHost.
  ///
  /// In en, this message translates to:
  /// **'Repairing...'**
  String get btnRepairingHost;

  /// No description provided for @browserHostRepaired.
  ///
  /// In en, this message translates to:
  /// **'Browser messaging host repaired.'**
  String get browserHostRepaired;

  /// No description provided for @browserNoneDetected.
  ///
  /// In en, this message translates to:
  /// **'No supported browsers were detected automatically.'**
  String get browserNoneDetected;

  /// No description provided for @snackExtensionPathCopied.
  ///
  /// In en, this message translates to:
  /// **'Extension folder path copied to clipboard'**
  String get snackExtensionPathCopied;

  /// No description provided for @snackExtensionFolderMissing.
  ///
  /// In en, this message translates to:
  /// **'Extension folder not found: {path}'**
  String snackExtensionFolderMissing(String path);

  /// No description provided for @nudgeBrowserNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Browser integration is not set up.'**
  String get nudgeBrowserNotSetUp;

  /// No description provided for @btnSetUpNow.
  ///
  /// In en, this message translates to:
  /// **'Set up now'**
  String get btnSetUpNow;

  /// No description provided for @tooltipDismissBanner.
  ///
  /// In en, this message translates to:
  /// **'Dismiss for 7 days'**
  String get tooltipDismissBanner;

  /// No description provided for @optCardBrowserCaptureTitle.
  ///
  /// In en, this message translates to:
  /// **'Browser capture'**
  String get optCardBrowserCaptureTitle;

  /// No description provided for @optCardBrowserCaptureSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Automatically catch browser downloads and sync capture rules with the extension.'**
  String get optCardBrowserCaptureSubtitle;

  /// No description provided for @optBrowserCaptureEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable browser download capture'**
  String get optBrowserCaptureEnabled;

  /// No description provided for @optBrowserRulesLink.
  ///
  /// In en, this message translates to:
  /// **'Configure captured extensions, minimum file size, and excluded hosts in File types'**
  String get optBrowserRulesLink;

  /// No description provided for @btnOpenFileTypes.
  ///
  /// In en, this message translates to:
  /// **'Open File types'**
  String get btnOpenFileTypes;

  /// No description provided for @optCardBrowsersTitle.
  ///
  /// In en, this message translates to:
  /// **'Detected browsers'**
  String get optCardBrowsersTitle;

  /// No description provided for @optCardBrowsersSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Connect the NovaDrop extension in each browser you use.'**
  String get optCardBrowsersSubtitle;

  /// No description provided for @btnOpenSetupGuide.
  ///
  /// In en, this message translates to:
  /// **'Setup guide'**
  String get btnOpenSetupGuide;

  /// No description provided for @tabVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get tabVideo;

  /// No description provided for @videoToolsHelperIntro.
  ///
  /// In en, this message translates to:
  /// **'Video downloads need two small helper tools (yt-dlp and ffmpeg, about 90 MB in total).'**
  String get videoToolsHelperIntro;

  /// No description provided for @btnInstallNow.
  ///
  /// In en, this message translates to:
  /// **'Install now'**
  String get btnInstallNow;

  /// No description provided for @btnRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get btnRetry;

  /// No description provided for @btnChooseFileManually.
  ///
  /// In en, this message translates to:
  /// **'Choose file manually...'**
  String get btnChooseFileManually;

  /// No description provided for @videoToolsStateReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get videoToolsStateReady;

  /// No description provided for @videoToolsStateDownloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading {tool}...'**
  String videoToolsStateDownloading(String tool);

  /// No description provided for @videoToolsStateExtracting.
  ///
  /// In en, this message translates to:
  /// **'Extracting {tool}...'**
  String videoToolsStateExtracting(String tool);

  /// No description provided for @videoToolsStateVerifying.
  ///
  /// In en, this message translates to:
  /// **'Verifying {tool}...'**
  String videoToolsStateVerifying(String tool);

  /// No description provided for @videoToolsProgressLine.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} - {speed}'**
  String videoToolsProgressLine(String done, String total, String speed);

  /// No description provided for @videoToolsProgressUnknownTotal.
  ///
  /// In en, this message translates to:
  /// **'{done} - {speed}'**
  String videoToolsProgressUnknownTotal(String done, String speed);

  /// No description provided for @videoToolsSelectFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Select {tool} executable'**
  String videoToolsSelectFileTitle(String tool);

  /// No description provided for @videoToolsAnalyzeDisabledHint.
  ///
  /// In en, this message translates to:
  /// **'Install yt-dlp and ffmpeg above to analyze and download videos.'**
  String get videoToolsAnalyzeDisabledHint;

  /// No description provided for @videoToolsPathUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {tool} path.'**
  String videoToolsPathUpdated(String tool);

  /// No description provided for @optCardVideoToolsTitle.
  ///
  /// In en, this message translates to:
  /// **'Video helper tools'**
  String get optCardVideoToolsTitle;

  /// No description provided for @optCardVideoToolsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Manage yt-dlp and ffmpeg used for video analysis and stream merging.'**
  String get optCardVideoToolsSubtitle;

  /// No description provided for @btnCheckForUpdate.
  ///
  /// In en, this message translates to:
  /// **'Check for update'**
  String get btnCheckForUpdate;

  /// No description provided for @btnUpdatingYtDlp.
  ///
  /// In en, this message translates to:
  /// **'Updating...'**
  String get btnUpdatingYtDlp;

  /// No description provided for @btnRemoveTools.
  ///
  /// In en, this message translates to:
  /// **'Remove tools'**
  String get btnRemoveTools;

  /// No description provided for @videoToolsRemoveConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove video tools?'**
  String get videoToolsRemoveConfirmTitle;

  /// No description provided for @videoToolsRemoveConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Delete yt-dlp and ffmpeg from NovaDrop\'s tools folder? You can install them again anytime.'**
  String get videoToolsRemoveConfirmBody;

  /// No description provided for @videoToolsNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'Not installed'**
  String get videoToolsNotInstalled;

  /// No description provided for @videoToolsUpdateResult.
  ///
  /// In en, this message translates to:
  /// **'yt-dlp: {message}'**
  String videoToolsUpdateResult(String message);

  /// No description provided for @aboutThirdPartyTitle.
  ///
  /// In en, this message translates to:
  /// **'Third-party tools'**
  String get aboutThirdPartyTitle;

  /// No description provided for @aboutThirdPartyBody.
  ///
  /// In en, this message translates to:
  /// **'Optional video downloads use yt-dlp (The Unlicense) and FFmpeg (GPL/LGPL, built by the yt-dlp FFmpeg-Builds project), executed strictly as separate programs. See docs/third-party.md for full license and source details.'**
  String get aboutThirdPartyBody;

  /// No description provided for @captureReadingFileInfo.
  ///
  /// In en, this message translates to:
  /// **'Reading file info...'**
  String get captureReadingFileInfo;

  /// No description provided for @captureProbeFailedWarning.
  ///
  /// In en, this message translates to:
  /// **'Could not read file info'**
  String get captureProbeFailedWarning;

  /// No description provided for @videoReadingInfo.
  ///
  /// In en, this message translates to:
  /// **'Reading video info...'**
  String get videoReadingInfo;

  /// No description provided for @tabDownloadStatus.
  ///
  /// In en, this message translates to:
  /// **'Download status'**
  String get tabDownloadStatus;

  /// No description provided for @tabSpeedLimit.
  ///
  /// In en, this message translates to:
  /// **'Speed limit'**
  String get tabSpeedLimit;

  /// No description provided for @tabWhenFinished.
  ///
  /// In en, this message translates to:
  /// **'When finished'**
  String get tabWhenFinished;

  /// No description provided for @statusReceivingData.
  ///
  /// In en, this message translates to:
  /// **'Receiving data'**
  String get statusReceivingData;

  /// No description provided for @metricFileSize.
  ///
  /// In en, this message translates to:
  /// **'File size'**
  String get metricFileSize;

  /// No description provided for @metricResumeCapability.
  ///
  /// In en, this message translates to:
  /// **'Resume capability'**
  String get metricResumeCapability;

  /// No description provided for @metricSavingTo.
  ///
  /// In en, this message translates to:
  /// **'Saving to'**
  String get metricSavingTo;

  /// No description provided for @metricPeers.
  ///
  /// In en, this message translates to:
  /// **'Peers'**
  String get metricPeers;

  /// No description provided for @metricSeeds.
  ///
  /// In en, this message translates to:
  /// **'Seeds'**
  String get metricSeeds;

  /// No description provided for @metricStage.
  ///
  /// In en, this message translates to:
  /// **'Stage'**
  String get metricStage;

  /// No description provided for @valueYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get valueYes;

  /// No description provided for @valueNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get valueNo;

  /// No description provided for @tooltipHideDownloadKeepsRunning.
  ///
  /// In en, this message translates to:
  /// **'Download keeps running'**
  String get tooltipHideDownloadKeepsRunning;

  /// No description provided for @labelLimitSpeedForDownload.
  ///
  /// In en, this message translates to:
  /// **'Limit speed for this download'**
  String get labelLimitSpeedForDownload;

  /// No description provided for @radioShowCompletionDialog.
  ///
  /// In en, this message translates to:
  /// **'Show completion dialog'**
  String get radioShowCompletionDialog;

  /// No description provided for @radioCloseThisWindow.
  ///
  /// In en, this message translates to:
  /// **'Close this window'**
  String get radioCloseThisWindow;

  /// No description provided for @checkOpenFileWhenDone.
  ///
  /// In en, this message translates to:
  /// **'Open the file'**
  String get checkOpenFileWhenDone;

  /// No description provided for @checkOpenFolderWhenDone.
  ///
  /// In en, this message translates to:
  /// **'Open the folder'**
  String get checkOpenFolderWhenDone;

  /// No description provided for @footerShowWindowOnStart.
  ///
  /// In en, this message translates to:
  /// **'Show this window when a download starts'**
  String get footerShowWindowOnStart;

  /// No description provided for @progressCompleteHeading.
  ///
  /// In en, this message translates to:
  /// **'Download complete'**
  String get progressCompleteHeading;

  /// No description provided for @metricTimeTaken.
  ///
  /// In en, this message translates to:
  /// **'Time taken'**
  String get metricTimeTaken;

  /// No description provided for @metricAverageSpeed.
  ///
  /// In en, this message translates to:
  /// **'Average speed'**
  String get metricAverageSpeed;

  /// No description provided for @progressFailedHeading.
  ///
  /// In en, this message translates to:
  /// **'Download failed'**
  String get progressFailedHeading;

  /// No description provided for @progressDaemonNotRunning.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop is not running'**
  String get progressDaemonNotRunning;

  /// No description provided for @actionShowProgressWindow.
  ///
  /// In en, this message translates to:
  /// **'Show progress window'**
  String get actionShowProgressWindow;

  /// No description provided for @optShowProgressWindow.
  ///
  /// In en, this message translates to:
  /// **'Show a progress window when a download starts'**
  String get optShowProgressWindow;

  /// No description provided for @optShowCompletionDialog.
  ///
  /// In en, this message translates to:
  /// **'Show a completion dialog'**
  String get optShowCompletionDialog;

  /// No description provided for @optKeepProgressStandby.
  ///
  /// In en, this message translates to:
  /// **'Keep a progress window ready for instant display'**
  String get optKeepProgressStandby;

  /// No description provided for @optMaxProgressWindows.
  ///
  /// In en, this message translates to:
  /// **'Maximum progress windows at once'**
  String get optMaxProgressWindows;

  /// No description provided for @videoStageDownloadingVideo.
  ///
  /// In en, this message translates to:
  /// **'Downloading video'**
  String get videoStageDownloadingVideo;

  /// No description provided for @videoStageDownloadingAudio.
  ///
  /// In en, this message translates to:
  /// **'Downloading audio'**
  String get videoStageDownloadingAudio;

  /// No description provided for @videoStageMerging.
  ///
  /// In en, this message translates to:
  /// **'Merging video & audio'**
  String get videoStageMerging;

  /// No description provided for @statusPausing.
  ///
  /// In en, this message translates to:
  /// **'Pausing...'**
  String get statusPausing;

  /// No description provided for @statusCancelling.
  ///
  /// In en, this message translates to:
  /// **'Cancelling...'**
  String get statusCancelling;

  /// No description provided for @statusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get statusCancelled;

  /// No description provided for @statusDiskSlowWaiting.
  ///
  /// In en, this message translates to:
  /// **'Disk is slow, waiting...'**
  String get statusDiskSlowWaiting;

  /// No description provided for @bannerDaemonNotResponding.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop daemon is not responding'**
  String get bannerDaemonNotResponding;

  /// No description provided for @btnRestartDaemon.
  ///
  /// In en, this message translates to:
  /// **'Restart daemon'**
  String get btnRestartDaemon;

  /// No description provided for @btnOpenDiagnostics.
  ///
  /// In en, this message translates to:
  /// **'Open diagnostics'**
  String get btnOpenDiagnostics;

  /// No description provided for @optStartAtLogin.
  ///
  /// In en, this message translates to:
  /// **'Start NovaDrop when I log in'**
  String get optStartAtLogin;

  /// No description provided for @optUseCustomTitleBar.
  ///
  /// In en, this message translates to:
  /// **'Use custom title bar'**
  String get optUseCustomTitleBar;

  /// No description provided for @optAssociateMagnetTorrent.
  ///
  /// In en, this message translates to:
  /// **'Associate magnet: links and .torrent files'**
  String get optAssociateMagnetTorrent;

  /// No description provided for @optAssociateSuccess.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop is now the default handler for magnet: links and .torrent files.'**
  String get optAssociateSuccess;

  /// No description provided for @optAssociateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not update default handlers (xdg-mime unavailable or failed).'**
  String get optAssociateFailed;

  /// No description provided for @dialogTorrentAllowBodyLinux.
  ///
  /// In en, this message translates to:
  /// **'Torrents connect directly to other people over the network. Make sure your firewall permits peer-to-peer connections if downloads stay stalled. You only see this once.'**
  String get dialogTorrentAllowBodyLinux;

  /// No description provided for @linuxTrayMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'System tray not available'**
  String get linuxTrayMissingTitle;

  /// No description provided for @linuxTrayMissingBody.
  ///
  /// In en, this message translates to:
  /// **'No system tray host was detected in this desktop session. Closing the window will exit NovaDrop instead of hiding to the tray. On GNOME, install and enable the AppIndicator and KStatusNotifierItem Support extension to enable the tray icon.'**
  String get linuxTrayMissingBody;

  /// No description provided for @linuxBrowserSandboxedNote.
  ///
  /// In en, this message translates to:
  /// **'Sandboxed browser ({kind}): Snap and Flatpak browsers restrict access to host binaries and may not reach NovaDrop\'s native messaging host.'**
  String linuxBrowserSandboxedNote(String kind);

  /// No description provided for @linuxAppImageMenuTitle.
  ///
  /// In en, this message translates to:
  /// **'Add NovaDrop to the application menu?'**
  String get linuxAppImageMenuTitle;

  /// No description provided for @linuxAppImageMenuBody.
  ///
  /// In en, this message translates to:
  /// **'Create a desktop launcher so NovaDrop appears in your application menu and can open magnet: links and .torrent files.'**
  String get linuxAppImageMenuBody;

  /// No description provided for @linuxAppImageMenuAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to menu'**
  String get linuxAppImageMenuAdd;

  /// No description provided for @linuxAppImageMenuAdded.
  ///
  /// In en, this message translates to:
  /// **'NovaDrop was added to your application menu.'**
  String get linuxAppImageMenuAdded;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'bn', 'en', 'hi', 'ur'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'bn':
      return AppLocalizationsBn();
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
    case 'ur':
      return AppLocalizationsUr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
