// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'NovaDrop';

  @override
  String get menuTasks => 'Tasks';

  @override
  String get menuTasksAccel => '&Tasks';

  @override
  String get menuFile => 'File';

  @override
  String get menuFileAccel => '&File';

  @override
  String get menuDownloads => 'Downloads';

  @override
  String get menuDownloadsAccel => '&Downloads';

  @override
  String get menuView => 'View';

  @override
  String get menuViewAccel => '&View';

  @override
  String get menuHelp => 'Help';

  @override
  String get menuHelpAccel => '&Help';

  @override
  String get menuTheme => 'Theme';

  @override
  String get menuLanguage => 'Language';

  @override
  String get actionAddUrl => 'Add URL';

  @override
  String get actionVideo => 'Video';

  @override
  String get actionDownloadVideo => 'Download video...';

  @override
  String get actionTorrent => 'Torrent';

  @override
  String get actionAddTorrent => 'Add torrent...';

  @override
  String get actionResume => 'Resume';

  @override
  String get actionPause => 'Pause';

  @override
  String get actionStop => 'Stop';

  @override
  String get actionStopAll => 'Stop All';

  @override
  String get actionPauseAll => 'Pause all';

  @override
  String get actionResumeAll => 'Resume all';

  @override
  String get actionDelete => 'Delete';

  @override
  String get actionDeleteCompleted => 'Delete Completed';

  @override
  String get actionOptions => 'Options';

  @override
  String get actionScheduler => 'Scheduler';

  @override
  String get actionStartQueue => 'Start Queue';

  @override
  String get actionStopQueue => 'Stop Queue';

  @override
  String get actionOpen => 'Open';

  @override
  String get actionOpenFolder => 'Open folder';

  @override
  String get actionRedownload => 'Redownload';

  @override
  String get actionMoveToQueue => 'Move to queue';

  @override
  String actionMoveToQueueNamed(String queueName) {
    return 'Move to queue: $queueName';
  }

  @override
  String get actionCopyAddress => 'Copy address';

  @override
  String get actionProperties => 'Properties';

  @override
  String get actionRefresh => 'Refresh';

  @override
  String get actionExit => 'Exit';

  @override
  String get actionAbout => 'About NovaDrop';

  @override
  String get actionKeyboardShortcuts => 'Keyboard shortcuts';

  @override
  String get categoryAll => 'All Downloads';

  @override
  String get categoryCompressed => 'Compressed';

  @override
  String get categoryDocuments => 'Documents';

  @override
  String get categoryMusic => 'Music';

  @override
  String get categoryPrograms => 'Programs';

  @override
  String get categoryVideo => 'Video';

  @override
  String get categoryGeneral => 'General';

  @override
  String get filterUnfinished => 'Unfinished';

  @override
  String get filterFinished => 'Finished';

  @override
  String get sectionCategories => 'Categories';

  @override
  String get sectionQueues => 'Queues';

  @override
  String get queueMainDefault => 'Main';

  @override
  String sidebarRowSemantics(String label, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count downloads',
      one: '1 download',
      zero: 'no downloads',
    );
    return '$label, $_temp0';
  }

  @override
  String get colFileName => 'File name';

  @override
  String get colSize => 'Size';

  @override
  String get colStatus => 'Status';

  @override
  String get colTimeLeft => 'Time left';

  @override
  String get colTransferRate => 'Transfer rate';

  @override
  String get colLastTry => 'Last try';

  @override
  String get colDescription => 'Description';

  @override
  String get emptyDownloadsView => 'No downloads in this view';

  @override
  String get statusDownloading => 'Downloading';

  @override
  String get statusPaused => 'Paused';

  @override
  String get statusQueued => 'Queued';

  @override
  String get statusCompleted => 'Completed';

  @override
  String get statusError => 'Error';

  @override
  String get statusRunning => 'Running';

  @override
  String get statusPending => 'Pending';

  @override
  String get statusDoneShort => 'Done';

  @override
  String get statusErrorShort => 'Error';

  @override
  String statusProgressBadge(String percent, String status) {
    return '$percent% $status';
  }

  @override
  String get sizeUnknown => 'Unknown';

  @override
  String get statusConnected => 'Daemon connected';

  @override
  String get statusConnecting => 'Connecting';

  @override
  String get statusDisconnected => 'Daemon disconnected';

  @override
  String statusRetryHint(String status) {
    return '$status (click to retry)';
  }

  @override
  String statusActiveTotal(int activeCount, int totalCount) {
    String _temp0 = intl.Intl.pluralLogic(
      activeCount,
      locale: localeName,
      other: '$activeCount active',
      one: '1 active',
    );
    String _temp1 = intl.Intl.pluralLogic(
      totalCount,
      locale: localeName,
      other: '$totalCount downloads',
      one: '1 download',
      zero: '0 downloads',
    );
    return '$_temp0  |  $_temp1';
  }

  @override
  String statusSpeedLabel(String speed) {
    return 'Speed: $speed';
  }

  @override
  String get speedZero => '0 B/s';

  @override
  String btnCancelAction(String action) {
    return 'Cancel $action';
  }

  @override
  String get snackCopiedUrl => 'Copied URL to clipboard';

  @override
  String snackFileNotFound(String path) {
    return 'File not found on disk: $path';
  }

  @override
  String deleteConfirmTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete $count downloads',
      one: 'Delete download',
    );
    return '$_temp0';
  }

  @override
  String deleteConfirmBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove $count entries from the download list?',
      one: 'Remove this entry from the download list?',
    );
    return '$_temp0';
  }

  @override
  String get deleteAlsoFromDisk => 'Also delete downloaded files from disk';

  @override
  String get dialogPropertiesTitle => 'Download Properties';

  @override
  String get propFileName => 'File name';

  @override
  String get propUrl => 'URL';

  @override
  String get propFinalUrl => 'Final URL';

  @override
  String get propSavedPath => 'Saved path';

  @override
  String get propCategory => 'Category';

  @override
  String get propQueue => 'Queue';

  @override
  String get propStatus => 'Status';

  @override
  String get propSize => 'Size';

  @override
  String get propConnections => 'Connections';

  @override
  String get propCreated => 'Created';

  @override
  String get propError => 'Error';

  @override
  String aboutBody(String version) {
    return 'NovaDrop $version\n\nA free, open-source multi-segment desktop download manager built with a Go daemon engine and a Flutter Material 3 interface.';
  }

  @override
  String get dialogShortcutsTitle => 'Keyboard shortcuts';

  @override
  String get shortcutAddUrl => 'Add URL';

  @override
  String get shortcutPauseResume => 'Pause / Resume selected';

  @override
  String get shortcutOpenOrProgress => 'Open file / Progress dialog';

  @override
  String get shortcutDeleteSelected => 'Delete selected downloads';

  @override
  String get shortcutSelectAll => 'Select all visible downloads';

  @override
  String get shortcutRefreshList => 'Refresh list from daemon';

  @override
  String get shortcutOpenMenuBar => 'Open top menu bar';

  @override
  String get btnStartNow => 'Start now';

  @override
  String get btnStartDownload => 'Start Download';

  @override
  String get btnDownloadLater => 'Download later';

  @override
  String get btnCancel => 'Cancel';

  @override
  String get btnHide => 'Hide';

  @override
  String get btnSave => 'Save';

  @override
  String get btnClose => 'Close';

  @override
  String get btnBrowse => 'Browse';

  @override
  String get btnApply => 'Apply';

  @override
  String get btnResumeExisting => 'Resume existing';

  @override
  String get btnAddAnyway => 'Add anyway';

  @override
  String get btnNew => 'New';

  @override
  String get btnLoad => 'Load';

  @override
  String get btnLoading => 'Loading...';

  @override
  String get btnStart => 'Start';

  @override
  String get btnStarting => 'Starting...';

  @override
  String get btnAnalyze => 'Analyze';

  @override
  String get btnAnalyzing => 'Analyzing...';

  @override
  String get btnInstallTools => 'Install tools';

  @override
  String get btnInstalling => 'Installing...';

  @override
  String get btnSelectAll => 'Select all';

  @override
  String get btnClear => 'Clear';

  @override
  String get btnStartTorrent => 'Start Torrent';

  @override
  String get btnContinue => 'Continue';

  @override
  String get errDaemonNotConnected => 'Daemon is not connected';

  @override
  String get dialogAddUrlTitle => 'Add URL';

  @override
  String get labelDownloadUrl => 'Download URL';

  @override
  String get labelAddressUrl => 'Address (URL)';

  @override
  String get errEnterUrl => 'Enter a URL';

  @override
  String get errEnterValidHttpUrl => 'Enter a valid http:// or https:// URL';

  @override
  String get labelFileName => 'File name';

  @override
  String get labelCategory => 'Category';

  @override
  String get labelSaveTo => 'Save to';

  @override
  String get labelSaveToFolder => 'Save to folder';

  @override
  String get labelDescription => 'Description';

  @override
  String get labelDescriptionOptional => 'Description (optional)';

  @override
  String get btnLoginAndHeaders => 'Login and custom headers';

  @override
  String get labelUsername => 'Username';

  @override
  String get labelPassword => 'Password';

  @override
  String get labelReferer => 'Referer';

  @override
  String get labelCookie => 'Cookie';

  @override
  String get labelExtraHeaders => 'Extra headers (one Key: Value per line)';

  @override
  String get dialogSelectDownloadFolder => 'Select download folder';

  @override
  String get probeInProgress => 'Probing remote file...';

  @override
  String probeFailed(String error) {
    return 'Probe failed: $error';
  }

  @override
  String probeSize(String size) {
    return 'Size: $size';
  }

  @override
  String probeResumeSupported(String supported) {
    String _temp0 = intl.Intl.selectLogic(supported, {
      'yes': 'yes',
      'other': 'no',
    });
    return 'Resume supported: $_temp0';
  }

  @override
  String get dialogDuplicateTitle => 'Duplicate download';

  @override
  String dialogDuplicateBody(String fileName) {
    return 'An unfinished download for \"$fileName\" already exists. Would you like to resume the existing entry or add a new copy?';
  }

  @override
  String get dialogCaptureTitle => 'Download File Info';

  @override
  String get dialogChooseDownloadFolder => 'Choose download folder';

  @override
  String get labelSavePath => 'Save path';

  @override
  String captureDontAskSite(String host) {
    return 'Don\'t ask again for $host';
  }

  @override
  String get captureDontAskThisSite => 'Don\'t ask again for this site';

  @override
  String get captureAlwaysStartImmediately => 'Always start immediately';

  @override
  String get dialogProgressTitle => 'Download Progress';

  @override
  String get progressDownloadMissing =>
      'This download is no longer in the list.';

  @override
  String get metricStatus => 'Status';

  @override
  String get metricConnections => 'Connections';

  @override
  String get metricDownloaded => 'Downloaded';

  @override
  String get metricTransferRate => 'Transfer rate';

  @override
  String get metricTimeLeft => 'Time left';

  @override
  String get metricSegments => 'Segments';

  @override
  String get labelConnectionSegments => 'Connection segments';

  @override
  String get segmentsSingleStream => 'Single stream';

  @override
  String segmentsSliceCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count slices',
      one: '1 slice',
    );
    return '$_temp0';
  }

  @override
  String segmentsBarSemantics(int count, String percent) {
    return 'Segments bar showing $count slices, $percent percent complete';
  }

  @override
  String get labelOpenWhenDone => 'Open when done';

  @override
  String get labelSpeedLimitKBs => 'Speed limit (KB/s):';

  @override
  String get semanticsPerDownloadSpeedLimit =>
      'Per-download speed limit in kilobytes per second';

  @override
  String get dialogSchedulerTitle => 'Scheduler';

  @override
  String queueDefaultName(int number) {
    return 'Queue $number';
  }

  @override
  String get errStartTimeFormat =>
      'Start time must be HH:MM (24-hour) or empty';

  @override
  String get errStopTimeFormat => 'Stop time must be HH:MM (24-hour) or empty';

  @override
  String get tooltipDeleteQueue => 'Delete queue';

  @override
  String get labelNoQueues => 'No queues available';

  @override
  String get labelQueueName => 'Queue name';

  @override
  String get labelEnabled => 'Enabled';

  @override
  String get labelStartTime => 'Start time (HH:MM)';

  @override
  String get labelStopTime => 'Stop time (HH:MM)';

  @override
  String get labelActiveDays => 'Active days';

  @override
  String get weekdaySun => 'Sun';

  @override
  String get weekdayMon => 'Mon';

  @override
  String get weekdayTue => 'Tue';

  @override
  String get weekdayWed => 'Wed';

  @override
  String get weekdayThu => 'Thu';

  @override
  String get weekdayFri => 'Fri';

  @override
  String get weekdaySat => 'Sat';

  @override
  String get labelMaxConcurrent => 'Max concurrent downloads:';

  @override
  String get labelWhenQueueFinishes => 'When queue finishes';

  @override
  String get finishActionNone => 'Do nothing';

  @override
  String get finishActionExitApp => 'Exit NovaDrop';

  @override
  String get finishActionSleep => 'Sleep computer (60s warning)';

  @override
  String get finishActionHibernate => 'Hibernate computer (60s warning)';

  @override
  String get finishActionShutdown => 'Shut down computer (60s warning)';

  @override
  String get btnStartQueueNow => 'Start queue now';

  @override
  String get btnStopQueue => 'Stop queue';

  @override
  String get dialogOptionsTitle => 'Options';

  @override
  String get tabGeneral => 'General';

  @override
  String get tabConnection => 'Connection';

  @override
  String get tabFileTypes => 'File types';

  @override
  String get tabSaveTo => 'Save to';

  @override
  String get tabAppearance => 'Appearance';

  @override
  String get dialogSelectFolder => 'Select folder';

  @override
  String get labelDefaultDownloadsFolder => 'Default downloads folder';

  @override
  String get optStartWithWindows => 'Start NovaDrop with Windows';

  @override
  String get optMinimizeToTray => 'Minimize to system tray when closing window';

  @override
  String get optAskBeforeStart =>
      'Show Download File Info dialog before starting';

  @override
  String get optKeepDaemonRunning =>
      'Keep background daemon running when exiting UI';

  @override
  String get optDefaultMaxConns => 'Default max connections per download:';

  @override
  String get optGlobalSpeedLimit => 'Global speed limit (KB/s, 0 = unlimited)';

  @override
  String get optPerDownloadLimit => 'Per-download limit (KB/s, 0 = unlimited)';

  @override
  String get labelProxy => 'Proxy';

  @override
  String get proxyNone => 'No proxy (direct)';

  @override
  String get proxySystem => 'Use system proxy';

  @override
  String get proxyCustom => 'Custom proxy';

  @override
  String get labelProxyAddress => 'Proxy address (host:port)';

  @override
  String get labelDefaultUserAgent => 'Default User-Agent';

  @override
  String get sectionBitTorrent => 'BitTorrent settings';

  @override
  String get optTorrentEnabled => 'Enable BitTorrent downloads';

  @override
  String get errTorrentsDisabled =>
      'BitTorrent downloads are disabled in Options.';

  @override
  String get dialogTorrentAllowTitle => 'Allow torrent connections?';

  @override
  String get dialogTorrentAllowBody =>
      'Torrents connect directly to other people. Windows may ask you to allow NovaDrop through the firewall. Choose \'Private networks\' (home or work). You only see this once.';

  @override
  String get optTorrentListenPort => 'Listen port (0 = random)';

  @override
  String get optTorrentUploadLimit => 'Upload limit (KB/s, 0 = unlimited)';

  @override
  String get optSeedAfterFinish =>
      'Seed after finish until ratio or time limit';

  @override
  String get optStopAtRatio => 'Stop at ratio';

  @override
  String get optStopAfterMinutes => 'Stop after minutes (0 = none)';

  @override
  String get optCapturedExtensions =>
      'Captured file extensions (comma separated)';

  @override
  String get optMinCaptureSize => 'Minimum file size to capture (KB)';

  @override
  String get optExcludedHosts => 'Excluded hosts (one per line)';

  @override
  String hintDefaultCategoryFolder(String category) {
    return 'Default ($category subfolder)';
  }

  @override
  String get themeSystem => 'System';

  @override
  String get themeFollowSystem => 'Follow system';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get dialogVideoTitle => 'Download video';

  @override
  String get errValidVideoUrl =>
      'Enter a valid http:// or https:// video page URL';

  @override
  String get dialogSelectVideoFolder => 'Select video save folder';

  @override
  String videoToolsMissing(String tools) {
    return 'External video tools missing ($tools).';
  }

  @override
  String get labelVideoPageUrl => 'Video page URL';

  @override
  String get videoUntitled => 'Untitled video';

  @override
  String videoFormatsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count quality options found',
      one: '1 quality option found',
    );
    return '$_temp0';
  }

  @override
  String get labelFormatQuality => 'Format / Quality';

  @override
  String get labelSaveFolder => 'Save folder';

  @override
  String get dialogAddTorrentTitle => 'Add Torrent';

  @override
  String get errValidMagnetOrTorrent =>
      'Enter a valid magnet:? URI or pick a .torrent file';

  @override
  String get dialogSelectTorrentFile => 'Select .torrent file';

  @override
  String get dialogSelectDestFolder => 'Select destination folder';

  @override
  String get errSelectAtLeastOneFile => 'Select at least one file to download';

  @override
  String get labelMagnetUri => 'Magnet URI';

  @override
  String get labelMagnetLink => 'Magnet link';

  @override
  String get btnTorrentFile => '.torrent...';

  @override
  String torrentSelectedSize(String size) {
    return 'Selected: $size';
  }

  @override
  String torrentPeersSummary(int peers, int seeds) {
    return 'Peers: $peers (Seeds: $seeds)';
  }

  @override
  String torrentDownSpeed(String speed) {
    return 'Down: $speed';
  }

  @override
  String torrentUpSpeed(String speed) {
    return 'Up: $speed';
  }

  @override
  String torrentRatio(String ratio) {
    return 'Ratio: $ratio';
  }

  @override
  String get tabFiles => 'Files';

  @override
  String get tabPeers => 'Peers';

  @override
  String get tabTrackers => 'Trackers';

  @override
  String get torrentNoFiles => 'No files';

  @override
  String get torrentNoPeers => 'No active peers connected';

  @override
  String get torrentUnknownClient => 'Unknown client';

  @override
  String get torrentNoTrackers => 'No trackers (DHT / PEX only)';

  @override
  String get trayShowApp => 'Show NovaDrop';

  @override
  String get traySpeedLimit => 'Speed limit';

  @override
  String get trayUnlimited => 'Unlimited';

  @override
  String get dialogLanguagePickerTitle => 'Choose your language';

  @override
  String get dialogLanguagePickerSubtitle =>
      'Select the interface language for NovaDrop. You can change this anytime in Options.';

  @override
  String get langMachineNote =>
      'Non-English translations are machine-assisted and welcome native review.';

  @override
  String get emptyDownloadsTitle => 'No downloads yet';

  @override
  String get emptyDownloadsSubtitle => 'Paste a link or click Add URL to start';

  @override
  String get btnPasteFromClipboard => 'Paste from clipboard';

  @override
  String get snackClipboardNoUrl => 'No valid link found in clipboard';

  @override
  String get dropZoneTitle => 'Drop to download';

  @override
  String get dropZoneSubtitle =>
      'Release a .torrent file or link anywhere on the window';

  @override
  String get tooltipMinimize => 'Minimize';

  @override
  String get tooltipMaximize => 'Maximize';

  @override
  String get tooltipRestore => 'Restore';

  @override
  String get tooltipClose => 'Close';

  @override
  String get tooltipCollapseSidebar => 'Collapse sidebar';

  @override
  String get tooltipExpandSidebar => 'Expand sidebar';

  @override
  String get statusChipConnected => 'Connected';

  @override
  String get statusChipConnecting => 'Connecting...';

  @override
  String get statusChipOffline => 'Offline — click to retry';

  @override
  String statusActiveCount(int count) {
    return '$count active';
  }

  @override
  String statusTotalCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count downloads',
      one: '1 download',
    );
    return '$_temp0';
  }

  @override
  String get timeJustNow => 'Just now';

  @override
  String timeMinutesAgo(int count) {
    return '$count min ago';
  }

  @override
  String timeHoursAgo(int count) {
    return '$count hr ago';
  }

  @override
  String timeDaysAgo(int count) {
    return '${count}d ago';
  }

  @override
  String get menuColumnsHeader => 'Visible columns';

  @override
  String get sectionStatus => 'Status';

  @override
  String get optCardStorageTitle => 'Storage';

  @override
  String get optCardStorageSubtitle =>
      'Choose where new downloads are saved by default.';

  @override
  String get optCardBehaviorTitle => 'Startup & behavior';

  @override
  String get optCardBehaviorSubtitle =>
      'Control how NovaDrop starts, closes, and confirms browser captures.';

  @override
  String get optCardSpeedTitle => 'Connections & speed';

  @override
  String get optCardSpeedSubtitle =>
      'Tune parallel connections and bandwidth caps across downloads.';

  @override
  String get optCardNetworkTitle => 'Proxy & identity';

  @override
  String get optCardNetworkSubtitle =>
      'Configure HTTP proxy routing and default request headers.';

  @override
  String get optCardTorrentSubtitle =>
      'Manage peer-to-peer listening port, upload cap, and seeding limits.';

  @override
  String get optCardCaptureTitle => 'Browser capture rules';

  @override
  String get optCardCaptureSubtitle =>
      'Set file extensions, minimum size, and sites to skip automatically.';

  @override
  String get optCardSaveToTitle => 'Category folders';

  @override
  String get optCardSaveToSubtitle =>
      'Override the destination folder for each file type category.';

  @override
  String get optCardAppearanceTitle => 'Theme & language';

  @override
  String get optCardAppearanceSubtitle =>
      'Switch light or dark theme and interface language immediately.';

  @override
  String get actionBrowserIntegration => 'Browser integration...';

  @override
  String get tabBrowser => 'Browser';

  @override
  String get dialogBrowserSetupTitle => 'Catch downloads from your browser';

  @override
  String get dialogBrowserSetupSubtitle =>
      'Add the NovaDrop extension so downloads and videos open here automatically.';

  @override
  String get browserStatusConnected => 'Connected';

  @override
  String get browserStatusNotAdded => 'Not added';

  @override
  String btnAddToBrowser(String browser) {
    return 'Add to $browser';
  }

  @override
  String get btnSetUpManually => 'Set up manually';

  @override
  String get btnHideSteps => 'Hide steps';

  @override
  String get btnOpenExtensionsPage => 'Open extensions page';

  @override
  String get browserStepTurnOnDevMode => 'Turn on Developer mode';

  @override
  String get btnCopyExtensionPath => 'Copy extension folder path';

  @override
  String get btnOpenExtensionFolder => 'Open extension folder';

  @override
  String get browserStepLoadUnpacked =>
      'Click \'Load unpacked\' and pick this folder';

  @override
  String get browserStepLoadTemporary =>
      'Click \'Load Temporary Add-on\' and pick manifest.json in this folder';

  @override
  String get browserWaitingForExtension => 'Waiting for the extension...';

  @override
  String get browserConnectedTryDownload =>
      'Connected! Try downloading a file.';

  @override
  String get btnTestBrowser => 'Test';

  @override
  String get tooltipTestDownloadDisabled =>
      'Test download link is not configured yet';

  @override
  String get btnRemindMeLater => 'Remind me later';

  @override
  String get btnDontShowAgain => 'Don\'t show again';

  @override
  String get btnDone => 'Done';

  @override
  String get browserHostMissingWarning =>
      'Browser messaging host registration is missing or out of date.';

  @override
  String get btnRepairHost => 'Repair';

  @override
  String get btnRepairingHost => 'Repairing...';

  @override
  String get browserHostRepaired => 'Browser messaging host repaired.';

  @override
  String get browserNoneDetected =>
      'No supported browsers were detected automatically.';

  @override
  String get snackExtensionPathCopied =>
      'Extension folder path copied to clipboard';

  @override
  String snackExtensionFolderMissing(String path) {
    return 'Extension folder not found: $path';
  }

  @override
  String get nudgeBrowserNotSetUp => 'Browser integration is not set up.';

  @override
  String get btnSetUpNow => 'Set up now';

  @override
  String get tooltipDismissBanner => 'Dismiss for 7 days';

  @override
  String get optCardBrowserCaptureTitle => 'Browser capture';

  @override
  String get optCardBrowserCaptureSubtitle =>
      'Automatically catch browser downloads and sync capture rules with the extension.';

  @override
  String get optBrowserCaptureEnabled => 'Enable browser download capture';

  @override
  String get optBrowserRulesLink =>
      'Configure captured extensions, minimum file size, and excluded hosts in File types';

  @override
  String get btnOpenFileTypes => 'Open File types';

  @override
  String get optCardBrowsersTitle => 'Detected browsers';

  @override
  String get optCardBrowsersSubtitle =>
      'Connect the NovaDrop extension in each browser you use.';

  @override
  String get btnOpenSetupGuide => 'Setup guide';

  @override
  String get tabVideo => 'Video';

  @override
  String get videoToolsHelperIntro =>
      'Video downloads need two small helper tools (yt-dlp and ffmpeg, about 90 MB in total).';

  @override
  String get btnInstallNow => 'Install now';

  @override
  String get btnRetry => 'Retry';

  @override
  String get btnChooseFileManually => 'Choose file manually...';

  @override
  String get videoToolsStateReady => 'Ready';

  @override
  String videoToolsStateDownloading(String tool) {
    return 'Downloading $tool...';
  }

  @override
  String videoToolsStateExtracting(String tool) {
    return 'Extracting $tool...';
  }

  @override
  String videoToolsStateVerifying(String tool) {
    return 'Verifying $tool...';
  }

  @override
  String videoToolsProgressLine(String done, String total, String speed) {
    return '$done of $total - $speed';
  }

  @override
  String videoToolsProgressUnknownTotal(String done, String speed) {
    return '$done - $speed';
  }

  @override
  String videoToolsSelectFileTitle(String tool) {
    return 'Select $tool executable';
  }

  @override
  String get videoToolsAnalyzeDisabledHint =>
      'Install yt-dlp and ffmpeg above to analyze and download videos.';

  @override
  String videoToolsPathUpdated(String tool) {
    return 'Updated $tool path.';
  }

  @override
  String get optCardVideoToolsTitle => 'Video helper tools';

  @override
  String get optCardVideoToolsSubtitle =>
      'Manage yt-dlp and ffmpeg used for video analysis and stream merging.';

  @override
  String get btnCheckForUpdate => 'Check for update';

  @override
  String get btnUpdatingYtDlp => 'Updating...';

  @override
  String get btnRemoveTools => 'Remove tools';

  @override
  String get videoToolsRemoveConfirmTitle => 'Remove video tools?';

  @override
  String get videoToolsRemoveConfirmBody =>
      'Delete yt-dlp and ffmpeg from NovaDrop\'s tools folder? You can install them again anytime.';

  @override
  String get videoToolsNotInstalled => 'Not installed';

  @override
  String videoToolsUpdateResult(String message) {
    return 'yt-dlp: $message';
  }

  @override
  String get aboutThirdPartyTitle => 'Third-party tools';

  @override
  String get aboutThirdPartyBody =>
      'Optional video downloads use yt-dlp (The Unlicense) and FFmpeg (GPL/LGPL, built by the yt-dlp FFmpeg-Builds project), executed strictly as separate programs. See docs/third-party.md for full license and source details.';

  @override
  String get captureReadingFileInfo => 'Reading file info...';

  @override
  String get captureProbeFailedWarning => 'Could not read file info';

  @override
  String get videoReadingInfo => 'Reading video info...';

  @override
  String get tabDownloadStatus => 'Download status';

  @override
  String get tabSpeedLimit => 'Speed limit';

  @override
  String get tabWhenFinished => 'When finished';

  @override
  String get statusReceivingData => 'Receiving data';

  @override
  String get metricFileSize => 'File size';

  @override
  String get metricResumeCapability => 'Resume capability';

  @override
  String get metricSavingTo => 'Saving to';

  @override
  String get metricPeers => 'Peers';

  @override
  String get metricSeeds => 'Seeds';

  @override
  String get metricStage => 'Stage';

  @override
  String get valueYes => 'Yes';

  @override
  String get valueNo => 'No';

  @override
  String get tooltipHideDownloadKeepsRunning => 'Download keeps running';

  @override
  String get labelLimitSpeedForDownload => 'Limit speed for this download';

  @override
  String get radioShowCompletionDialog => 'Show completion dialog';

  @override
  String get radioCloseThisWindow => 'Close this window';

  @override
  String get checkOpenFileWhenDone => 'Open the file';

  @override
  String get checkOpenFolderWhenDone => 'Open the folder';

  @override
  String get footerShowWindowOnStart =>
      'Show this window when a download starts';

  @override
  String get progressCompleteHeading => 'Download complete';

  @override
  String get metricTimeTaken => 'Time taken';

  @override
  String get metricAverageSpeed => 'Average speed';

  @override
  String get progressFailedHeading => 'Download failed';

  @override
  String get progressDaemonNotRunning => 'NovaDrop is not running';

  @override
  String get actionShowProgressWindow => 'Show progress window';

  @override
  String get optShowProgressWindow =>
      'Show a progress window when a download starts';

  @override
  String get optShowCompletionDialog => 'Show a completion dialog';

  @override
  String get optKeepProgressStandby =>
      'Keep a progress window ready for instant display';

  @override
  String get optMaxProgressWindows => 'Maximum progress windows at once';

  @override
  String get videoStageDownloadingVideo => 'Downloading video';

  @override
  String get videoStageDownloadingAudio => 'Downloading audio';

  @override
  String get videoStageMerging => 'Merging video & audio';

  @override
  String get statusPausing => 'Pausing...';

  @override
  String get statusCancelling => 'Cancelling...';

  @override
  String get statusCancelled => 'Cancelled';

  @override
  String get statusDiskSlowWaiting => 'Disk is slow, waiting...';

  @override
  String get bannerDaemonNotResponding => 'NovaDrop daemon is not responding';

  @override
  String get btnRestartDaemon => 'Restart daemon';

  @override
  String get btnOpenDiagnostics => 'Open diagnostics';

  @override
  String get optStartAtLogin => 'Start NovaDrop when I log in';

  @override
  String get optUseCustomTitleBar => 'Use custom title bar';

  @override
  String get optAssociateMagnetTorrent =>
      'Associate magnet: links and .torrent files';

  @override
  String get optAssociateSuccess =>
      'NovaDrop is now the default handler for magnet: links and .torrent files.';

  @override
  String get optAssociateFailed =>
      'Could not update default handlers (xdg-mime unavailable or failed).';

  @override
  String get dialogTorrentAllowBodyLinux =>
      'Torrents connect directly to other people over the network. Make sure your firewall permits peer-to-peer connections if downloads stay stalled. You only see this once.';

  @override
  String get linuxTrayMissingTitle => 'System tray not available';

  @override
  String get linuxTrayMissingBody =>
      'No system tray host was detected in this desktop session. Closing the window will exit NovaDrop instead of hiding to the tray. On GNOME, install and enable the AppIndicator and KStatusNotifierItem Support extension to enable the tray icon.';

  @override
  String linuxBrowserSandboxedNote(String kind) {
    return 'Sandboxed browser ($kind): Snap and Flatpak browsers restrict access to host binaries and may not reach NovaDrop\'s native messaging host.';
  }

  @override
  String get linuxAppImageMenuTitle => 'Add NovaDrop to the application menu?';

  @override
  String get linuxAppImageMenuBody =>
      'Create a desktop launcher so NovaDrop appears in your application menu and can open magnet: links and .torrent files.';

  @override
  String get linuxAppImageMenuAdd => 'Add to menu';

  @override
  String get linuxAppImageMenuAdded =>
      'NovaDrop was added to your application menu.';
}
