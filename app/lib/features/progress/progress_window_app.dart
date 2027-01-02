/// Standalone detached progress window (`novadrop_ui.exe --progress <id>`)
/// using NovaDrop's original progress UI design (percent ring + thick rounded
/// progress bar, Connection segments bar & per-slice breakdown grid, clean
/// two-column details card, Open when done + speed limit controls, and in-place
/// completion / error views).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/api_client.dart';
import '../../core/events_service.dart';
import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/paths.dart';
import '../../core/platform_linux.dart';
import '../../core/progress_prefs.dart';
import '../../core/theme.dart';
import '../../core/timeline_trace.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../language/language_picker_dialog.dart';
import 'progress_dialog.dart';

/// Fixed window dimensions: 560x672 rounded dialog card + 12px outer shadow margin.
const Size kProgressWindowSize = Size(584, 696);

/// Pixel offset applied per cascade slot when multiple progress windows open.
const double kProgressCascadeStep = 28.0;

/// What happens in the progress window once the download completes.
enum WhenFinishedMode { showCompletionDialog, closeWindow }

/// Computes the live native window title, e.g. `"64% - ubuntu-24.04.2-desktop-amd64.iso - NovaDrop"`.
String formatProgressWindowTitle(DownloadItem? item) {
  if (item == null || item.fileName.isEmpty) return 'NovaDrop';
  final pct = item.isCompleted
      ? 100
      : (item.progressFraction * 100).round().clamp(0, 100);
  return '$pct% - ${item.fileName} - NovaDrop';
}

/// Computes elapsed seconds and average transfer rate for a completed download.
({int elapsedSeconds, int avgSpeedBps}) computeCompletionMetrics(
  DownloadItem item, {
  DateTime? startedAtFallback,
  DateTime? finishedAtFallback,
}) {
  final start = DateTime.tryParse(item.createdAt) ?? startedAtFallback;
  final end = DateTime.tryParse(item.finishedAt) ??
      finishedAtFallback ??
      DateTime.now();
  var secs = 1;
  if (start != null) {
    final diff = end.difference(start).inSeconds;
    secs = diff < 1 ? 1 : diff;
  }
  final bytes = item.totalSize > 0 ? item.totalSize : item.downloaded;
  final avg = bytes > 0 ? (bytes / secs).round() : 0;
  return (elapsedSeconds: secs, avgSpeedBps: avg);
}

/// Formats an elapsed duration in seconds (e.g. `12s`, `2m 15s`, `1h 04m`).
String formatElapsedDuration(int seconds) {
  if (seconds <= 0) return '< 1s';
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  if (h > 0) return '${h}h ${m}m';
  if (m > 0) return '${m}m ${s}s';
  return '${s}s';
}

/// Returns true when a newly spawned `--progress` window should exit silently
/// without ever showing on screen because the download has already ended.
///
/// For auto-opened windows (`--auto`), if the download finished (or was
/// cancelled / deleted) while the child process was still booting, popping up
/// a stale progress window after the download ended is jarring and wrong.
bool shouldAbortProgressWindowOnStartup(
  DownloadItem? item, {
  required bool autoOpened,
}) {
  if (item == null) return autoOpened;
  if (item.isCancelled) return true;
  if (autoOpened && item.isCompleted) return true;
  return false;
}

/// Reads `daemon.json` and verifies `/api/v1/health` WITHOUT ever spawning
/// `novadropd`.
Future<ApiClient?> _readDaemonClientReadOnlyGlobal() async {
  try {
    final paths = NovaDropPaths.resolve();
    final infoFile = File(paths.daemonJsonPath);
    if (!infoFile.existsSync()) return null;
    final raw = await infoFile.readAsString();
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final port = (map['port'] as num?)?.toInt() ?? 0;
    final token = (map['token'] ?? '').toString();
    if (port <= 0 || token.isEmpty) return null;
    final candidate = ApiClient(port: port, token: token);
    if (await candidate.health()) {
      return candidate;
    }
    candidate.close();
    return null;
  } catch (_) {
    return null;
  }
}

/// Extracts only scheme + host (+ optional port) from a URL, never keeping
/// query strings, userinfo, paths, or auth tokens.
String safeUrlHost(String rawUrl) {
  final trimmed = rawUrl.trim();
  if (trimmed.isEmpty) return '';
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.host.isEmpty) return '';
  final scheme = uri.scheme.isNotEmpty ? '${uri.scheme}://' : '';
  final port = uri.hasPort ? ':${uri.port}' : '';
  return '$scheme${uri.host}$port';
}

/// Extracts parent folder path from a file path or directory path.
String safeParentFolder(String filePath) {
  final trimmed = filePath.trim();
  if (trimmed.isEmpty) return '';
  try {
    final sepIdx = trimmed.lastIndexOf(RegExp(r'[\\/]'));
    if (sepIdx > 0) {
      return trimmed.substring(0, sepIdx);
    }
  } catch (_) {}
  return trimmed;
}

/// Parsed CLI arguments for `--progress <id>` and `--progress-standby`.
class ProgressLaunchArgs {
  const ProgressLaunchArgs({
    required this.standbyMode,
    required this.downloadId,
    required this.cascadeSlot,
    required this.autoOpened,
    required this.name,
    required this.urlHost,
    required this.size,
    required this.saveFolder,
    required this.theme,
    required this.lang,
  });

  final bool standbyMode;
  final String downloadId;
  final int cascadeSlot;
  final bool autoOpened;
  final String name;
  final String urlHost;
  final int size;
  final String saveFolder;
  final String theme;
  final String lang;

  bool get isProgressOrStandby => standbyMode || downloadId.isNotEmpty;

  static String? _opt(List<String> args, String flag) {
    final prefix = '$flag=';
    for (var i = 0; i < args.length; i++) {
      final a = args[i].trim();
      if (a == flag && i + 1 < args.length) {
        final val = args[i + 1].trim();
        if (val.isNotEmpty) return val;
      } else if (a.startsWith(prefix)) {
        final val = a.substring(prefix.length).trim();
        if (val.isNotEmpty) return val;
      }
    }
    return null;
  }

  factory ProgressLaunchArgs.parse(List<String> args) {
    final standby = args.contains('--progress-standby');
    final id = _opt(args, '--progress') ?? '';
    final cascadeRaw = _opt(args, '--cascade');
    final cascade = (int.tryParse(cascadeRaw ?? '') ?? 0).clamp(0, 20);
    final sizeRaw = _opt(args, '--size');
    final size = int.tryParse(sizeRaw ?? '') ?? -1;
    return ProgressLaunchArgs(
      standbyMode: standby,
      downloadId: standby ? '' : id,
      cascadeSlot: cascade,
      autoOpened: args.contains('--auto'),
      name: _opt(args, '--name') ?? '',
      urlHost: _opt(args, '--url-host') ?? '',
      size: size,
      saveFolder: _opt(args, '--save') ?? '',
      theme: _opt(args, '--theme') ?? '',
      lang: _opt(args, '--lang') ?? '',
    );
  }
}

