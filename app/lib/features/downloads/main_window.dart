/// NovaDrop desktop main window: custom 36 px title bar + inline menu bar,
/// 56 px Material Symbols toolbar, collapsible 240/56 px sidebar, virtualized
/// download table with drag-and-drop overlay, 28 px status bar, shortcuts,
/// first-run language picker, and unified modal dialog orchestration.
library;

import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/daemon_service.dart';
import '../../core/demo_data.dart';
import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/paths.dart';
import '../../core/platform_linux.dart';
import '../../core/theme.dart';
import '../../core/timeline_trace.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../add_url/add_url_dialog.dart';
import '../browser/browser_detector.dart';
import '../browser/browser_setup_dialog.dart';
import '../capture_dialog/capture_dialog.dart';
import '../language/language_picker_dialog.dart';
import '../options/options_dialog.dart';
import '../progress/progress_dialog.dart';
import '../progress/progress_window_launcher.dart';
import '../queues/scheduler_dialog.dart';
import '../torrents/add_torrent_dialog.dart';
import '../torrents/torrent_details_dialog.dart';
import '../tray/tray_service.dart';
import '../video/video_download_dialog.dart';
import 'category_sidebar.dart';
import 'download_table.dart';
import 'downloads_provider.dart';
import 'title_bar.dart';

const String _kSidebarWidthPref = 'novadrop.sidebar_width';
const String _kSidebarCollapsedPref = 'novadrop.sidebar_collapsed';
const String _kLanguageChosenPref = 'novadrop.language_chosen';
const String _kAppVersion = '1.0.1';

/// Root desktop window for NovaDrop.
class MainWindow extends ConsumerStatefulWidget {
  const MainWindow({
    super.key,
    this.startedForCapture = false,
    this.initialVideoRequestId,
    this.enableFirstRunPicker = true,
    this.initialLaunchTargets = const <String>[],
    this.initialUseCustomTitleBar = true,
  });

  final bool startedForCapture;
  final String? initialVideoRequestId;
  final bool enableFirstRunPicker;
  final List<String> initialLaunchTargets;
  final bool initialUseCustomTitleBar;

  @override
  ConsumerState<MainWindow> createState() => _MainWindowState();
}

