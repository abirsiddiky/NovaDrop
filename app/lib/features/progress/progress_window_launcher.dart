/// Manages detached per-download progress window child processes
/// (`novadrop_ui.exe --progress <id> --cascade <slot>`), enforcing the
/// concurrent auto-popup limit and focusing existing windows via WebSocket
/// `ui_command` relay instead of spawning duplicates.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';
import '../../core/models.dart';
import '../../core/timeline_trace.dart';
import 'progress_window_app.dart';

/// Callback that launches a detached child process and returns its OS PID.
typedef ProgressProcessSpawner = Future<int> Function(
  String executable,
  List<String> arguments,
);

/// Callback that returns the set of currently alive PIDs for pruning dead
/// windows when a child was closed without notifying `main`.
typedef LivePidsResolver = Future<Set<int>?> Function(String executablePath);

class _OpenProgressEntry {
  const _OpenProgressEntry({
    required this.pid,
    required this.slot,
  });

  final int pid;
  final int slot;
}

/// Tracks open detached progress windows and spawns or focuses them on demand.
class ProgressWindowLauncher {
  ProgressWindowLauncher({
    ProgressProcessSpawner? spawner,
    LivePidsResolver? livePidsResolver,
    this.executablePath,
  })  : _spawner = spawner ?? _defaultSpawner,
        _livePidsResolver = livePidsResolver ?? _defaultLivePidsResolver;

  final ProgressProcessSpawner _spawner;
  final LivePidsResolver _livePidsResolver;
  final String? executablePath;

  final Map<String, _OpenProgressEntry> _open = <String, _OpenProgressEntry>{};
  final Map<String, Completer<bool>> _standbyAcks = <String, Completer<bool>>{};
  Future<void> _serial = Future<void>.value();
  int? _standbyPid;
  int? _spawningStandbyPid;
  Timer? _standbySpawnTimer;
  Timer? _standbyBootTimeout;

  /// Snapshot of download IDs currently believed to have an open window.
  Set<String> get openDownloadIds => Set<String>.unmodifiable(_open.keys);

  /// Count of currently tracked open progress windows.
  int get openCount => _open.length;

  /// PID of the pre-warmed standby process if one is ready.
  int? get readyStandbyPid => _standbyPid;

  /// Schedules spawning a single hidden `--progress-standby` process after
  /// [delay] when [enabled] is true and no standby exists yet.
  void scheduleStandby({
    required bool enabled,
    required Duration delay,
    ApiClient? api,
  }) {
    if (kIsWeb) return;
    if (!enabled) {
      disposeStandby(api);
      return;
    }
    if (_standbyPid != null || _spawningStandbyPid != null) {
      return;
    }
    if (_standbySpawnTimer != null) {
      if (delay > Duration.zero) return;
      _standbySpawnTimer?.cancel();
      _standbySpawnTimer = null;
    }
    if (delay <= Duration.zero) {
      unawaited(_spawnStandby());
      return;
    }
    _standbySpawnTimer = Timer(delay, () {
      _standbySpawnTimer = null;
      unawaited(_spawnStandby());
    });
  }

  Future<void> _spawnStandby() async {
    if (_standbyPid != null || _spawningStandbyPid != null) return;
    final exe = executablePath ?? Platform.resolvedExecutable;
    try {
      final pid = await _spawner(exe, const <String>['--progress-standby']);
      _spawningStandbyPid = pid;
      _standbyBootTimeout?.cancel();
      _standbyBootTimeout = Timer(const Duration(seconds: 25), () {
        if (_spawningStandbyPid == pid) {
          _spawningStandbyPid = null;
        }
      });
    } catch (_) {
      _spawningStandbyPid = null;
    }
  }

  /// Stops any pending standby timer and asks an idle standby process to exit.
  void disposeStandby(ApiClient? api) {
    _standbySpawnTimer?.cancel();
    _standbySpawnTimer = null;
    _standbyBootTimeout?.cancel();
    _standbyBootTimeout = null;
    final pid = _standbyPid ?? _spawningStandbyPid;
    _standbyPid = null;
    _spawningStandbyPid = null;
    if (pid != null && api != null) {
      unawaited(
        api
            .sendUiCommand(target: 'progress-standby:$pid', cmd: 'exit')
            .catchError((_) {}),
      );
    }
  }