/// Builds a connecting-state [DownloadItem] from initial metadata passed via
/// CLI flags or standby `show` payload so frame 1 renders immediately without
/// waiting for the daemon HTTP/WebSocket round-trip.
DownloadItem? buildInitialProgressItem({
  required String downloadId,
  required String name,
  required String urlHost,
  required int size,
  required String saveFolder,
}) {
  if (downloadId.isEmpty) return null;
  final hasMetadata = name.isNotEmpty ||
      urlHost.isNotEmpty ||
      size >= 0 ||
      saveFolder.isNotEmpty;
  if (!hasMetadata) return null;
  final displayName = name.isNotEmpty ? name : urlHost;
  final filePath = saveFolder.isNotEmpty && displayName.isNotEmpty
      ? '$saveFolder${Platform.pathSeparator}$displayName'
      : saveFolder;
  return DownloadItem(
    id: downloadId,
    url: urlHost,
    finalUrl: '',
    fileName: displayName,
    filePath: filePath,
    category: categoryForFileName(displayName),
    totalSize: size,
    downloaded: 0,
    status: 'queued',
    speedBps: 0,
    etaSeconds: -1,
    createdAt: DateTime.now().toUtc().toIso8601String(),
    finishedAt: '',
    lastTryAt: '',
    description: '',
    errorMessage: '',
    queueId: 'main',
    maxConns: 8,
    kind: 'http',
  );
}

/// Boots the lightweight `--progress <downloadId>` or `--progress-standby`
/// process: no tray icon, no menu bar, no main window, and never starts
/// `novadropd.exe`.
///
/// Fixes B, C, D: calls `runApp()` immediately with CLI initial data without
/// blocking on SharedPreferences, daemon.json, or network round-trips.
Future<void> runProgressWindowApp({
  required String downloadId,
  int cascadeSlot = 0,
  bool autoOpened = false,
  bool standbyMode = false,
  String initialName = '',
  String initialUrlHost = '',
  int initialSize = -1,
  String initialSaveFolder = '',
  String initialTheme = '',
  String initialLang = '',
}) async {
  final initialPrefs = LocalUiPrefs(
    showProgressWindow: true,
    showCompletionDialog: true,
    maxProgressWindows: 3,
    keepProgressStandby: true,
    theme: initialTheme.isNotEmpty ? initialTheme : 'system',
    language: initialLang.isNotEmpty ? initialLang : 'en',
  );

  final initialItem = standbyMode
      ? null
      : buildInitialProgressItem(
          downloadId: downloadId,
          name: initialName,
          urlHost: initialUrlHost,
          size: initialSize,
          saveFolder: initialSaveFolder,
        );

  final windowReady = Completer<void>();

  if (isDesktopWindowManaged) {
    unawaited(() async {
      try {
        await windowManager.ensureInitialized();
        final wayland = isWaylandSession;
        final options = WindowOptions(
          size: kProgressWindowSize,
          minimumSize: kProgressWindowSize,
          maximumSize: kProgressWindowSize,
          center: !wayland,
          skipTaskbar: standbyMode,
          backgroundColor: Colors.transparent,
          title: initialItem != null
              ? formatProgressWindowTitle(initialItem)
              : 'NovaDrop',
          titleBarStyle: TitleBarStyle.hidden,
        );
        await windowManager.waitUntilReadyToShow(options, () async {
          if (Platform.isWindows || !wayland) {
            await windowManager.setAsFrameless();
            await windowManager.setHasShadow(false);
          }
          await windowManager.setResizable(false);
          await windowManager.setMaximizable(false);
          await windowManager.setBackgroundColor(Colors.transparent);
          if (standbyMode) {
            if (!wayland) {
              await windowManager.setSkipTaskbar(true);
            }
            await windowManager.hide();
            if (!windowReady.isCompleted) windowReady.complete();
            return;
          }
          if (!wayland) {
            await windowManager.center();
            if (cascadeSlot > 0) {
              try {
                final pos = await windowManager.getPosition();
                final offset = cascadeSlot * kProgressCascadeStep;
                await windowManager.setPosition(
                  Offset(pos.dx + offset, pos.dy + offset),
                );
              } catch (_) {}
            }
          }
          // Wait for Flutter's first frame to finish rasterizing so the
          // rounded card is drawn with zero blank-frame flicker.
          try {
            await WidgetsBinding.instance.endOfFrame;
          } catch (_) {}
          if (!wayland) {
            await windowManager.setAlwaysOnTop(true);
          }
          await windowManager.show();
          if (!wayland) {
            await windowManager.focus();
          }
          TimelineTrace.log('progress_child', downloadId, 'window_shown');
          if (!windowReady.isCompleted) windowReady.complete();
          if (!wayland) {
            Future<void>.delayed(const Duration(milliseconds: 600), () async {
              try {
                await windowManager.setAlwaysOnTop(false);
              } catch (_) {}
            });
          }
        });
      } catch (_) {
        if (!windowReady.isCompleted) windowReady.complete();
      }
    }());
  } else {
    windowReady.complete();
  }

  TimelineTrace.log('progress_child', downloadId, 'run_app_called', <String, Object?>{
    if (standbyMode) 'standby': true,
  });
  WidgetsBinding.instance.addPostFrameCallback((_) {
    TimelineTrace.log('progress_child', downloadId, 'first_frame_rendered', <String, Object?>{
      if (standbyMode) 'standby': true,
    });
    if (initialItem != null) {
      TimelineTrace.log('progress_child', downloadId, 'first_data_rendered', <String, Object?>{
        'source': 'cli_args',
      });
    }
  });
  runApp(
    ProgressWindowApp(
      downloadId: downloadId,
      initialPrefs: initialPrefs,
      autoOpened: autoOpened,
      standbyMode: standbyMode,
      cascadeSlot: cascadeSlot,
      initialItem: initialItem,
      windowReady: windowReady.future,
    ),
  );
}

/// Root [MaterialApp] for a detached progress window process.
class ProgressWindowApp extends StatefulWidget {
  const ProgressWindowApp({
    super.key,
    required this.downloadId,
    required this.initialPrefs,
    this.autoOpened = false,
    this.standbyMode = false,
    this.cascadeSlot = 0,
    this.initialClient,
    this.initialItem,
    this.initialSettings,
    this.windowReady,
  });

