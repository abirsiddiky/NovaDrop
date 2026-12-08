/// Manages detached per-download progress window child processes
/// (`novadrop_ui.exe --progress <id> --cascade <slot>`), enforcing the
/// concurrent auto-popup limit and focusing existing windows via WebSocket
/// `ui_command` relay instead of spawning duplicates.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/api_client.dart';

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
  Future<void> _serial = Future<void>.value();

  /// Snapshot of download IDs currently believed to have an open window.
  Set<String> get openDownloadIds => Set<String>.unmodifiable(_open.keys);

  /// Count of currently tracked open progress windows.
  int get openCount => _open.length;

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
    final exe = executablePath ?? Platform.resolvedExecutable;
    final args = <String>[
      '--progress',
      downloadId,
      '--cascade',
      '$slot',
      if (auto) '--auto',
    ];
    try {
      final pid = await _spawner(exe, args);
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