class _MainWindowState extends ConsumerState<MainWindow>
    with WidgetsBindingObserver {
  double _sidebarWidth = NovaDimens.sidebarExpandedWidth;
  bool _sidebarCollapsed = false;
  bool _draggingOver = false;
  late bool _useCustomTitleBar;
  StreamSubscription<CaptureRequest>? _captureSub;
  StreamSubscription<VideoDetectedEvent>? _videoSub;
  StreamSubscription<({String target, String cmd})>? _uiCommandSub;
  StreamSubscription<List<String>>? _singleInstanceSub;
  ProviderSubscription<bool>? _standbyPrefSub;
  final ProgressWindowLauncher _progressLauncher = ProgressWindowLauncher();
  NovaTrayController? _tray;
  bool _captureDialogOpen = false;
  bool _videoDialogOpen = false;
  bool _checkedInitialVideoArg = false;
  bool _checkedFirstRunPicker = false;
  bool _nudgeDismissed = false;
  String _lastTrayLocale = '';
  final List<CaptureRequest> _captureQueue = <CaptureRequest>[];
  final Set<String> _handledVideoRequestIds = <String>{};

  @override
  void initState() {
    super.initState();
    _useCustomTitleBar = widget.initialUseCustomTitleBar;
    WidgetsBinding.instance.addObserver(this);
    TimelineTrace.startLagMonitor('main_ui');
    unawaited(_loadPrefs());

    if (!kIsWeb && Platform.isLinux) {
      _singleInstanceSub =
          LinuxSingleInstance.forwardedArgs.listen(_handleForwardedLaunchArgs);
    }

    // Start daemon connection & event subscriptions on the very first microtask
    // rather than waiting for post-frame, cutting cold --capture startup latency.
    unawaited(Future<void>.microtask(() {
      if (!mounted) return;
      if (!kDemoMode) {
        unawaited(ref.read(daemonServiceProvider.notifier).initialize());
      }
      final notifier = ref.read(downloadsProvider.notifier);
      notifier.onAutoOpenCompleted = _openFile;
      notifier.onAutoProgress = _handleAutoProgressItem;
      _captureSub = notifier.captureRequests.listen(_enqueueCapture);
      _videoSub = notifier.videoDetected.listen(_handleVideoDetected);
      _uiCommandSub = notifier.uiCommands.listen(_handleUiCommand);
      _standbyPrefSub = ref.listenManual<bool>(
        downloadsProvider.select((s) => s.settings.keepProgressStandby),
        (prev, next) {
          if (kDemoMode || !isDesktopWindowManaged) return;
          final api = ref.read(daemonServiceProvider).api;
          if (!next) {
            _progressLauncher.disposeStandby(api);
          } else {
            _progressLauncher.scheduleStandby(
              enabled: true,
              delay: const Duration(seconds: 2),
              api: api,
            );
          }
        },
      );
      if (!kDemoMode && isDesktopWindowManaged) {
        final keepStandby =
            ref.read(downloadsProvider).settings.keepProgressStandby;
        _progressLauncher.scheduleStandby(
          enabled: keepStandby,
          delay: const Duration(seconds: 3),
          api: ref.read(daemonServiceProvider).api,
        );
      }
    }));

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initTray();
      unawaited(_maybeShowFirstRunLanguagePicker());
      unawaited(_maybeShowAppImageMenuPrompt());
      if (widget.initialVideoRequestId != null &&
          widget.initialVideoRequestId!.isNotEmpty) {
        unawaited(_openInitialVideoRequest(widget.initialVideoRequestId!));
      }
      if (widget.initialLaunchTargets.isNotEmpty) {
        unawaited(_handleLaunchTargets(widget.initialLaunchTargets));
      }
    });
  }

  Future<void> _openInitialVideoRequest(String requestId) async {
    if (_checkedInitialVideoArg) return;
    _checkedInitialVideoArg = true;
    // Wait briefly for DaemonService to connect on cold start.
    for (var i = 0; i < 40; i++) {
      if (!mounted) return;
      if (_handledVideoRequestIds.contains(requestId)) return;
      final api = ref.read(daemonServiceProvider).api;
      if (api != null) {
        try {
          final ev = await api.getVideoDetected(requestId);
          if (mounted) {
            await _handleVideoDetected(ev);
          }
        } catch (_) {}
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final l10n = AppLocalizations.of(context);
    if (l10n != null && _tray != null && _lastTrayLocale != l10n.localeName) {
      _lastTrayLocale = l10n.localeName;
      unawaited(_tray!.updateLabels(TrayLabels.fromL10n(l10n)));
    }
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedWidth = prefs.getDouble(_kSidebarWidthPref);
      final savedCollapsed = prefs.getBool(_kSidebarCollapsedPref);
      final nudgeUntilMs = prefs.getInt(BrowserSetupPrefs.nudgeDismissedUntilMs);
      final nudgeHidden = nudgeUntilMs != null &&
          DateTime.now().millisecondsSinceEpoch < nudgeUntilMs;
      if (!mounted) return;
      setState(() {
        if (savedWidth != null) {
          _sidebarWidth = savedWidth.clamp(192, 340);
        }
        if (savedCollapsed != null) {
          _sidebarCollapsed = savedCollapsed;
        }
        _nudgeDismissed = nudgeHidden;
      });
    } catch (_) {}
  }

  Future<void> _toggleSidebarCollapsed() async {
    setState(() => _sidebarCollapsed = !_sidebarCollapsed);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kSidebarCollapsedPref, _sidebarCollapsed);
    } catch (_) {}
  }

  Future<void> _maybeShowFirstRunLanguagePicker() async {
    if (_checkedFirstRunPicker ||
        !widget.enableFirstRunPicker ||
        widget.startedForCapture ||
        kDemoMode) {
      return;
    }
    _checkedFirstRunPicker = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_kLanguageChosenPref) != true) {
        if (!mounted) return;
        final currentLang = ref.read(downloadsProvider).settings.language;
        await showNovaDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (_) => LanguagePickerDialog(initialLanguage: currentLang),
        );
        await prefs.setBool(_kLanguageChosenPref, true);
      }

      if (!mounted) return;
      await _maybeShowFirstRunBrowserSetup(prefs);
    } catch (_) {}
  }

  Future<void> _maybeShowFirstRunBrowserSetup(SharedPreferences prefs) async {
    if (prefs.getBool(BrowserSetupPrefs.dontShowAgain) == true) return;
    final remindUntil = prefs.getInt(BrowserSetupPrefs.remindUntilMs);
    if (remindUntil != null &&
        DateTime.now().millisecondsSinceEpoch < remindUntil) {
      return;
    }
    // Skip first-run wizard if any browser extension has already connected.
    final extStatuses = ref.read(downloadsProvider).extensionStatuses;
    if (extStatuses.any((e) => e.connected)) return;

    if (!mounted) return;
    await _openBrowserSetupDialog(showDismissActions: true);
  }

  Future<void> _dismissBrowserNudge() async {
    setState(() => _nudgeDismissed = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final until =
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch;
      await prefs.setInt(BrowserSetupPrefs.nudgeDismissedUntilMs, until);
    } catch (_) {}
  }

  Future<void> _saveSidebarWidth(double w) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(_kSidebarWidthPref, w);
    } catch (_) {}
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    unawaited(_syncTrayTaskbarTheme());
  }

  Future<bool> _detectDarkTaskbar() async {
    if (Platform.isWindows) {
      try {
        final res = await Process.run('reg', <String>[
          'query',
          r'HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize',
          '/v',
          'SystemUsesLightTheme',
        ]);
        if (res.exitCode == 0) {
          final out = res.stdout.toString();
          if (out.contains('0x1')) return false;
          if (out.contains('0x0')) return true;
        }
      } catch (_) {}
    }
    return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
        Brightness.dark;
  }

  Future<void> _syncTrayTaskbarTheme() async {
    if (_tray == null) return;
    final dark = await _detectDarkTaskbar();
    await _tray?.updateTaskbarTheme(isDarkTaskbar: dark);
  }

  void _initTray() {
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    _lastTrayLocale = l10n.localeName;
    _tray = NovaTrayController(
      onShowProgressWindow: _openActiveProgressFromTray,
      onPauseAll: () => ref.read(downloadsProvider.notifier).stopAll(),
      onResumeAll: () => ref.read(downloadsProvider.notifier).resumeAll(),
      onSetGlobalSpeedLimit: (bps) async {
        await ref
            .read(downloadsProvider.notifier)
            .updateSettings(<String, dynamic>{'globalSpeedLimit': bps});
      },
      onExitRequested: _exitApp,
      shouldMinimizeToTray: () =>
          ref.read(downloadsProvider).settings.minimizeToTray,
    );
    unawaited(() async {
      final dark = await _detectDarkTaskbar();
      final trayOk =
          await _tray?.init(TrayLabels.fromL10n(l10n), isDarkTaskbar: dark) ??
              true;
      if (!trayOk && Platform.isLinux && mounted && !kDemoMode) {
        unawaited(_maybeShowLinuxTrayMissingHint());
      }
    }());
  }

  Future<void> _maybeShowLinuxTrayMissingHint() async {
    if (!Platform.isLinux || !widget.enableFirstRunPicker) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(LinuxDesktopPrefs.trayHintShown) == true) return;
      await prefs.setBool(LinuxDesktopPrefs.trayHintShown, true);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    _showSnack('${l10n.linuxTrayMissingTitle}: ${l10n.linuxTrayMissingBody}');
  }

  Future<void> _maybeShowAppImageMenuPrompt() async {
    if (!Platform.isLinux ||
        kDemoMode ||
        !widget.enableFirstRunPicker ||
        !NovaDropPaths.isAppImage() ||
        isAppImageMenuInstalled()) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(LinuxDesktopPrefs.appImageMenuPromptDismissed) ==
          true) {
        return;
      }
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;

    final add = await showNovaDialog<bool>(
      context: context,
      builder: (ctx) {
        final dL10n = AppLocalizations.of(ctx)!;
        final nova = ctx.novaColors;
        return NovaDialogShell(
          width: 440,
          title: dL10n.linuxAppImageMenuTitle,
          body: Text(
            dL10n.linuxAppImageMenuBody,
            style: NovaType.style(
              size: NovaType.body,
              color: nova.textSecondary,
              height: 1.45,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(dL10n.btnCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(dL10n.linuxAppImageMenuAdd),
            ),
          ],
        );
      },
    );

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(LinuxDesktopPrefs.appImageMenuPromptDismissed, true);
    } catch (_) {}

    if (add == true) {
      final ok = await installAppImageMenuEntry();
      if (ok && mounted) {
        _showSnack(l10n.linuxAppImageMenuAdded);
      }
    }
  }

  void _handleForwardedLaunchArgs(List<String> args) {
    if (!mounted) return;
    unawaited(_tray?.bringToFront());
    final targets = extractPositionalLaunchTargets(args);
    if (targets.isNotEmpty) {
      unawaited(_handleLaunchTargets(targets));
    }
  }

  Future<void> _handleLaunchTargets(List<String> targets) async {
    for (final raw in targets) {
      if (!mounted) return;
      final t = raw.trim();
      final low = t.toLowerCase();
      if (low.startsWith('magnet:')) {
        await showNovaDialog<bool>(
          context: context,
          builder: (_) => AddTorrentDialog(initialMagnet: t),
        );
        continue;
      }
      if (low.endsWith('.torrent')) {
        var path = t;
        if (low.startsWith('file://')) {
          try {
            path = Uri.parse(t).toFilePath();
          } catch (_) {}
        }
        final file = File(path);
        if (file.existsSync()) {
          final bytes = await file.readAsBytes();
          if (!mounted) return;
          await showNovaDialog<bool>(
            context: context,
            builder: (_) => AddTorrentDialog(initialTorrentBytes: bytes),
          );
        }
        continue;
      }
      if (low.startsWith('http://') || low.startsWith('https://')) {
        await _openAddUrlDialog(initialUrl: t);
      }
    }
  }

  Future<void> _exitApp() async {
    _progressLauncher.disposeStandby(ref.read(daemonServiceProvider).api);
    final keepDaemon = ref.read(downloadsProvider).settings.keepDaemonRunning;
    if (!keepDaemon) {
      try {
        await ref
            .read(daemonServiceProvider)
            .api
            ?.shutdownDaemon()
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
    }
    await _tray?.dispose();
    await LinuxSingleInstance.dispose();
    if (isDesktopWindowManaged) {
      await windowManager.setPreventClose(false);
      await windowManager.close();
    }
    exit(0);
  }

  void _enqueueCapture(CaptureRequest req) {
    final settings = ref.read(downloadsProvider).settings;
    if (!settings.askBeforeStart) {
      final api = ref.read(daemonServiceProvider).api;
      if (api != null) {
        final hdrs = Map<String, String>.of(req.headers);
        if (req.referer.isNotEmpty && !hdrs.containsKey('Referer')) {
          hdrs['Referer'] = req.referer;
        }
        unawaited(
          api.addDownload(
            url: req.url,
            headers: hdrs,
            fileName: req.fileName,
            startNow: true,
            showProgress: true,
          ),
        );
      }
      return;
    }

    _captureQueue.add(req);
    unawaited(_drainCaptureQueue());
  }

  Future<void> _drainCaptureQueue() async {
    if (_captureDialogOpen || _captureQueue.isEmpty || !mounted) return;
    _captureDialogOpen = true;
    final req = _captureQueue.removeAt(0);
    await _tray?.bringToFront(alwaysOnTop: true);
    if (!mounted) {
      _captureDialogOpen = false;
      return;
    }
    TimelineTrace.log('main_ui', req.captureId, 'capture_dialog_shown');
    if (!kDemoMode && isDesktopWindowManaged) {
      final keepStandby =
          ref.read(downloadsProvider).settings.keepProgressStandby;
      _progressLauncher.scheduleStandby(
        enabled: keepStandby,
        delay: Duration.zero,
        api: ref.read(daemonServiceProvider).api,
      );
    }
    await showNovaDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CaptureConfirmDialog(request: req),
    );
    await _tray?.clearAlwaysOnTop();
    _captureDialogOpen = false;
    if (_captureQueue.isNotEmpty) {
      unawaited(_drainCaptureQueue());
    }
  }

  Future<void> _handleVideoDetected(VideoDetectedEvent ev) async {
    if (!mounted) return;
    if (ev.requestId.isNotEmpty) {
      if (_handledVideoRequestIds.contains(ev.requestId)) return;
      _handledVideoRequestIds.add(ev.requestId);
    }
    if (_videoDialogOpen) return;
    _videoDialogOpen = true;
    await _tray?.bringToFront(alwaysOnTop: true);
    if (!mounted) {
      _videoDialogOpen = false;
      return;
    }
    try {
      await showNovaDialog<bool>(
        context: context,
        builder: (_) => VideoDownloadDialog(detected: ev),
      );
    } finally {
      _videoDialogOpen = false;
      await _tray?.clearAlwaysOnTop();
    }
  }

  Future<void> _handleDroppedFiles(DropDoneDetails details) async {
    if (!mounted) return;
    setState(() => _draggingOver = false);
    if (details.files.isEmpty) return;

    for (final file in details.files) {
      final path = file.path;
      final lower = path.toLowerCase();

      if (lower.endsWith('.torrent')) {
        try {
          final bytes = await file.readAsBytes();
          if (!mounted) return;
          await showNovaDialog<bool>(
            context: context,
            builder: (_) => AddTorrentDialog(initialTorrentBytes: bytes),
          );
          return;
        } catch (_) {}
      }

      if (lower.endsWith('.url')) {
        try {
          final text = await File(path).readAsString();
          for (final line in text.split(RegExp(r'\r?\n'))) {
            if (line.toUpperCase().startsWith('URL=')) {
              final url = line.substring(4).trim();
              if (looksLikeUrl(url) && mounted) {
                await _openAddUrlDialog(initialUrl: url);
                return;
              }
            }
          }
        } catch (_) {}
      }

      if (lower.startsWith('magnet:')) {
        if (!mounted) return;
        await showNovaDialog<bool>(
          context: context,
          builder: (_) => AddTorrentDialog(initialMagnet: path.trim()),
        );
        return;
      }

      if (looksLikeUrl(path)) {
        if (!mounted) return;
        await _openAddUrlDialog(initialUrl: path.trim());
        return;
      }
    }
  }

  Future<void> _pasteFromClipboard() async {
    final l10n = AppLocalizations.of(context)!;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (!mounted) return;
      if (text.toLowerCase().startsWith('magnet:')) {
        await showNovaDialog<bool>(
          context: context,
          builder: (_) => AddTorrentDialog(initialMagnet: text),
        );
        return;
      }
      if (looksLikeUrl(text)) {
        await _openAddUrlDialog(initialUrl: text);
        return;
      }
      _showSnack(l10n.snackClipboardNoUrl);
    } catch (_) {
      _showSnack(l10n.snackClipboardNoUrl);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _captureSub?.cancel();
    _videoSub?.cancel();
    _uiCommandSub?.cancel();
    _singleInstanceSub?.cancel();
    _standbyPrefSub?.close();
    try {
      _progressLauncher.disposeStandby(ref.read(daemonServiceProvider).api);
    } catch (_) {
      _progressLauncher.disposeStandby(null);
    }
    _tray?.dispose();
    super.dispose();
  }

  void _handleAutoProgressItem(DownloadItem item) {
    if (kDemoMode || !isDesktopWindowManaged) return;
    final downloadId = item.id;
    bool isStillActive() {
      final current = ref.read(downloadsProvider).byId[downloadId] ?? item;
      return !current.isCompleted && !current.isCancelled;
    }

    if (!isStillActive()) return;
    final settings = ref.read(downloadsProvider).settings;
    unawaited(
      _progressLauncher.openForDownload(
        downloadId,
        auto: true,
        api: ref.read(daemonServiceProvider).api,
        enabled: settings.showProgressWindow,
        maxWindows: settings.maxProgressWindows,
        shouldStillOpen: isStillActive,
        initialItem: item,
        theme: settings.theme,
        language: settings.language,
        keepStandby: settings.keepProgressStandby,
      ),
    );
  }

  void _handleUiCommand(({String target, String cmd}) command) {
    if (command.target == 'main') {
      _progressLauncher.handleMainUiCommand(command.cmd);
      ref
          .read(downloadsProvider.notifier)
          .setOpenProgressWindowIds(_progressLauncher.openDownloadIds);
    }
  }

  Future<void> _openActiveProgressFromTray() async {
    final state = ref.read(downloadsProvider);
    DownloadItem? target;
    for (final d in state.byId.values) {
      if (d.isDownloading) {
        target = d;
        break;
      }
    }
    target ??= state.byId.values.cast<DownloadItem?>().firstWhere(
          (d) => d != null && !d.isCompleted,
          orElse: () => null,
        );
    if (target == null && state.selectedIds.isNotEmpty) {
      target = state.byId[state.selectedIds.first];
    }
    if (target != null) {
      await _openProgressDialog(target);
    } else {
      await _tray?.bringToFront();
    }
  }

  String _activeQueueId() {
    final filter = ref.read(downloadsProvider).filter;
    if (filter.kind == SidebarFilterKind.queue && filter.value.isNotEmpty) {
      return filter.value;
    }
    return 'main';
  }

  List<DownloadItem> _selectedItems() {
    final state = ref.read(downloadsProvider);
    return state.selectedIds
        .map((id) => state.byId[id])
        .whereType<DownloadItem>()
        .toList(growable: false);
  }

  Future<void> _openAddUrlDialog({String? initialUrl}) async {
    await showNovaDialog<DownloadItem>(
      context: context,
      builder: (_) => AddUrlDialog(initialUrl: initialUrl),
    );
  }

  Future<void> _openVideoDialog() async {
    await showNovaDialog<bool>(
      context: context,
      builder: (_) => const VideoDownloadDialog(),
    );
  }

  Future<void> _openTorrentDialog() async {
    await showNovaDialog<bool>(
      context: context,
      builder: (_) => const AddTorrentDialog(),
    );
  }

  Future<void> _openProgressDialog(DownloadItem item) async {
    if (!kDemoMode && isDesktopWindowManaged) {
      final settings = ref.read(downloadsProvider).settings;
      await _progressLauncher.openForDownload(
        item.id,
        auto: false,
        api: ref.read(daemonServiceProvider).api,
        enabled: true,
        maxWindows: settings.maxProgressWindows,
        initialItem: item,
        theme: settings.theme,
        language: settings.language,
        keepStandby: settings.keepProgressStandby,
      );
      return;
    }
    if (item.isTorrent) {
      await showNovaDialog<void>(
        context: context,
        builder: (_) => TorrentDetailsDialog(
          torrentId: item.id,
          title: item.fileName,
        ),
      );
      return;
    }
    await showNovaDialog<void>(
      context: context,
      builder: (_) => DownloadProgressDialog(downloadId: item.id),
    );
  }

  Future<void> _openOptionsDialog() async {
    final saved = await showNovaDialog<bool>(
      context: context,
      builder: (_) => const OptionsDialog(),
    );
    if (saved == true && Platform.isLinux && mounted) {
      final custom = await loadUseCustomTitleBarPref();
      if (custom != _useCustomTitleBar && mounted) {
        setState(() => _useCustomTitleBar = custom);
        try {
          await windowManager.setTitleBarStyle(
            custom ? TitleBarStyle.hidden : TitleBarStyle.normal,
          );
        } catch (_) {}
      }
    }
  }

  Future<void> _openBrowserSetupDialog({
    bool showDismissActions = true,
  }) async {
    await showNovaDialog<BrowserSetupAction>(
      context: context,
      builder: (_) => BrowserSetupDialog(
        showDismissActions: showDismissActions,
      ),
    );
  }

  Future<void> _openSchedulerDialog() async {
    await showNovaDialog<void>(
      context: context,
      builder: (_) => const SchedulerDialog(),
    );
  }

  Future<void> _openFile(DownloadItem item) async {
    if (item.filePath.isEmpty) return;
    final file = File(item.filePath);
    if (!file.existsSync()) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        _showSnack(l10n.snackFileNotFound(item.filePath));
      }
      return;
    }
    if (Platform.isLinux) {
      await openLinuxPath(item.filePath);
      return;
    }
    final uri = Uri.file(item.filePath);
    if (!await launchUrl(uri)) {
      if (Platform.isWindows) {
        await Process.start('cmd', <String>['/c', 'start', '', item.filePath]);
      }
    }
  }

  Future<void> _openFolder(DownloadItem item) async {
    if (item.filePath.isEmpty) return;
    if (Platform.isWindows) {
      final file = File(item.filePath);
      if (file.existsSync()) {
        await Process.start(
          'explorer.exe',
          <String>['/select,', item.filePath],
        );
        return;
      }
      final dir = file.parent.path;
      await Process.start('explorer.exe', <String>[dir]);
      return;
    }
    if (Platform.isLinux) {
      await showLinuxFileInFolder(item.filePath);
      return;
    }
    await launchUrl(Uri.directory(File(item.filePath).parent.path));
  }

  Future<void> _openDiagnosticsFolder() async {
    final logsDir =
        ref.read(daemonServiceProvider.notifier).diagnosticsLogsDir();
    final dir = Directory(logsDir);
    if (!dir.existsSync()) {
      try {
        dir.createSync(recursive: true);
      } catch (_) {}
    }
    if (Platform.isWindows) {
      await Process.start('explorer.exe', <String>[logsDir]);
    } else if (Platform.isLinux) {
      await openLinuxPath(logsDir);
    } else {
      await launchUrl(Uri.directory(logsDir));
    }
  }

  Future<void> _openDownloadsRootFolder() async {
    final root = ref.read(downloadsProvider).settings.downloadsRoot;
    if (root.isEmpty) return;
    if (Platform.isWindows) {
      await Process.start('explorer.exe', <String>[root]);
    } else if (Platform.isLinux) {
      await openLinuxPath(root);
    } else {
      await launchUrl(Uri.directory(root));
    }
  }

  Future<void> _redownload(DownloadItem item) async {
    final api = ref.read(daemonServiceProvider).api;
    if (api == null) return;
    await api.addDownload(
      url: item.url,
      fileName: item.fileName,
      category: item.category,
      description: item.description,
      startNow: true,
      allowDuplicate: true,
    );
  }

  Future<void> _confirmAndDelete(List<String> ids) async {
    if (ids.isEmpty) return;
    var deleteFiles = false;
    final confirmed = await showNovaDialog<bool>(
      context: context,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        final nova = ctx.novaColors;
        return StatefulBuilder(
          builder: (ctx, setModalState) => NovaDialogShell(
            width: 440,
            title: l10n.deleteConfirmTitle(ids.length),
            body: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.deleteConfirmBody(ids.length),
                  style: NovaType.style(
                    size: NovaType.body,
                    color: nova.textSecondary,
                  ),
                ),
                const SizedBox(height: NovaSpace.s16),
                InkWell(
                  borderRadius: NovaRadius.smallBorder,
                  onTap: () =>
                      setModalState(() => deleteFiles = !deleteFiles),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
                    child: Row(
                      children: <Widget>[
                        Checkbox(
                          value: deleteFiles,
                          onChanged: (v) =>
                              setModalState(() => deleteFiles = v ?? false),
                        ),
                        const SizedBox(width: NovaSpace.s8),
                        Expanded(
                          child: Text(
                            l10n.deleteAlsoFromDisk,
                            style: NovaType.style(
                              size: NovaType.tableBody,
                              color: nova.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(l10n.btnCancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: nova.statusError,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(l10n.actionDelete),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed == true) {
      await ref
          .read(downloadsProvider.notifier)
          .deleteIds(ids, deleteFile: deleteFiles);
    }
  }

  Future<void> _showPropertiesDialog(DownloadItem item) async {
    await showNovaDialog<void>(
      context: context,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        return NovaDialogShell(
          title: l10n.dialogPropertiesTitle,
          leading: CategoryIconTile(
            category: item.category,
            icon: item.isTorrent
                ? Symbols.hub_rounded
                : iconForCategory(item.category),
          ),
          body: NovaSectionCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _PropLine(l10n.propFileName, item.fileName, forceLtr: true),
                _PropLine(l10n.propUrl, item.url, forceLtr: true),
                _PropLine(l10n.propFinalUrl, item.finalUrl, forceLtr: true),
                _PropLine(l10n.propSavedPath, item.filePath, forceLtr: true),
                _PropLine(
                  l10n.propCategory,
                  formatCategoryLabel(item.category, l10n),
                ),
                _PropLine(l10n.propQueue, item.queueId),
                _PropLine(
                  l10n.propStatus,
                  formatStatusLabel(item.status, l10n),
                ),
                _PropLine(
                  l10n.propSize,
                  '${formatBytes(item.downloaded, unknownLabel: l10n.sizeUnknown)} / '
                  '${formatBytes(item.totalSize, unknownLabel: l10n.sizeUnknown)}',
                ),
                _PropLine(l10n.propConnections, '${item.maxConns}'),
                _PropLine(l10n.propCreated, formatTimestamp(item.createdAt)),
                if (item.errorMessage.isNotEmpty)
                  _PropLine(l10n.propError, item.errorMessage),
              ],
            ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.btnClose),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showAboutDialog() async {
    await showNovaDialog<void>(
      context: context,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        final brightness = Theme.of(ctx).brightness;
        final nova = ctx.novaColors;
        return NovaDialogShell(
          width: 460,
          title: l10n.actionAbout,
          body: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Image.asset(
                novaHorizontalLogoAsset(brightness),
                height: 44,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
              const SizedBox(height: NovaSpace.s16),
              Text(
                l10n.aboutBody(_kAppVersion),
                style: NovaType.style(
                  size: NovaType.body,
                  color: nova.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: NovaSpace.s16),
              NovaSectionCard(
                title: l10n.aboutThirdPartyTitle,
                child: Text(
                  l10n.aboutThirdPartyBody,
                  style: NovaType.style(
                    size: NovaType.caption,
                    color: nova.textSecondary,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.btnClose),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showShortcutsDialog() async {
    await showNovaDialog<void>(
      context: context,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        return NovaDialogShell(
          width: 440,
          title: l10n.dialogShortcutsTitle,
          body: NovaSectionCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _ShortcutLine('Ctrl + N', l10n.shortcutAddUrl),
                _ShortcutLine('Space', l10n.shortcutPauseResume),
                _ShortcutLine('Enter', l10n.shortcutOpenOrProgress),
                _ShortcutLine('Delete', l10n.shortcutDeleteSelected),
                _ShortcutLine('Ctrl + A', l10n.shortcutSelectAll),
                _ShortcutLine('F5', l10n.shortcutRefreshList),
                _ShortcutLine('Alt + T/F/D/V/H', l10n.shortcutOpenMenuBar),
              ],
            ),
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(l10n.btnClose),
            ),
          ],
        );
      },
    );
  }

  void _togglePauseResumeSelected() {
    final items = _selectedItems();
    if (items.isEmpty) return;
    final notifier = ref.read(downloadsProvider.notifier);
    final anyDownloading = items.any((d) => d.isDownloading);
    if (anyDownloading) {
      notifier.pauseIds(items.where((d) => d.isDownloading).map((d) => d.id));
    } else {
      notifier.resumeIds(items.where((d) => !d.isCompleted).map((d) => d.id));
    }
  }

  void _openSelected() {
    final items = _selectedItems();
    if (items.isEmpty) return;
    final first = items.first;
    if (first.isCompleted) {
      unawaited(_openFile(first));
    } else {
      unawaited(_openProgressDialog(first));
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final state = ref.watch(downloadsProvider);
    final daemon = ref.watch(daemonServiceProvider);
    final stats = ref.watch(globalStatsProvider);
    final visibleIds = ref.watch(visibleDownloadIdsProvider);
    final notifier = ref.read(downloadsProvider.notifier);

    final selectedItems = state.selectedIds
        .map((id) => state.byId[id])
        .whereType<DownloadItem>()
        .toList(growable: false);
    final hasSelection = selectedItems.isNotEmpty;
    final canResume =
        selectedItems.any((d) => !d.isCompleted && !d.isDownloading);
    final canStop = selectedItems.any((d) => d.isDownloading || d.isQueued);
    final hasActive = stats.activeCount > 0;
    final hasCompleted = state.byId.values.any((d) => d.isCompleted);

    final rowActions = DownloadRowActions(
      onOpen: _openFile,
      onOpenFolder: _openFolder,
      onResume: (ids) => notifier.resumeIds(ids),
      onStop: (ids) => notifier.pauseIds(ids),
      onRedownload: _redownload,
      onDelete: _confirmAndDelete,
      onMoveToQueue: (ids, qid) => notifier.moveToQueue(ids, qid),
      onCopyAddress: (item) {
        Clipboard.setData(ClipboardData(text: item.url));
        _showSnack(l10n.snackCopiedUrl);
      },
      onProperties: _showPropertiesDialog,
      onOpenProgress: _openProgressDialog,
      onAddUrl: _openAddUrlDialog,
      onPasteFromClipboard: _pasteFromClipboard,
    );

    final targetSidebarWidth = _sidebarCollapsed
        ? NovaDimens.sidebarCollapsedWidth
        : _sidebarWidth;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyN, control: true):
            _openAddUrlDialog,
        const SingleActivator(LogicalKeyboardKey.delete): () =>
            _confirmAndDelete(state.selectedIds.toList(growable: false)),
        const SingleActivator(LogicalKeyboardKey.space):
            _togglePauseResumeSelected,
        const SingleActivator(LogicalKeyboardKey.enter): _openSelected,
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            notifier.selectAll(visibleIds),
        const SingleActivator(LogicalKeyboardKey.f5): () =>
            notifier.refreshAll(),
      },
      child: Focus(
        autofocus: true,
        child: DropTarget(
          onDragEntered: (_) {
            if (!_draggingOver) setState(() => _draggingOver = true);
          },
          onDragExited: (_) {
            if (_draggingOver) setState(() => _draggingOver = false);
          },
          onDragDone: _handleDroppedFiles,
          child: Scaffold(
            backgroundColor: scheme.surface,
            body: Stack(
              children: <Widget>[
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Custom 36 px title bar on Windows (or Linux when opted in);
                    // native GTK title bar + clean menu bar on Linux by default.
                    if (!Platform.isLinux || _useCustomTitleBar)
                      NovaTitleBar(
                        menuBar: _buildMenuBar(
                          context,
                          selectedItems: selectedItems,
                          currentTheme: state.settings.theme,
                          currentLang:
                              normalizeLanguageCode(state.settings.language),
                        ),
                      )
                    else
                      Container(
                        height: NovaDimens.titleBarHeight,
                        color: scheme.surfaceContainerLow,
                        padding: const EdgeInsetsDirectional.only(
                          start: NovaSpace.s8,
                          end: NovaSpace.s8,
                        ),
                        alignment: AlignmentDirectional.centerStart,
                        child: _buildMenuBar(
                          context,
                          selectedItems: selectedItems,
                          currentTheme: state.settings.theme,
                          currentLang:
                              normalizeLanguageCode(state.settings.language),
                        ),
                      ),
                    const Divider(height: 1),
                    // Redesigned 56 px button desktop toolbar
                    _buildToolbar(
                      context,
                      canResume: canResume,
                      canStop: canStop,
                      hasActive: hasActive,
                      hasSelection: hasSelection,
                      hasCompleted: hasCompleted,
                      selectedIds: state.selectedIds.toList(growable: false),
                    ),
                    const Divider(height: 1),
                    if (daemon.daemonUnresponsive && !kDemoMode)
                      _DaemonUnresponsiveBanner(
                        onRestart: () => ref
                            .read(daemonServiceProvider.notifier)
                            .restartDaemon(),
                        onOpenDiagnostics: _openDiagnosticsFolder,
                      ),
                    if (state.extensionStatusLoaded &&
                        state.extensionStatuses.isEmpty &&
                        !_nudgeDismissed)
                      _BrowserNudgeBanner(
                        onSetUpNow: () =>
                            _openBrowserSetupDialog(showDismissActions: true),
                        onDismiss: _dismissBrowserNudge,
                      ),
                    if (state.finishBanner != null)
                      _FinishWarningBanner(
                        banner: state.finishBanner!,
                        onCancel: notifier.cancelFinishBanner,
                      ),
                    // Collapsible & resizable sidebar + virtualized table
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          AnimatedContainer(
                            duration: NovaMotion.standard,
                            curve: NovaMotion.curve,
                            width: targetSidebarWidth,
                            child: CategorySidebar(
                              collapsed: _sidebarCollapsed,
                              onToggleCollapse: _toggleSidebarCollapsed,
                            ),
                          ),
                          if (_sidebarCollapsed)
                            Container(width: 1, color: scheme.outlineVariant)
                          else
                            MouseRegion(
                              cursor: SystemMouseCursors.resizeColumn,
                              child: GestureDetector(
                                behavior: HitTestBehavior.translucent,
                                onHorizontalDragUpdate: (details) {
                                  final signed = isRtl
                                      ? -details.delta.dx
                                      : details.delta.dx;
                                  setState(() {
                                    _sidebarWidth = (_sidebarWidth + signed)
                                        .clamp(192, 340);
                                  });
                                },
                                onHorizontalDragEnd: (_) =>
                                    _saveSidebarWidth(_sidebarWidth),
                                child: Container(
                                  width: 5,
                                  color: Colors.transparent,
                                  alignment: AlignmentDirectional.center,
                                  child: Container(
                                    width: 1,
                                    color: scheme.outlineVariant,
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: DownloadTable(actions: rowActions),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    // 28 px status bar
                    _StatusBar(
                      speedBps: stats.speedBps,
                      activeCount: stats.activeCount,
                      totalCount: stats.totalCount,
                      daemonStatus: daemon.status,
                      onReconnect: () => ref
                          .read(daemonServiceProvider.notifier)
                          .initialize(),
                    ),
                  ],
                ),
                // Highlighted drag-and-drop overlay
                if (_draggingOver)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedContainer(
                        duration: NovaMotion.fast,
                        curve: NovaMotion.curve,
                        margin: const EdgeInsets.all(NovaSpace.s12),
                        decoration: BoxDecoration(
                          color: scheme.primaryContainer.withValues(alpha: 0.90),
                          borderRadius: NovaRadius.dialogBorder,
                          border: Border.all(color: scheme.primary, width: 2),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                Symbols.download_for_offline_rounded,
                                size: 48,
                                color: scheme.primary,
                              ),
                              const SizedBox(height: NovaSpace.s12),
                              Text(
                                l10n.dropZoneTitle,
                                style: NovaType.style(
                                  size: NovaType.pageTitle,
                                  weight: NovaType.semiBold,
                                  color: scheme.onPrimaryContainer,
                                ),
                              ),
                              const SizedBox(height: NovaSpace.s4),
                              Text(
                                l10n.dropZoneSubtitle,
                                style: NovaType.style(
                                  size: NovaType.body,
                                  color: nova.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMenuBar(
    BuildContext context, {
    required List<DownloadItem> selectedItems,
    required String currentTheme,
    required String currentLang,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final notifier = ref.read(downloadsProvider.notifier);
    final first = selectedItems.isNotEmpty ? selectedItems.first : null;

    final topMenuStyle = ButtonStyle(
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
        EdgeInsets.symmetric(horizontal: NovaSpace.s8),
      ),
      minimumSize: const WidgetStatePropertyAll<Size>(
        Size(0, NovaDimens.titleBarHeight - 8),
      ),
      fixedSize: const WidgetStatePropertyAll<Size?>(null),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
      alignment: Alignment.center,
      textStyle: WidgetStatePropertyAll<TextStyle>(
        NovaType.style(
          size: NovaType.tableBody,
          weight: NovaType.regular,
          color: nova.textPrimary,
        ),
      ),
      foregroundColor: WidgetStatePropertyAll<Color>(nova.textPrimary),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(borderRadius: NovaRadius.smallBorder),
      ),
    );

    return MenuBar(
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(Colors.transparent),
        elevation: WidgetStatePropertyAll<double>(0),
        padding: WidgetStatePropertyAll<EdgeInsets>(EdgeInsets.zero),
      ),
      children: <Widget>[
        SubmenuButton(
          style: topMenuStyle,
          menuChildren: <Widget>[
            MenuItemButton(
              shortcut: const SingleActivator(
                LogicalKeyboardKey.keyN,
                control: true,
              ),
              onPressed: _openAddUrlDialog,
              child: Text(l10n.actionAddUrl),
            ),
            MenuItemButton(
              onPressed: _openVideoDialog,
              child: Text(l10n.actionDownloadVideo),
            ),
            MenuItemButton(
              onPressed: _openTorrentDialog,
              child: Text(l10n.actionAddTorrent),
            ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: () => notifier.startQueue(_activeQueueId()),
              child: Text(l10n.actionStartQueue),
            ),
            MenuItemButton(
              onPressed: () => notifier.stopQueue(_activeQueueId()),
              child: Text(l10n.actionStopQueue),
            ),
            MenuItemButton(
              onPressed: _openSchedulerDialog,
              child: Text(l10n.actionScheduler),
            ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: () =>
                  _openBrowserSetupDialog(showDismissActions: true),
              child: Text(l10n.actionBrowserIntegration),
            ),
            MenuItemButton(
              onPressed: _openOptionsDialog,
              child: Text(l10n.actionOptions),
            ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: _exitApp,
              child: Text(l10n.actionExit),
            ),
          ],
          child: MenuAcceleratorLabel(l10n.menuTasksAccel),
        ),
        SubmenuButton(
          style: topMenuStyle,
          menuChildren: <Widget>[
            MenuItemButton(
              onPressed:
                  first != null && first.isCompleted ? () => _openFile(first) : null,
              child: Text(l10n.actionOpen),
            ),
            MenuItemButton(
              onPressed: first != null ? () => _openFolder(first) : null,
              child: Text(l10n.actionOpenFolder),
            ),
            MenuItemButton(
              onPressed: first != null
                  ? () => Clipboard.setData(ClipboardData(text: first.url))
                  : null,
              child: Text(l10n.actionCopyAddress),
            ),
            MenuItemButton(
              onPressed:
                  first != null ? () => _showPropertiesDialog(first) : null,
              child: Text(l10n.actionProperties),
            ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: selectedItems.isNotEmpty
                  ? () => _confirmAndDelete(
                        selectedItems.map((e) => e.id).toList(),
                      )
                  : null,
              child: Text(l10n.actionDelete),
            ),
          ],
          child: MenuAcceleratorLabel(l10n.menuFileAccel),
        ),
        SubmenuButton(
          style: topMenuStyle,
          menuChildren: <Widget>[
            MenuItemButton(
              onPressed: () => notifier.stopAll(),
              child: Text(l10n.actionPauseAll),
            ),
            MenuItemButton(
              onPressed: () => notifier.resumeAll(),
              child: Text(l10n.actionResumeAll),
            ),
            MenuItemButton(
              onPressed: () => notifier.deleteCompleted(),
              child: Text(l10n.actionDeleteCompleted),
            ),
            const Divider(height: 1),
            MenuItemButton(
              onPressed: _openDownloadsRootFolder,
              child: Text(l10n.actionOpenFolder),
            ),
            MenuItemButton(
              onPressed: () => notifier.refreshAll(),
              child: Text(l10n.actionRefresh),
            ),
          ],
          child: MenuAcceleratorLabel(l10n.menuDownloadsAccel),
        ),
        SubmenuButton(
          style: topMenuStyle,
          menuChildren: <Widget>[
            SubmenuButton(
              menuChildren: <Widget>[
                for (final entry in <(String, String)>[
                  ('system', l10n.themeSystem),
                  ('light', l10n.themeLight),
                  ('dark', l10n.themeDark),
                ])
                  MenuItemButton(
                    leadingIcon: Icon(
                      currentTheme == entry.$1
                          ? Symbols.check_rounded
                          : Symbols.radio_button_unchecked_rounded,
                      size: 16,
                    ),
                    onPressed: () => notifier.updateSettings(
                      <String, dynamic>{'theme': entry.$1},
                    ),
                    child: Text(entry.$2),
                  ),
              ],
              child: Text(l10n.menuTheme),
            ),
            SubmenuButton(
              menuChildren: <Widget>[
                for (final lang in kSupportedLanguages)
                  MenuItemButton(
                    leadingIcon: Icon(
                      currentLang == lang.code
                          ? Symbols.check_rounded
                          : Symbols.radio_button_unchecked_rounded,
                      size: 16,
                    ),
                    onPressed: () => notifier.updateSettings(
                      <String, dynamic>{'language': lang.code},
                    ),
                    child: Text(lang.displayLabel),
                  ),
              ],
              child: Text(l10n.menuLanguage),
            ),
          ],
          child: MenuAcceleratorLabel(l10n.menuViewAccel),
        ),
        SubmenuButton(
          style: topMenuStyle,
          menuChildren: <Widget>[
            MenuItemButton(
              onPressed: _showShortcutsDialog,
              child: Text(l10n.actionKeyboardShortcuts),
            ),
            MenuItemButton(
              onPressed: _showAboutDialog,
              child: Text(l10n.actionAbout),
            ),
          ],
          child: MenuAcceleratorLabel(l10n.menuHelpAccel),
        ),
      ],
    );
  }

  Widget _buildToolbar(
    BuildContext context, {
    required bool canResume,
    required bool canStop,
    required bool hasActive,
    required bool hasSelection,
    required bool hasCompleted,
    required List<String> selectedIds,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final notifier = ref.read(downloadsProvider.notifier);

    return Container(
      height: NovaDimens.toolbarHeight,
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: NovaSpace.s12,
        vertical: NovaSpace.s4,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: <Widget>[
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_add_url'),
              icon: Symbols.add_link_rounded,
              label: l10n.actionAddUrl,
              tooltip: '${l10n.actionAddUrl} (Ctrl+N)',
              onPressed: _openAddUrlDialog,
              primaryTonal: true,
            ),
            const SizedBox(width: NovaSpace.s4),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_video'),
              icon: Symbols.smart_display_rounded,
              label: l10n.actionVideo,
              tooltip: l10n.actionDownloadVideo,
              onPressed: _openVideoDialog,
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_torrent'),
              icon: Symbols.hub_rounded,
              label: l10n.actionTorrent,
              tooltip: l10n.actionAddTorrent,
              onPressed: _openTorrentDialog,
            ),
            const _ToolbarDivider(),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_resume'),
              icon: Symbols.play_arrow_rounded,
              label: l10n.actionResume,
              tooltip: '${l10n.actionResume} (Space)',
              onPressed: canResume ? () => notifier.resumeIds(selectedIds) : null,
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_stop'),
              icon: Symbols.pause_rounded,
              label: l10n.actionStop,
              tooltip: '${l10n.actionStop} (Space)',
              onPressed: canStop ? () => notifier.pauseIds(selectedIds) : null,
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_stop_all'),
              icon: Symbols.stop_circle_rounded,
              label: l10n.actionStopAll,
              tooltip: l10n.actionStopAll,
              onPressed: hasActive ? () => notifier.stopAll() : null,
            ),
            const _ToolbarDivider(),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_delete'),
              icon: Symbols.delete_rounded,
              label: l10n.actionDelete,
              tooltip: '${l10n.actionDelete} (Delete)',
              onPressed:
                  hasSelection ? () => _confirmAndDelete(selectedIds) : null,
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_delete_completed'),
              icon: Symbols.cleaning_services_rounded,
              label: l10n.actionDeleteCompleted,
              tooltip: l10n.actionDeleteCompleted,
              onPressed:
                  hasCompleted ? () => notifier.deleteCompleted() : null,
            ),
            const _ToolbarDivider(),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_options'),
              icon: Symbols.tune_rounded,
              label: l10n.actionOptions,
              tooltip: l10n.actionOptions,
              onPressed: _openOptionsDialog,
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_scheduler'),
              icon: Symbols.schedule_rounded,
              label: l10n.actionScheduler,
              tooltip: l10n.actionScheduler,
              onPressed: _openSchedulerDialog,
            ),
            const _ToolbarDivider(),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_start_queue'),
              icon: Symbols.playlist_play_rounded,
              label: l10n.actionStartQueue,
              tooltip: l10n.actionStartQueue,
              onPressed: () => notifier.startQueue(_activeQueueId()),
            ),
            _ToolbarAction(
              key: const ValueKey<String>('toolbar_stop_queue'),
              icon: Symbols.playlist_remove_rounded,
              label: l10n.actionStopQueue,
              tooltip: l10n.actionStopQueue,
              onPressed: () => notifier.stopQueue(_activeQueueId()),
            ),
          ],
        ),
      ),
    );
  }
}

class _ToolbarAction extends StatefulWidget {
  const _ToolbarAction({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onPressed,
    this.primaryTonal = false,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool primaryTonal;

  @override
  State<_ToolbarAction> createState() => _ToolbarActionState();
}

class _ToolbarActionState extends State<_ToolbarAction> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final enabled = widget.onPressed != null;

    final Color bg;
    final Color fg;
    if (widget.primaryTonal) {
      bg = _pressed
          ? scheme.primary.withValues(alpha: 0.22)
          : (_hovered
              ? scheme.primary.withValues(alpha: 0.16)
              : scheme.primaryContainer);
      fg = scheme.onPrimaryContainer;
    } else {
      bg = !enabled
          ? Colors.transparent
          : (_pressed
              ? nova.rowSelected
              : (_hovered ? nova.rowHover : Colors.transparent));
      fg = nova.textPrimary;
    }

    return Tooltip(
      message: widget.tooltip,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        child: MouseRegion(
          cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
          onEnter: (_) {
            if (enabled) setState(() => _hovered = true);
          },
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled
                ? (_) {
                    setState(() => _pressed = false);
                    widget.onPressed?.call();
                  }
                : null,
            onTapCancel: () => setState(() => _pressed = false),
            child: Opacity(
              opacity: enabled
                  ? 1.0
                  : (Theme.of(context).brightness == Brightness.dark
                      ? 0.44
                      : 0.38),
              child: AnimatedContainer(
                duration: NovaMotion.fast,
                curve: NovaMotion.curve,
                height: NovaDimens.toolbarButtonHeight,
                constraints: const BoxConstraints(minWidth: 64),
                padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: NovaSpace.s12,
                  vertical: NovaSpace.s4,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: widget.primaryTonal
                      ? NovaRadius.cardBorder
                      : NovaRadius.smallBorder,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      widget.icon,
                      size: NovaDimens.iconToolbar,
                      color: widget.primaryTonal ? scheme.primary : fg,
                    ),
                    const SizedBox(height: NovaSpace.s4),
                    Text(
                      widget.label,
                      maxLines: 1,
                      style: NovaType.style(
                        size: NovaType.caption,
                        weight: widget.primaryTonal
                            ? NovaType.semiBold
                            : NovaType.medium,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 32,
      margin: const EdgeInsetsDirectional.symmetric(horizontal: NovaSpace.s8),
      color: Theme.of(context).colorScheme.outlineVariant,
    );
  }
}

class _BrowserNudgeBanner extends StatelessWidget {
  const _BrowserNudgeBanner({
    required this.onSetUpNow,
    required this.onDismiss,
  });

  final VoidCallback onSetUpNow;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: NovaSpace.s16,
        vertical: NovaSpace.s8,
      ),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: 0.48),
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Symbols.extension_rounded,
            size: NovaDimens.iconTable,
            color: scheme.primary,
          ),
          const SizedBox(width: NovaSpace.s8),
          Expanded(
            child: Text(
              l10n.nudgeBrowserNotSetUp,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.tableBody,
                weight: NovaType.medium,
                color: nova.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: NovaSpace.s12),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(
                horizontal: NovaSpace.s12,
                vertical: NovaSpace.s4,
              ),
            ),
            onPressed: onSetUpNow,
            child: Text(l10n.btnSetUpNow),
          ),
          const SizedBox(width: NovaSpace.s4),
          Tooltip(
            message: l10n.tooltipDismissBanner,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              style: IconButton.styleFrom(
                minimumSize: const Size(28, 28),
                padding: EdgeInsets.zero,
              ),
              onPressed: onDismiss,
              icon: Icon(
                Symbols.close_rounded,
                size: 16,
                color: nova.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FinishWarningBanner extends StatelessWidget {
  const _FinishWarningBanner({
    required this.banner,
    required this.onCancel,
  });

  final FinishActionBanner banner;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: NovaSpace.s16,
        vertical: NovaSpace.s8,
      ),
      color: nova.statusWarning.withValues(alpha: 0.14),
      child: Row(
        children: <Widget>[
          Icon(
            Symbols.warning_rounded,
            size: NovaDimens.iconTable,
            color: nova.statusWarning,
          ),
          const SizedBox(width: NovaSpace.s8),
          Expanded(
            child: Text(
              banner.message,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                weight: NovaType.medium,
                color: nova.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: NovaSpace.s12),
          OutlinedButton(
            onPressed: onCancel,
            child: Text(l10n.btnCancelAction(banner.action)),
          ),
        ],
      ),
    );
  }
}

class _DaemonUnresponsiveBanner extends StatelessWidget {
  const _DaemonUnresponsiveBanner({
    required this.onRestart,
    required this.onOpenDiagnostics,
  });

  final VoidCallback onRestart;
  final VoidCallback onOpenDiagnostics;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    return Container(
      padding: const EdgeInsetsDirectional.symmetric(
        horizontal: NovaSpace.s16,
        vertical: NovaSpace.s8,
      ),
      color: nova.statusError.withValues(alpha: 0.14),
      child: Row(
        children: <Widget>[
          Icon(
            Symbols.error_rounded,
            size: NovaDimens.iconTable,
            color: nova.statusError,
          ),
          const SizedBox(width: NovaSpace.s8),
          Expanded(
            child: Text(
              l10n.bannerDaemonNotResponding,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                weight: NovaType.semiBold,
                color: nova.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: NovaSpace.s12),
          OutlinedButton(
            onPressed: onOpenDiagnostics,
            child: Text(l10n.btnOpenDiagnostics),
          ),
          const SizedBox(width: NovaSpace.s8),
          FilledButton(
            onPressed: onRestart,
            child: Text(l10n.btnRestartDaemon),
          ),
        ],
      ),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.speedBps,
    required this.activeCount,
    required this.totalCount,
    required this.daemonStatus,
    required this.onReconnect,
  });

  final int speedBps;
  final int activeCount;
  final int totalCount;
  final DaemonStatus daemonStatus;
  final VoidCallback onReconnect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final (Color dotColor, String chipLabel) = switch (daemonStatus) {
      DaemonStatus.connected => (nova.statusDone, l10n.statusChipConnected),
      DaemonStatus.connecting => (nova.statusWarning, l10n.statusChipConnecting),
      DaemonStatus.disconnected => (nova.statusError, l10n.statusChipOffline),
    };

    return Container(
      height: NovaDimens.statusBarHeight,
      color: scheme.surfaceContainerLow,
      padding: const EdgeInsetsDirectional.symmetric(horizontal: NovaSpace.s12),
      child: Row(
        children: <Widget>[
          // Connection status chip
          Semantics(
            label: chipLabel,
            button: daemonStatus == DaemonStatus.disconnected,
            child: InkWell(
              onTap: daemonStatus == DaemonStatus.disconnected
                  ? onReconnect
                  : null,
              borderRadius: NovaRadius.smallBorder,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: NovaSpace.s8,
                  vertical: 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: NovaSpace.s8),
                    Text(
                      chipLabel,
                      style: NovaType.style(
                        size: NovaType.caption,
                        weight: NovaType.medium,
                        color: daemonStatus == DaemonStatus.disconnected
                            ? nova.statusError
                            : nova.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const Spacer(),
          // Active & total counts + speed with downward arrow icon
          Text(
            l10n.statusActiveCount(activeCount),
            style: NovaType.style(
              size: NovaType.caption,
              color: activeCount > 0 ? nova.textPrimary : nova.textMuted,
              weight: activeCount > 0 ? NovaType.medium : NovaType.regular,
              tabularFigures: true,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: NovaSpace.s8),
            child: Text(
              '·',
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textMuted,
              ),
            ),
          ),
          Text(
            l10n.statusTotalCount(totalCount),
            style: NovaType.style(
              size: NovaType.caption,
              color: nova.textMuted,
              tabularFigures: true,
            ),
          ),
          const SizedBox(width: NovaSpace.s16),
          Icon(
            Symbols.arrow_downward_rounded,
            size: 14,
            color: speedBps > 0 ? scheme.primary : nova.textMuted,
          ),
          const SizedBox(width: NovaSpace.s4),
          Text(
            speedBps > 0 ? formatSpeed(speedBps) : l10n.speedZero,
            style: NovaType.style(
              size: NovaType.caption,
              weight: NovaType.medium,
              color: speedBps > 0 ? scheme.primary : nova.textMuted,
              tabularFigures: true,
            ),
          ),
        ],
      ),
    );
  }
}

class _PropLine extends StatelessWidget {
  const _PropLine(this.label, this.value, {this.forceLtr = false});

  final String label;
  final String value;
  final bool forceLtr;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    final textWidget = SelectableText(
      value.isEmpty ? '—' : value,
      style: NovaType.style(
        size: NovaType.tableBody,
        color: nova.textPrimary,
        tabularFigures: true,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 112,
            child: Text(
              label,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textMuted,
              ),
            ),
          ),
          Expanded(
            child: forceLtr
                ? Directionality(
                    textDirection: TextDirection.ltr,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: textWidget,
                    ),
                  )
                : textWidget,
          ),
        ],
      ),
    );
  }
}

class _ShortcutLine extends StatelessWidget {
  const _ShortcutLine(this.keys, this.desc);

  final String keys;
  final String desc;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
      child: Row(
        children: <Widget>[
          Directionality(
            textDirection: TextDirection.ltr,
            child: Container(
              padding: const EdgeInsetsDirectional.symmetric(
                horizontal: NovaSpace.s8,
                vertical: NovaSpace.s4,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: NovaRadius.smallBorder,
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                keys,
                style: NovaType.style(
                  size: NovaType.caption,
                  weight: NovaType.medium,
                  color: nova.textPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(width: NovaSpace.s12),
          Expanded(
            child: Text(
              desc,
              style: NovaType.style(
                size: NovaType.tableBody,
                color: nova.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