  /// Records that a progress window for [downloadId] opened (including windows
  /// launched externally that reported `progress_opened:<id>:<pid>`).
  void markOpened(String downloadId, {int pid = 0, int? slot}) {
    if (downloadId.isEmpty) return;
    final existing = _open[downloadId];
    if (existing != null && existing.pid > 0 && pid <= 0) return;
    _open[downloadId] = _OpenProgressEntry(
      pid: pid > 0 ? pid : (existing?.pid ?? 0),
      slot: slot ?? existing?.slot ?? _allocateSlot(),
    );
  }

  /// Removes [downloadId] when its child window reports `progress_closed:<id>`.
  void markClosed(String downloadId) {
    if (downloadId.isEmpty) return;
    _open.remove(downloadId);
  }

  /// Handles `ui_command` events targeted at `main`.
  void handleMainUiCommand(String cmd) {
    if (cmd.startsWith('standby_ready:')) {
      final pid =
          int.tryParse(cmd.substring('standby_ready:'.length).trim()) ?? 0;
      if (pid > 0) {
        _standbyPid = pid;
        if (_spawningStandbyPid == pid) {
          _spawningStandbyPid = null;
          _standbyBootTimeout?.cancel();
          _standbyBootTimeout = null;
        }
      }
      return;
    }
    if (cmd.startsWith('standby_closed:')) {
      final pid =
          int.tryParse(cmd.substring('standby_closed:'.length).trim()) ?? 0;
      if (pid > 0) {
        if (_standbyPid == pid) _standbyPid = null;
        if (_spawningStandbyPid == pid) _spawningStandbyPid = null;
      }
      return;
    }
    if (cmd.startsWith('progress_closed:')) {
      final id = cmd.substring('progress_closed:'.length).trim();
      markClosed(id);
      return;
    }
    if (cmd.startsWith('progress_opened:')) {
      final rest = cmd.substring('progress_opened:'.length).trim();
      final lastColon = rest.lastIndexOf(':');
      if (lastColon > 0) {
        final id = rest.substring(0, lastColon).trim();
        final pid = int.tryParse(rest.substring(lastColon + 1).trim()) ?? 0;
        markOpened(id, pid: pid);
        final ack = _standbyAcks.remove('$id:$pid');
        if (ack != null && !ack.isCompleted) {
          ack.complete(true);
        }
      } else if (rest.isNotEmpty) {
        markOpened(rest);
      }
    }
  }

  /// Opens a detached progress window for [downloadId], or focuses the existing
  /// one if it is already open.
  ///
  /// When [auto] is true (automatic popup on download start), respects both
  /// [enabled] and [maxWindows]. Manual opens (double-click, context menu,
  /// tray) always open or focus regardless of [enabled] / [maxWindows].
  Future<bool> openForDownload(
    String downloadId, {
    required bool auto,
    required ApiClient? api,
    required bool enabled,
    required int maxWindows,
    bool Function()? shouldStillOpen,
    DownloadItem? initialItem,
    String theme = '',
    String language = '',
    bool keepStandby = true,
  }) {
    final completer = Completer<bool>();
    _serial = _serial.then((_) async {
      try {
        final opened = await _openForDownloadSerialized(
          downloadId,
          auto: auto,
          api: api,
          enabled: enabled,
          maxWindows: maxWindows,
          shouldStillOpen: shouldStillOpen,
          initialItem: initialItem,
          theme: theme,
          language: language,
          keepStandby: keepStandby,
        );
        completer.complete(opened);
      } catch (_) {
        completer.complete(false);
      }
    });
    return completer.future;
  }