  final String downloadId;
  final LocalUiPrefs initialPrefs;
  final bool autoOpened;
  final bool standbyMode;
  final int cascadeSlot;
  final ApiClient? initialClient;
  final DownloadItem? initialItem;
  final AppSettings? initialSettings;
  final Future<void>? windowReady;

  @override
  State<ProgressWindowApp> createState() => _ProgressWindowAppState();
}

class _ProgressWindowAppState extends State<ProgressWindowApp>
    with WindowListener {
  static const Duration _kStandbyIdleTimeout = Duration(minutes: 30);
  static const Duration _kStandbyUnreachableTimeout = Duration(seconds: 60);

  ApiClient? _api;
  EventsService? _events;
  StreamSubscription<DaemonEvent>? _eventSub;
  StreamSubscription<EventsConnectionState>? _wsStateSub;

  late String _downloadId;
  late bool _standbyMode;
  late bool _autoOpened;
  late int _cascadeSlot;

  DownloadItem? _item;
  List<SegmentInfo> _segments = const <SegmentInfo>[];
  bool _loading = true;
  bool _daemonUnreachable = false;
  WhenFinishedMode _whenFinishedMode = WhenFinishedMode.showCompletionDialog;
  String _themePref = 'system';
  String _langPref = 'en';

  String _lastTitle = '';
  bool _closing = false;
  bool _didRunFinishActions = false;
  bool _firstDataLogged = false;
  DateTime _openedAt = DateTime.now();
  DateTime? _completedAt;
  Timer? _autoCloseTimer;
  Timer? _focusReleaseTimer;
  Timer? _standbyIdleTimer;
  Timer? _standbyUnreachableTimer;

  @override
  void initState() {
    super.initState();
    _downloadId = widget.downloadId;
    _standbyMode = widget.standbyMode;
    _autoOpened = widget.autoOpened;
    _cascadeSlot = widget.cascadeSlot;
    _openedAt = DateTime.now();
    _whenFinishedMode = widget.initialPrefs.showCompletionDialog
        ? WhenFinishedMode.showCompletionDialog
        : WhenFinishedMode.closeWindow;
    _themePref = widget.initialPrefs.theme;
    _langPref = widget.initialPrefs.language;
    if (_standbyMode) {
      // Static view while hidden so idle CPU stays at ~0%.
      _item = null;
      _loading = false;
    } else if (widget.initialItem != null) {
      _item = widget.initialItem;
      _loading = false;
      _firstDataLogged = true;
    }
    if (widget.initialSettings != null) {
      final s = widget.initialSettings!;
      _whenFinishedMode = s.showCompletionDialog
          ? WhenFinishedMode.showCompletionDialog
          : WhenFinishedMode.closeWindow;
      if (s.theme.isNotEmpty) _themePref = s.theme;
      if (s.language.isNotEmpty) _langPref = s.language;
    }

    if (isDesktopWindowManaged) {
      windowManager.addListener(this);
      unawaited(windowManager.setPreventClose(true));
    }
    // Load local prefs and connect to daemon in parallel after runApp().
    unawaited(Future.wait<void>(<Future<void>>[
      _loadLocalPrefsAsync(),
      _connectDaemon(),
    ]));
  }

  Future<void> _loadLocalPrefsAsync() async {
    try {
      final prefs = await LocalUiPrefs.load();
      if (!mounted) return;
      final themeUnset = widget.initialPrefs.theme == 'system';
      final langUnset = widget.initialPrefs.language == 'en';
      setState(() {
        _whenFinishedMode = prefs.showCompletionDialog
            ? WhenFinishedMode.showCompletionDialog
            : WhenFinishedMode.closeWindow;
        if (themeUnset && prefs.theme.isNotEmpty) _themePref = prefs.theme;
        if (langUnset && prefs.language.isNotEmpty) _langPref = prefs.language;
      });
    } catch (_) {}
  }

  @override
  void dispose() {
    _autoCloseTimer?.cancel();
    _focusReleaseTimer?.cancel();
    _standbyIdleTimer?.cancel();
    _standbyUnreachableTimer?.cancel();
    if (isDesktopWindowManaged) {
      windowManager.removeListener(this);
    }
    _eventSub?.cancel();
    _wsStateSub?.cancel();
    unawaited(_events?.dispose());
    _api?.close();
    super.dispose();
  }

  @override
  void onWindowClose() {
    unawaited(_closeSelf());
  }

  void _armStandbyTimers() {
    if (!_standbyMode) return;
    _standbyIdleTimer?.cancel();
    _standbyIdleTimer = Timer(_kStandbyIdleTimeout, () {
      if (mounted && _standbyMode) {
        unawaited(_closeSelf(notifyMainClosed: false));
      }
    });
  }

  void _armStandbyUnreachableTimer() {
    if (!_standbyMode || _standbyUnreachableTimer != null) return;
    _standbyUnreachableTimer = Timer(_kStandbyUnreachableTimeout, () {
      if (mounted && _standbyMode) {
        unawaited(_closeSelf(notifyMainClosed: false));
      }
    });
  }

  void _cancelStandbyUnreachableTimer() {
    _standbyUnreachableTimer?.cancel();
    _standbyUnreachableTimer = null;
  }

  Future<void> _announceStandbyReady() async {
    final api = _api;
    if (!_standbyMode || api == null) return;
    try {
      await widget.windowReady;
    } catch (_) {}
    if (!mounted || !_standbyMode) return;
    try {
      await api.sendUiCommand(target: 'main', cmd: 'standby_ready:$pid');
    } catch (_) {}
  }

  Future<void> _connectDaemon() async {
    ApiClient? client = widget.initialClient;
    if (client == null) {
      if (_standbyMode) {
        _armStandbyTimers();
        _armStandbyUnreachableTimer();
        // Retry briefly in case standby was launched while daemon was starting.
        for (var attempt = 0; attempt < 20 && mounted && _standbyMode; attempt++) {
          client = await _readDaemonClientReadOnly();
          if (client != null) break;
          await Future<void>.delayed(const Duration(seconds: 3));
        }
      } else {
        client = await _readDaemonClientReadOnly();
      }
    }
    TimelineTrace.log('progress_child', _downloadId, 'daemon_json_read', <String, Object?>{
      'connected': client != null,
      if (_standbyMode) 'standby': true,
    });
    if (!mounted) {
      client?.close();
      return;
    }
    if (client == null) {
      if (_standbyMode) {
        unawaited(_closeSelf(notifyMainClosed: false));
        return;
      }
      setState(() {
        _loading = false;
        _daemonUnreachable = true;
      });
      return;
    }
    _api = client;
    _cancelStandbyUnreachableTimer();

    // Open WebSocket immediately in parallel with HTTP fetches.
    final events = EventsService(port: client.port, token: client.token);
    _events = events;
    _eventSub = events.events.listen(_handleEvent);
    _wsStateSub = events.connectionState.listen((wsState) {
      if (!mounted) return;
      if (wsState == EventsConnectionState.connected) {
        _cancelStandbyUnreachableTimer();
        TimelineTrace.log('progress_child', _downloadId, 'ws_connected', <String, Object?>{
          if (_standbyMode) 'standby': true,
        });
        if (_standbyMode) {
          unawaited(_announceStandbyReady());
        } else if (_daemonUnreachable) {
          setState(() => _daemonUnreachable = false);
        }
      } else if (wsState == EventsConnectionState.disconnected) {
        if (_standbyMode) {
          _armStandbyUnreachableTimer();
        } else if (_item == null) {
          setState(() => _daemonUnreachable = true);
        }
      }
    });
    events.connect();

    if (_standbyMode) {
      _armStandbyTimers();
      return;
    }

    // Inform main window of our PID so double-clicks focus us instead of duplicating.
    unawaited(
      client
          .sendUiCommand(
            target: 'main',
            cmd: 'progress_opened:$_downloadId:$pid',
          )
          .catchError((_) {}),
    );

    await _fetchDownloadSnapshot(client, _downloadId);
  }

  Future<void> _fetchDownloadSnapshot(ApiClient client, String downloadId) async {
    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        client.getDownload(downloadId),
        client.getSettings().catchError((_) => const AppSettings()),
      ]);
      final item = results[0] as DownloadItem;
      final settings = results[1] as AppSettings;
      if (!mounted || _downloadId != downloadId) return;
      if (shouldAbortProgressWindowOnStartup(
        item,
        autoOpened: _autoOpened,
      )) {
        unawaited(_closeSelf());
        return;
      }
      setState(() {
        _item = item;
        _loading = false;
        _daemonUnreachable = false;
        _whenFinishedMode = settings.showCompletionDialog
            ? WhenFinishedMode.showCompletionDialog
            : WhenFinishedMode.closeWindow;
        if (settings.theme.isNotEmpty) _themePref = settings.theme;
        if (settings.language.isNotEmpty) _langPref = settings.language;
      });
      if (!_firstDataLogged) {
        _firstDataLogged = true;
        TimelineTrace.log('progress_child', _downloadId, 'first_data_rendered', <String, Object?>{
          'source': 'http_snapshot',
        });
      }
      _syncWindowTitle(item);
      if (item.isCompleted) {
        _handleCompletionTransition(item);
      }
    } catch (_) {
      if (!mounted || _downloadId != downloadId) return;
      final ok = await client.health();
      if (!mounted || _downloadId != downloadId) return;
      setState(() {
        _item = null;
        _loading = false;
        _daemonUnreachable = !ok;
      });
    }
  }

  Future<void> _adoptFromStandby(Map<String, dynamic> payload) async {
    if (!_standbyMode || !mounted) return;
    final id = (payload['id'] ?? '').toString().trim();
    if (id.isEmpty) return;

    _standbyIdleTimer?.cancel();
    _standbyIdleTimer = null;
    _cancelStandbyUnreachableTimer();

    final slot = (payload['slot'] as num?)?.toInt() ?? 0;
    final auto = payload['auto'] == true;
    final name = (payload['name'] ?? '').toString();
    final urlHost = (payload['urlHost'] ?? '').toString();
    final size = (payload['size'] as num?)?.toInt() ?? -1;
    final save = (payload['save'] ?? '').toString();
    final theme = (payload['theme'] ?? '').toString();
    final lang = (payload['lang'] ?? '').toString();

    final placeholder = buildInitialProgressItem(
      downloadId: id,
      name: name,
      urlHost: urlHost,
      size: size,
      saveFolder: save,
    );

    _standbyMode = false;
    _downloadId = id;
    _cascadeSlot = slot < 0 ? 0 : slot;
    _autoOpened = auto;
    _openedAt = DateTime.now();
    _completedAt = null;
    _didRunFinishActions = false;
    _segments = const <SegmentInfo>[];
    _firstDataLogged = placeholder != null;

    setState(() {
      _item = placeholder;
      _loading = placeholder == null;
      _daemonUnreachable = false;
      if (theme.isNotEmpty) _themePref = theme;
      if (lang.isNotEmpty) _langPref = lang;
    });
    _syncWindowTitle(placeholder);

    final api = _api;
    if (api != null) {
      unawaited(
        api
            .sendUiCommand(
              target: 'main',
              cmd: 'progress_opened:$_downloadId:$pid',
            )
            .catchError((_) {}),
      );
      unawaited(_fetchDownloadSnapshot(api, _downloadId));
    }

    if (isDesktopWindowManaged) {
      unawaited(_revealStandbyWindow(_cascadeSlot, id));
    }
  }

  Future<void> _revealStandbyWindow(int slot, String id) async {
    try {
      await widget.windowReady;
      final wayland = isWaylandSession;
      if (!wayland) {
        await windowManager.setSkipTaskbar(false);
        await windowManager.center();
        if (slot > 0) {
          try {
            final pos = await windowManager.getPosition();
            final offset = slot * kProgressCascadeStep;
            await windowManager.setPosition(
              Offset(pos.dx + offset, pos.dy + offset),
            );
          } catch (_) {}
        }
      }
      try {
        await WidgetsBinding.instance.endOfFrame;
      } catch (_) {}
      if (!wayland) {
        await windowManager.setAlwaysOnTop(true);
      }
      await windowManager.show();
      if (!wayland) {
        await windowManager.focus();
      }
      TimelineTrace.log('progress_child', id, 'window_shown', <String, Object?>{
        'standby': true,
      });
      if (_firstDataLogged) {
        TimelineTrace.log('progress_child', id, 'first_data_rendered', <String, Object?>{
          'source': 'standby_payload',
        });
      }
      if (!wayland) {
        _focusReleaseTimer?.cancel();
        _focusReleaseTimer = Timer(const Duration(milliseconds: 600), () async {
          try {
            await windowManager.setAlwaysOnTop(false);
          } catch (_) {}
        });
      }
    } catch (_) {}
  }

  /// Reads `daemon.json` and verifies `/api/v1/health` WITHOUT ever spawning
  /// `novadropd.exe`.
  Future<ApiClient?> _readDaemonClientReadOnly() =>
      _readDaemonClientReadOnlyGlobal();

  void _handleEvent(DaemonEvent event) {
    if (!mounted) return;
    if (event.type == 'ui_command') {
      var target = event.target;
      var cmd = event.cmd;
      if (event.data is Map<String, dynamic>) {
        final m = event.data as Map<String, dynamic>;
        if (target.isEmpty) target = (m['target'] ?? '').toString();
        if (cmd.isEmpty) cmd = (m['cmd'] ?? '').toString();
      }
      if (_standbyMode) {
        if (target == 'progress-standby' ||
            target == 'progress-standby:$pid') {
          if (cmd == 'exit') {
            unawaited(_closeSelf(notifyMainClosed: false));
          } else if (cmd == 'standby_ping') {
            unawaited(_announceStandbyReady());
          } else if (cmd.startsWith('{')) {
            try {
              final decoded = jsonDecode(cmd);
              if (decoded is Map<String, dynamic> &&
                  decoded['cmd'] == 'show') {
                unawaited(_adoptFromStandby(decoded));
              }
            } catch (_) {}
          }
        }
        return;
      }
      if (target == 'progress:$_downloadId' && cmd == 'focus') {
        unawaited(_bringToFrontOnce());
      }
      return;
    }

    // Ignore all download traffic while sleeping in standby mode.
    if (_standbyMode || _downloadId.isEmpty) return;

    if (event.type == 'progress' && event.data is Map<String, dynamic>) {
      final prog = ProgressEvent.fromJson(event.data as Map<String, dynamic>);
      if (prog.id != _downloadId) return;
      final prev = _item;
      if (prev == null) return;
      final next = prev.copyWith(
        status: prog.status.isNotEmpty ? prog.status : prev.status,
        totalSize: prog.totalSize >= 0 ? prog.totalSize : prev.totalSize,
        downloaded: prog.downloaded,
        speedBps: prog.speedBps,
        etaSeconds: prog.etaSeconds,
        activeConns: prog.activeConns,
        peers: prog.peers,
        seeds: prog.seeds,
        ratio: prog.ratio,
        uploadBps: prog.uploadBps,
        stage: prog.stage.isNotEmpty ? prog.stage : prev.stage,
        diskStalled: prog.diskStalled,
        errorMessage: prog.error.isNotEmpty ? prog.error : prev.errorMessage,
      );
      setState(() {
        _item = next;
        _segments = prog.segments;
      });
      _syncWindowTitle(next);
      return;
    }

    if ((event.type == 'state' || event.type == 'added') &&
        event.data is Map<String, dynamic>) {
      final item = DownloadItem.fromJson(event.data as Map<String, dynamic>);
      if (item.id != _downloadId) return;
      final prev = _item;
      final merged = item.copyWith(
        stage: item.isDownloading
            ? (item.stage.isNotEmpty ? item.stage : (prev?.stage ?? ''))
            : '',
        diskStalled: item.isDownloading ? (prev?.diskStalled ?? false) : false,
      );
      setState(() {
        _item = merged;
        _loading = false;
        _daemonUnreachable = false;
      });
      if (!_firstDataLogged) {
        _firstDataLogged = true;
        TimelineTrace.log('progress_child', _downloadId, 'first_data_rendered', <String, Object?>{
          'source': 'ws_state',
        });
      }
      _syncWindowTitle(merged);
      if (merged.isCancelled) {
        unawaited(_closeSelf());
        return;
      }
      if (merged.isCompleted && (prev == null || !prev.isCompleted)) {
        _handleCompletionTransition(merged);
      }
      return;
    }

    if (event.type == 'removed' && event.data is Map<String, dynamic>) {
      final id = ((event.data as Map<String, dynamic>)['id'] ?? '').toString();
      if (id == _downloadId) {
        unawaited(_closeSelf());
      }
    }
  }

  void _handleCompletionTransition(DownloadItem completed) {
    if (_didRunFinishActions) return;
    _didRunFinishActions = true;
    _completedAt = DateTime.now();

    if (_whenFinishedMode == WhenFinishedMode.closeWindow) {
      _autoCloseTimer?.cancel();
      _autoCloseTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) {
          unawaited(_closeSelf());
        }
      });
    }
  }

  void _syncWindowTitle(DownloadItem? item) {
    final title = formatProgressWindowTitle(item);
    if (title == _lastTitle) return;
    _lastTitle = title;
    if (isDesktopWindowManaged) {
      unawaited(windowManager.setTitle(title));
    }
  }

  Future<void> _bringToFrontOnce() async {
    if (!isDesktopWindowManaged) return;
    try {
      final wayland = isWaylandSession;
      if (!wayland && await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      if (!wayland) {
        await windowManager.setAlwaysOnTop(true);
      }
      await windowManager.show();
      if (!wayland) {
        await windowManager.focus();
        _focusReleaseTimer?.cancel();
        _focusReleaseTimer = Timer(const Duration(milliseconds: 600), () async {
          try {
            await windowManager.setAlwaysOnTop(false);
          } catch (_) {}
        });
      }
    } catch (_) {}
  }

  Future<void> _closeSelf({bool notifyMainClosed = true}) async {
    if (_closing) return;
    _closing = true;
    _autoCloseTimer?.cancel();
    _standbyIdleTimer?.cancel();
    _standbyUnreachableTimer?.cancel();
    final api = _api;
    if (api != null) {
      try {
        if (notifyMainClosed && _downloadId.isNotEmpty) {
          await api
              .sendUiCommand(
                target: 'main',
                cmd: 'progress_closed:$_downloadId',
              )
              .timeout(const Duration(milliseconds: 400));
        } else if (_standbyMode) {
          await api
              .sendUiCommand(
                target: 'main',
                cmd: 'standby_closed:$pid',
              )
              .timeout(const Duration(milliseconds: 250));
        }
      } catch (_) {}
    }
    if (isDesktopWindowManaged) {
      try {
        await windowManager.setPreventClose(false);
        await windowManager.destroy();
      } catch (_) {}
    }
    exit(0);
  }

  Future<void> _togglePauseResume() async {
    final api = _api;
    final item = _item;
    if (api == null || item == null) return;
    try {
      final updated = item.isDownloading
          ? await api.pauseDownload(item.id)
          : await api.resumeDownload(item.id);
      if (!mounted) return;
      setState(() => _item = updated);
      _syncWindowTitle(updated);
    } catch (_) {}
  }

  Future<void> _cancelDownload() async {
    final api = _api;
    final item = _item;
    if (api == null || item == null) return;
    try {
      final updated = await api.cancelDownload(item.id);
      if (mounted) {
        setState(() => _item = updated);
        _syncWindowTitle(updated);
      }
      if (updated.isCancelled) {
        await _closeSelf();
        return;
      }
    } catch (_) {
      await _closeSelf();
      return;
    }
    // Wait briefly for the async "cancelled" state event, then close.
    _autoCloseTimer?.cancel();
    _autoCloseTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        unawaited(_closeSelf());
      }
    });
  }

  Future<void> _retryDownload() async {
    final api = _api;
    final item = _item;
    if (api == null || item == null) return;
    try {
      final updated = await api.resumeDownload(item.id);
      if (!mounted) return;
      _didRunFinishActions = false;
      setState(() => _item = updated);
      _syncWindowTitle(updated);
    } catch (_) {}
  }

  void _openFilePath(String path) {
    if (path.isEmpty || kIsWeb) return;
    if (Platform.isWindows) {
      unawaited(
        Process.start('cmd', <String>['/c', 'start', '', path], runInShell: false),
      );
    } else if (Platform.isLinux) {
      unawaited(openLinuxPath(path));
    }
  }

  void _openContainingFolder(String path) {
    if (path.isEmpty || kIsWeb) return;
    if (Platform.isWindows) {
      final file = File(path);
      if (file.existsSync()) {
        unawaited(Process.start('explorer.exe', <String>['/select,', path]));
      } else {
        final dir = file.parent.path;
        unawaited(Process.start('explorer.exe', <String>[dir]));
      }
    } else if (Platform.isLinux) {
      unawaited(showLinuxFileInFolder(path));
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeMode = switch (_themePref) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
    final localeCode = normalizeLanguageCode(_langPref);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: formatProgressWindowTitle(_item),
      theme: buildNovaTheme(Brightness.light),
      darkTheme: buildNovaTheme(Brightness.dark),
      themeMode: themeMode,
      locale: Locale(localeCode),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (ctx) {
          final scheme = Theme.of(ctx).colorScheme;
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  borderRadius: NovaRadius.dialogBorder,
                  border: Border.all(color: scheme.outlineVariant),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.45 : 0.18,
                      ),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ClipRRect(
                  borderRadius: NovaRadius.dialogBorder,
                  child: Material(
                    color: scheme.surfaceContainerHigh,
                    child: ProgressWindowBody(
                      item: _item,
                      segments: _segments,
                      loading: _loading,
                      daemonUnreachable: _daemonUnreachable,
                      startedAtFallback: _openedAt,
                      finishedAtFallback: _completedAt,
                      onTitleChanged: _syncWindowTitle,
                      onPauseResume: _togglePauseResume,
                      onCancel: _cancelDownload,
                      onHide: _closeSelf,
                      onRetry: _retryDownload,
                      onClose: _closeSelf,
                      onOpenFile: () {
                        final p = _item?.filePath ?? '';
                        if (p.isNotEmpty) _openFilePath(p);
                      },
                      onOpenFolder: () {
                        final p = _item?.filePath ?? '';
                        if (p.isNotEmpty) _openContainingFolder(p);
                      },
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Restored original NovaDrop Progress UI (PercentRing + Connection segments
/// bar & per-slice breakdown + clean 2-column details card + Open when done /
/// speed limit controls + Hide/Cancel/Pause footer), adapted cleanly for the
/// detached `--progress <id>` window.
class ProgressWindowBody extends StatefulWidget {
  const ProgressWindowBody({
    super.key,
    required this.item,
    this.segments = const <SegmentInfo>[],
    this.loading = false,
    this.daemonUnreachable = false,
    this.showProgressOnStart = true,
    this.openFileWhenDone = false,
    this.startedAtFallback,
    this.finishedAtFallback,
    this.onTitleChanged,
    this.onPauseResume,
    this.onCancel,
    this.onHide,
    this.onRetry,
    this.onMinimize,
    this.onClose,
    this.onOpenFile,
    this.onOpenFolder,
    this.onSpeedLimitChanged,
    this.onOpenFileWhenDoneChanged,
    this.onShowProgressOnStartChanged,
  });

  final DownloadItem? item;
  final List<SegmentInfo> segments;
  final bool loading;
  final bool daemonUnreachable;
  final bool showProgressOnStart;
  final bool openFileWhenDone;
  final DateTime? startedAtFallback;
  final DateTime? finishedAtFallback;
  final void Function(DownloadItem? item)? onTitleChanged;
  final VoidCallback? onPauseResume;
  final VoidCallback? onCancel;
  final VoidCallback? onHide;
  final VoidCallback? onRetry;
  final VoidCallback? onMinimize;
  final VoidCallback? onClose;
  final VoidCallback? onOpenFile;
  final VoidCallback? onOpenFolder;
  final ValueChanged<int>? onSpeedLimitChanged;
  final ValueChanged<bool>? onOpenFileWhenDoneChanged;
  final ValueChanged<bool>? onShowProgressOnStartChanged;

  @override
  State<ProgressWindowBody> createState() => _ProgressWindowBodyState();
}

class _ProgressWindowBodyState extends State<ProgressWindowBody> {
  String _lastReportedTitle = '';

  @override
  void initState() {
    super.initState();
    _notifyTitleIfChanged();
  }

  @override
  void didUpdateWidget(covariant ProgressWindowBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    _notifyTitleIfChanged();
  }

  void _notifyTitleIfChanged() {
    final nextTitle = formatProgressWindowTitle(widget.item);
    if (nextTitle != _lastReportedTitle) {
      _lastReportedTitle = nextTitle;
      widget.onTitleChanged?.call(widget.item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final item = widget.item;

    final Widget content;
    if (widget.daemonUnreachable) {
      content = _buildUnreachableView(l10n, nova);
    } else if (widget.loading && item == null) {
      content = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: NovaSpace.s12),
            Text(
              l10n.statusConnecting,
              style: NovaType.style(
                size: NovaType.body,
                color: nova.textSecondary,
              ),
            ),
          ],
        ),
      );
    } else if (item == null) {
      content = _buildMissingView(l10n, nova);
    } else if (item.isCompleted) {
      content = _buildCompleteView(context, item, l10n, nova);
    } else if (item.isError) {
      content = _buildErrorView(context, item, l10n, nova);
    } else {
      content = _buildActiveProgressView(context, item, l10n, nova);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildWindowHeader(context, l10n, nova, item: item),
        Expanded(child: content),
      ],
    );
  }

  Widget _buildWindowHeader(
    BuildContext context,
    AppLocalizations l10n,
    NovaColors nova, {
    required DownloadItem? item,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onPanStart: (_) {
            if (!kIsWeb && Platform.isWindows) {
              unawaited(windowManager.startDragging());
            }
          },
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              NovaSpace.s24,
              NovaSpace.s16,
              NovaSpace.s16,
              NovaSpace.s16,
            ),
            child: Row(
              children: <Widget>[
                CategoryIconTile(
                  category: item?.category ?? 'General',
                  icon: item != null
                      ? iconForCategory(item.category)
                      : Symbols.download_rounded,
                ),
                const SizedBox(width: NovaSpace.s12),
                Expanded(
                  child: Text(
                    l10n.dialogProgressTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NovaType.style(
                      size: NovaType.dialogTitle,
                      weight: NovaType.semiBold,
                      color: nova.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.btnClose,
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    minimumSize: const Size(32, 32),
                    padding: EdgeInsets.zero,
                    shape: RoundedRectangleBorder(
                      borderRadius: NovaRadius.smallBorder,
                    ),
                  ),
                  onPressed: widget.onClose ?? widget.onHide,
                  icon: Icon(
                    Symbols.close_rounded,
                    size: NovaDimens.iconTable,
                    color: nova.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
      ],
    );
  }

  Widget _buildActiveProgressView(
    BuildContext context,
    DownloadItem item,
    AppLocalizations l10n,
    NovaColors nova,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final pctStr = (item.progressFraction * 100).toStringAsFixed(1);
    final pctInt = (item.progressFraction * 100).round();
    final activeConns = item.activeConns > 0
        ? item.activeConns
        : widget.segments.where((s) => s.state == 'running').length;
    final displayUrl = item.finalUrl.isNotEmpty ? item.finalUrl : item.url;

    final Color accentColor = switch (item.status) {
      'completed' => nova.statusDone,
      'paused' => nova.statusWarning,
      'error' => nova.statusError,
      _ => nova.statusActive,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Scrollable original 3-card layout (24 px padding, 16 px rhythm)
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(NovaSpace.s24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Card 1: Hero percent ring + filename + URL + thick rounded progress bar
                NovaSectionCard(
                  child: Row(
                    children: <Widget>[
                      PercentRing(
                        fraction: item.progressFraction,
                        label: '$pctInt%',
                        color: accentColor,
                      ),
                      const SizedBox(width: NovaSpace.s16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              item.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NovaType.style(
                                size: NovaType.body,
                                weight: NovaType.semiBold,
                                color: nova.textPrimary,
                              ),
                            ),
                            const SizedBox(height: NovaSpace.s4),
                            Tooltip(
                              message: displayUrl,
                              waitDuration: const Duration(milliseconds: 350),
                              child: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  displayUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NovaType.style(
                                    size: NovaType.caption,
                                    color: nova.textMuted,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: NovaSpace.s12),
                            ClipRRect(
                              borderRadius: NovaRadius.smallBorder,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween<double>(end: item.progressFraction),
                                duration: NovaMotion.progress,
                                curve: NovaMotion.curve,
                                builder: (context, value, _) {
                                  return LinearProgressIndicator(
                                    value: item.totalSize < 0 && item.isDownloading
                                        ? null
                                        : value,
                                    minHeight: 10,
                                    backgroundColor: nova.segmentTrack,
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      accentColor,
                                    ),
                                  );
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: NovaSpace.s16),

                // Card 2: Connection segments bar + per-slice breakdown grid
                NovaSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: <Widget>[
                          Text(
                            l10n.labelConnectionSegments,
                            style: NovaType.style(
                              size: NovaType.tableBody,
                              weight: NovaType.semiBold,
                              color: nova.textPrimary,
                            ),
                          ),
                          Text(
                            widget.segments.isEmpty
                                ? l10n.segmentsSingleStream
                                : l10n.segmentsSliceCount(
                                    widget.segments.length,
                                  ),
                            style: NovaType.style(
                              size: NovaType.caption,
                              color: nova.textMuted,
                              tabularFigures: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: NovaSpace.s12),
                      Semantics(
                        label: l10n.segmentsBarSemantics(
                          widget.segments.length,
                          pctStr,
                        ),
                        child: SegmentsBar(
                          totalSize: item.totalSize,
                          downloaded: item.downloaded,
                          segments: widget.segments,
                          completed: item.isCompleted,
                        ),
                      ),
                      if (widget.segments.isNotEmpty) ...<Widget>[
                        const SizedBox(height: NovaSpace.s12),
                        SegmentsGrid(segments: widget.segments),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: NovaSpace.s16),

                // Card 3: Clean two-column details grid
                NovaSectionCard(
                  child: Column(
                    children: <Widget>[
                      DetailsGridRow(
                        leftLabel: l10n.metricStatus,
                        leftValue: item.isDownloading && item.diskStalled
                            ? l10n.statusDiskSlowWaiting
                            : _formatStatus(item, l10n),
                        rightLabel: l10n.metricConnections,
                        rightValue: '$activeConns / ${item.maxConns}',
                      ),
                      const SizedBox(height: NovaSpace.s12),
                      DetailsGridRow(
                        leftLabel: l10n.metricDownloaded,
                        leftValue:
                            '${formatBytes(item.downloaded, unknownLabel: l10n.sizeUnknown)} / '
                            '${formatBytes(item.totalSize, unknownLabel: l10n.sizeUnknown)}',
                        rightLabel: l10n.metricTransferRate,
                        rightValue: item.isDownloading && item.diskStalled
                            ? l10n.statusDiskSlowWaiting
                            : formatSpeed(item.speedBps),
                      ),
                      const SizedBox(height: NovaSpace.s12),
                      DetailsGridRow(
                        leftLabel: l10n.metricTimeLeft,
                        leftValue: formatEta(item.etaSeconds),
                        rightLabel: l10n.metricSegments,
                        rightValue:
                            '${widget.segments.isEmpty ? 1 : widget.segments.length}',
                      ),
                      if (item.isTorrent) ...<Widget>[
                        const SizedBox(height: NovaSpace.s12),
                        DetailsGridRow(
                          leftLabel: l10n.metricPeers,
                          leftValue: '${item.peers}',
                          rightLabel: l10n.metricSeeds,
                          rightValue: '${item.seeds}',
                        ),
                      ] else if (item.isVideo &&
                          item.stage.isNotEmpty) ...<Widget>[
                        const SizedBox(height: NovaSpace.s12),
                        DetailsGridRow(
                          leftLabel: l10n.metricStage,
                          leftValue: _formatVideoStage(item.stage, l10n),
                          rightLabel: l10n.metricSavingTo,
                          rightValue: _extractDirectory(item.filePath),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        // Right-aligned footer matching NovaDialogShell exactly: Hide | Cancel | Pause
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            NovaSpace.s24,
            NovaSpace.s12,
            NovaSpace.s24,
            NovaSpace.s16,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: <Widget>[
              Tooltip(
                message: l10n.tooltipHideDownloadKeepsRunning,
                child: TextButton(
                  onPressed: widget.onHide,
                  child: Text(l10n.btnHide),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton(
                onPressed: item.isCancelling ? null : widget.onCancel,
                child: Text(
                  item.isCancelling ? l10n.statusCancelling : l10n.btnCancel,
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              FilledButton.icon(
                onPressed: (item.isPausing || item.isCancelling)
                    ? null
                    : widget.onPauseResume,
                icon: Icon(
                  item.isDownloading || item.isPausing
                      ? Symbols.pause_rounded
                      : Symbols.play_arrow_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(
                  item.isPausing
                      ? l10n.statusPausing
                      : (item.isDownloading
                          ? l10n.actionPause
                          : l10n.actionResume),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCompleteView(
    BuildContext context,
    DownloadItem item,
    AppLocalizations l10n,
    NovaColors nova,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final metrics = computeCompletionMetrics(
      item,
      startedAtFallback: widget.startedAtFallback,
      finishedAtFallback: widget.finishedAtFallback,
    );
    final saveDir = _extractDirectory(item.filePath);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(NovaSpace.s24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                NovaSectionCard(
                  child: Row(
                    children: <Widget>[
                      PercentRing(
                        fraction: 1.0,
                        label: '100%',
                        color: nova.statusDone,
                      ),
                      const SizedBox(width: NovaSpace.s16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              l10n.progressCompleteHeading,
                              style: NovaType.style(
                                size: NovaType.dialogTitle,
                                weight: NovaType.semiBold,
                                color: nova.statusDone,
                              ),
                            ),
                            const SizedBox(height: NovaSpace.s4),
                            Text(
                              item.fileName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: NovaType.style(
                                size: NovaType.body,
                                weight: NovaType.medium,
                                color: nova.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: NovaSpace.s16),
                NovaSectionCard(
                  child: Column(
                    children: <Widget>[
                      DetailsGridRow(
                        leftLabel: l10n.metricFileSize,
                        leftValue: formatBytes(
                          item.totalSize > 0 ? item.totalSize : item.downloaded,
                          unknownLabel: l10n.sizeUnknown,
                        ),
                        rightLabel: l10n.metricTimeTaken,
                        rightValue:
                            formatElapsedDuration(metrics.elapsedSeconds),
                      ),
                      const SizedBox(height: NovaSpace.s12),
                      DetailsGridRow(
                        leftLabel: l10n.metricAverageSpeed,
                        leftValue: formatSpeed(metrics.avgSpeedBps),
                        rightLabel: l10n.metricSavingTo,
                        rightValue: saveDir,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: NovaSpace.s24,
            vertical: NovaSpace.s12,
          ),
          child: Row(
            children: <Widget>[
              FilledButton.icon(
                onPressed: widget.onOpenFile,
                icon: const Icon(
                  Symbols.open_in_new_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(l10n.actionOpen),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton.icon(
                onPressed: widget.onOpenFolder,
                icon: const Icon(
                  Symbols.folder_open_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(l10n.actionOpenFolder),
              ),
              const Spacer(),
              TextButton(
                onPressed: widget.onClose,
                child: Text(l10n.btnClose),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildErrorView(
    BuildContext context,
    DownloadItem item,
    AppLocalizations l10n,
    NovaColors nova,
  ) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Padding(
            padding: const EdgeInsets.all(NovaSpace.s24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: nova.statusError.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Symbols.error_rounded,
                        color: nova.statusError,
                        size: 28,
                        fill: 1,
                      ),
                    ),
                    const SizedBox(width: NovaSpace.s12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.progressFailedHeading,
                            style: NovaType.style(
                              size: NovaType.dialogTitle,
                              weight: NovaType.semiBold,
                              color: nova.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            item.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NovaType.style(
                              size: NovaType.body,
                              color: nova.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: NovaSpace.s16),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(NovaSpace.s12),
                    decoration: BoxDecoration(
                      color: nova.statusError.withValues(alpha: 0.08),
                      borderRadius: NovaRadius.cardBorder,
                      border: Border.all(
                        color: nova.statusError.withValues(alpha: 0.3),
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        item.errorMessage.isNotEmpty
                            ? item.errorMessage
                            : l10n.statusError,
                        style: NovaType.style(
                          size: NovaType.tableBody,
                          color: nova.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: NovaSpace.s24,
            vertical: NovaSpace.s12,
          ),
          child: Row(
            children: <Widget>[
              const Spacer(),
              TextButton(
                onPressed: widget.onClose,
                child: Text(l10n.btnClose),
              ),
              const SizedBox(width: NovaSpace.s8),
              FilledButton.icon(
                onPressed: widget.onRetry,
                icon: const Icon(
                  Symbols.refresh_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(l10n.btnRetry),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildUnreachableView(AppLocalizations l10n, NovaColors nova) {
    return Padding(
      padding: const EdgeInsets.all(NovaSpace.s24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              Symbols.cloud_off_rounded,
              size: 40,
              color: nova.textMuted,
            ),
            const SizedBox(height: NovaSpace.s12),
            Text(
              l10n.progressDaemonNotRunning,
              textAlign: TextAlign.center,
              style: NovaType.style(
                size: NovaType.dialogTitle,
                weight: NovaType.semiBold,
                color: nova.textPrimary,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            FilledButton(
              onPressed: widget.onClose,
              child: Text(l10n.btnClose),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMissingView(AppLocalizations l10n, NovaColors nova) {
    return Padding(
      padding: const EdgeInsets.all(NovaSpace.s24),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.progressDownloadMissing,
              textAlign: TextAlign.center,
              style: NovaType.style(
                size: NovaType.body,
                color: nova.textSecondary,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            FilledButton(
              onPressed: widget.onClose,
              child: Text(l10n.btnClose),
            ),
          ],
        ),
      ),
    );
  }

  String _formatStatus(DownloadItem item, AppLocalizations l10n) {
    if (item.status == 'downloading' &&
        item.downloaded == 0 &&
        item.speedBps == 0) {
      return l10n.statusConnecting;
    }
    return formatStatusLabel(item.status, l10n);
  }

  String _formatVideoStage(String stage, AppLocalizations l10n) {
    switch (stage.toLowerCase()) {
      case 'downloading video':
        return l10n.videoStageDownloadingVideo;
      case 'downloading audio':
        return l10n.videoStageDownloadingAudio;
      case 'merging':
        return l10n.videoStageMerging;
      default:
        return stage;
    }
  }

  String _extractDirectory(String filePath) {
    if (filePath.isEmpty) return '';
    final winIdx = filePath.lastIndexOf('\\');
    final unixIdx = filePath.lastIndexOf('/');
    final idx = winIdx > unixIdx ? winIdx : unixIdx;
    if (idx <= 0) return filePath;
    return filePath.substring(0, idx);
  }
}