  Future<bool> _openForDownloadSerialized(
    String downloadId, {
    required bool auto,
    required ApiClient? api,
    required bool enabled,
    required int maxWindows,
    bool Function()? shouldStillOpen,
    DownloadItem? initialItem,
    String theme = '',
    String language = '',
    bool keepStandby = true,
  }) async {
    if (downloadId.isEmpty) return false;
    if (kIsWeb) return false;
    if (auto && !enabled) return false;
    if (auto && shouldStillOpen != null && !shouldStillOpen()) return false;

    final limit = maxWindows.clamp(1, 10);
    // Only shell out to tasklist when we actually need to check an existing
    // entry or reclaim a slot at the max-window limit, avoiding 200-500 ms
    // spawn latency on fast downloads.
    if (_open.containsKey(downloadId) || (auto && _open.length >= limit)) {
      await _pruneDeadEntries();
    }

    if (auto && shouldStillOpen != null && !shouldStillOpen()) return false;

    if (_open.containsKey(downloadId)) {
      if (api != null) {
        try {
          await api.sendUiCommand(
            target: 'progress:$downloadId',
            cmd: 'focus',
          );
        } catch (_) {}
      }
      return false;
    }

    if (auto) {
      if (_open.length >= limit) {
        return false;
      }
    }

    final slot = _allocateSlot();
    final safeName = initialItem?.fileName.trim() ?? '';
    final safeHost = initialItem != null ? safeUrlHost(initialItem.url) : '';
    final safeSize = initialItem?.totalSize ?? -1;
    final safeSave =
        initialItem != null ? safeParentFolder(initialItem.filePath) : '';

    // Fast path (Fix D): wake up the pre-warmed standby window via ui_command.
    final standbyPid = _standbyPid;
    if (standbyPid != null && api != null) {
      _standbyPid = null;
      final payload = jsonEncode(<String, Object?>{
        'cmd': 'show',
        'id': downloadId,
        'slot': slot,
        'auto': auto,
        if (safeName.isNotEmpty) 'name': safeName,
        if (safeHost.isNotEmpty) 'urlHost': safeHost,
        if (safeSize >= 0) 'size': safeSize,
        if (safeSave.isNotEmpty) 'save': safeSave,
        if (theme.isNotEmpty) 'theme': theme,
        if (language.isNotEmpty) 'lang': language,
      });
      final ackKey = '$downloadId:$standbyPid';
      final ack = Completer<bool>();
      _standbyAcks[ackKey] = ack;
      try {
        TimelineTrace.log('main_ui', downloadId, 'spawn_called', <String, Object?>{
          'auto': auto,
          'slot': slot,
          'standby': true,
        });
        await api.sendUiCommand(
          target: 'progress-standby:$standbyPid',
          cmd: payload,
        );
        TimelineTrace.log('main_ui', downloadId, 'spawn_returned', <String, Object?>{
          'pid': standbyPid,
          'standby': true,
        });
        _open[downloadId] = _OpenProgressEntry(pid: standbyPid, slot: slot);
        if (keepStandby) {
          scheduleStandby(
            enabled: true,
            delay: const Duration(seconds: 2),
            api: api,
          );
        }
        // Background liveness check: if the standby died externally before
        // acknowledging, seamlessly spawn a direct --progress child.
        unawaited(() async {
          final ok = await ack.future.timeout(
            const Duration(milliseconds: 700),
            onTimeout: () => false,
          );
          _standbyAcks.remove(ackKey);
          if (!ok && _open[downloadId]?.pid == standbyPid) {
            _open.remove(downloadId);
            if (!auto || (shouldStillOpen?.call() ?? true)) {
              await _spawnDirectChild(
                downloadId: downloadId,
                slot: slot,
                auto: auto,
                safeName: safeName,
                safeHost: safeHost,
                safeSize: safeSize,
                safeSave: safeSave,
                theme: theme,
                language: language,
              );
            }
          }
        }());
        return true;
      } catch (_) {
        _standbyAcks.remove(ackKey);
        // Fall through to direct child spawn below.
      }
    }

    return _spawnDirectChild(
      downloadId: downloadId,
      slot: slot,
      auto: auto,
      safeName: safeName,
      safeHost: safeHost,
      safeSize: safeSize,
      safeSave: safeSave,
      theme: theme,
      language: language,
      rescheduleStandby: keepStandby,
    );
  }

  Future<bool> _spawnDirectChild({
    required String downloadId,
    required int slot,
    required bool auto,
    required String safeName,
    required String safeHost,
    required int safeSize,
    required String safeSave,
    required String theme,
    required String language,
    bool rescheduleStandby = false,
  }) async {
    // Avoid booting a standby process concurrently with a direct child spawn
    // (e.g. cold-start first download before the initial 3s standby timer).
    if (_standbySpawnTimer != null) {
      _standbySpawnTimer?.cancel();
      _standbySpawnTimer = null;
      if (rescheduleStandby) {
        scheduleStandby(enabled: true, delay: const Duration(seconds: 6));
      }
    }
    final exe = executablePath ?? Platform.resolvedExecutable;
    final args = <String>[
      '--progress',
      downloadId,
      '--cascade',
      '$slot',
      if (auto) '--auto',
      if (safeName.isNotEmpty) ...<String>['--name', safeName],
      if (safeHost.isNotEmpty) ...<String>['--url-host', safeHost],
      if (safeSize >= 0) ...<String>['--size', '$safeSize'],
      if (safeSave.isNotEmpty) ...<String>['--save', safeSave],
      if (theme.isNotEmpty) ...<String>['--theme', theme],
      if (language.isNotEmpty) ...<String>['--lang', language],
    ];
    try {
      TimelineTrace.log('main_ui', downloadId, 'spawn_called', <String, Object?>{
        'auto': auto,
        'slot': slot,
        'standby': false,
      });
      final pid = await _spawner(exe, args);
      TimelineTrace.log('main_ui', downloadId, 'spawn_returned', <String, Object?>{
        'pid': pid,
        'standby': false,
      });
      _open[downloadId] = _OpenProgressEntry(pid: pid, slot: slot);
      return true;
    } catch (_) {
      return false;
    }
  }

  int _allocateSlot() {
    final used = _open.values.map((e) => e.slot).toSet();
    for (var s = 0; s < 10; s++) {
      if (!used.contains(s)) return s;
    }
    return _open.length % 8;
  }

  Future<void> _pruneDeadEntries() async {
    if (_open.isEmpty) return;
    final hasTrackedPids = _open.values.any((e) => e.pid > 0);
    if (!hasTrackedPids) return;
    final exe = executablePath ?? Platform.resolvedExecutable;
    final livePids = await _livePidsResolver(exe);
    if (livePids == null) return;
    _open.removeWhere((_, entry) => entry.pid > 0 && !livePids.contains(entry.pid));
  }

  static Future<int> _defaultSpawner(
    String executable,
    List<String> arguments,
  ) async {
    final proc = await Process.start(
      executable,
      arguments,
      mode: ProcessStartMode.detached,
    );
    return proc.pid;
  }

  static Future<Set<int>?> _defaultLivePidsResolver(
    String executablePath,
  ) async {
    if (Platform.isLinux) {
      try {
        final procDir = Directory('/proc');
        if (!procDir.existsSync()) return null;
        final pids = <int>{};
        for (final entry in procDir.listSync(followLinks: false)) {
          final name = entry.path.split('/').last;
          final pid = int.tryParse(name);
          if (pid != null && pid > 0) {
            pids.add(pid);
          }
        }
        return pids;
      } catch (_) {
        return null;
      }
    }
    if (!Platform.isWindows) return null;
    try {
      final sep = executablePath.lastIndexOf(Platform.pathSeparator);
      final exeName =
          sep >= 0 ? executablePath.substring(sep + 1) : executablePath;
      if (exeName.isEmpty) return null;
      final res = await Process.run(
        'tasklist',
        <String>['/FI', 'IMAGENAME eq $exeName', '/NH', '/FO', 'CSV'],
      ).timeout(const Duration(seconds: 2));
      if (res.exitCode != 0) return null;
      final out = res.stdout.toString();
      final pids = <int>{};
      for (final rawLine in out.split('\n')) {
        final line = rawLine.trim();
        if (line.isEmpty || !line.startsWith('"')) continue;
        // CSV format: "novadrop_ui.exe","12345","Console","1","45,000 K"
        final parts = line.split('","');
        if (parts.length >= 2) {
          final pidStr = parts[1].replaceAll('"', '').trim();
          final pid = int.tryParse(pidStr);
          if (pid != null && pid > 0) {
            pids.add(pid);
          }
        }
      }
      return pids;
    } catch (_) {
      return null;
    }
  }
}
