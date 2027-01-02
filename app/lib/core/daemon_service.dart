/// Discovers `daemon.json`, auto-starts `novadropd.exe` when needed, runs a
/// 10-second `/health` watchdog, and provides authenticated [ApiClient] and
/// [EventsService] instances via Riverpod.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api_client.dart';
import 'events_service.dart';
import 'paths.dart';
import 'platform_linux.dart';

/// Daemon discovery and connection status snapshot.
enum DaemonStatus { connecting, connected, disconnected }

/// Immutable state exposed by [DaemonService].
class DaemonState {
  const DaemonState({
    this.status = DaemonStatus.connecting,
    this.api,
    this.events,
    this.error = '',
    this.isPortable = false,
    this.daemonUnresponsive = false,
    this.daemonPid,
    this.dataDir = '',
  });

  final DaemonStatus status;
  final ApiClient? api;
  final EventsService? events;
  final String error;
  final bool isPortable;
  final bool daemonUnresponsive;
  final int? daemonPid;
  final String dataDir;

  DaemonState copyWith({
    DaemonStatus? status,
    ApiClient? api,
    EventsService? events,
    String? error,
    bool? isPortable,
    bool? daemonUnresponsive,
    int? daemonPid,
    String? dataDir,
  }) {
    return DaemonState(
      status: status ?? this.status,
      api: api ?? this.api,
      events: events ?? this.events,
      error: error ?? this.error,
      isPortable: isPortable ?? this.isPortable,
      daemonUnresponsive: daemonUnresponsive ?? this.daemonUnresponsive,
      daemonPid: daemonPid ?? this.daemonPid,
      dataDir: dataDir ?? this.dataDir,
    );
  }
}

/// Manages daemon discovery, auto-launch, health watchdog, and restart.
class DaemonService extends StateNotifier<DaemonState> {
  DaemonService() : super(const DaemonState());

  static const Duration _watchdogInterval = Duration(seconds: 3);
  static const Duration _unresponsiveThreshold = Duration(seconds: 10);

  StreamSubscription<EventsConnectionState>? _wsSub;
  Timer? _watchdogTimer;
  DateTime _lastHealthyAt = DateTime.now();
  bool _healthCheckInFlight = false;
  bool _restarting = false;
  bool _disposed = false;

  /// Resolves `daemon.json` via [NovaDropPaths] (XDG runtime dir on Linux,
  /// `%APPDATA%\NovaDrop` on Windows, or `./data` in portable mode), launches
  /// `novadropd` if `/health` fails, and retries 10 times at 300 ms intervals.
  Future<void> initialize() async {
    if (_disposed) return;
    _watchdogTimer?.cancel();
    state = state.copyWith(
      status: DaemonStatus.connecting,
      error: '',
      daemonUnresponsive: false,
    );

    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final paths = NovaDropPaths.resolve();
    final isPortable = paths.portable;
    final dataDir = paths.dataDir;
    final infoFile = File(paths.daemonJsonPath);

    // In AppImage mode, copy Go binaries into persistent DataDir/bin/<ver>/
    // so novadropd and nmhost survive after the AppImage mount disappears.
    String? appImageBinDir;
    if (Platform.isLinux && NovaDropPaths.isAppImage()) {
      appImageBinDir = await ensureAppImagePersistentBinaries(
        exeDirOverride: exeDir,
        pathsOverride: paths,
      );
    }

    var found = await _tryReadAndVerify(infoFile);
    if (found == null) {
      await _launchDaemon(exeDir, paths, binDirOverride: appImageBinDir);
      for (var attempt = 0; attempt < 10; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        if (_disposed) return;
        found = await _tryReadAndVerify(infoFile);
        if (found != null) break;
      }
    }

    if (found == null) {
      final daemonName = Platform.isWindows ? 'novadropd.exe' : 'novadropd';
      final uiName = Platform.isWindows ? 'novadrop_ui.exe' : 'novadrop_ui';
      state = DaemonState(
        status: DaemonStatus.disconnected,
        error:
            'Unable to reach $daemonName. Ensure $daemonName is next to $uiName.',
        isPortable: isPortable,
        daemonUnresponsive: true,
        dataDir: dataDir,
      );
      return;
    }

    await _wsSub?.cancel();
    await state.events?.dispose();
    state.api?.close();

    final client = found.client;
    final events = EventsService(port: client.port, token: client.token);
    _wsSub = events.connectionState.listen((wsState) {
      if (_disposed) return;
      switch (wsState) {
        case EventsConnectionState.connected:
          _lastHealthyAt = DateTime.now();
          state = state.copyWith(
            status: DaemonStatus.connected,
            error: '',
            daemonUnresponsive: false,
          );
        case EventsConnectionState.connecting:
          state = state.copyWith(status: DaemonStatus.connecting);
        case EventsConnectionState.disconnected:
          state = state.copyWith(status: DaemonStatus.disconnected);
      }
    });
    events.connect();

    _lastHealthyAt = DateTime.now();
    state = DaemonState(
      status: DaemonStatus.connected,
      api: client,
      events: events,
      isPortable: isPortable,
      daemonUnresponsive: false,
      daemonPid: found.pid,
      dataDir: dataDir,
    );
    _startHealthWatchdog();
  }

  void _startHealthWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(_watchdogInterval, (_) {
      unawaited(_runHealthCheckTick());
    });
  }

  Future<void> _runHealthCheckTick() async {
    if (_disposed || _healthCheckInFlight || _restarting) return;
    final api = state.api;
    if (api == null) return;
    _healthCheckInFlight = true;
    try {
      final ok = await api.health();
      if (_disposed) return;
      if (ok) {
        _lastHealthyAt = DateTime.now();
        if (state.daemonUnresponsive) {
          state = state.copyWith(daemonUnresponsive: false);
        }
      } else {
        if (DateTime.now().difference(_lastHealthyAt) >=
                _unresponsiveThreshold &&
            !state.daemonUnresponsive) {
          state = state.copyWith(daemonUnresponsive: true);
        }
      }
    } finally {
      _healthCheckInFlight = false;
    }
  }

  /// Force-stops the hung daemon PID from `daemon.json`, starts a fresh
  /// `novadropd.exe`, and reconnects.
  Future<void> restartDaemon() async {
    if (_disposed || _restarting) return;
    _restarting = true;
    try {
      final paths = NovaDropPaths.resolve();
      final infoFile = File(paths.daemonJsonPath);

      var pidToKill = state.daemonPid;
      if (infoFile.existsSync()) {
        try {
          final map =
              jsonDecode(await infoFile.readAsString()) as Map<String, dynamic>;
          final filePid = (map['pid'] as num?)?.toInt();
          if (filePid != null && filePid > 0) {
            pidToKill = filePid;
          }
        } catch (_) {}
      }

      if (pidToKill != null && pidToKill > 0) {
        try {
          if (Platform.isWindows) {
            await Process.run(
              'taskkill',
              <String>['/F', '/PID', '$pidToKill'],
            ).timeout(const Duration(seconds: 3));
          } else {
            Process.killPid(pidToKill, ProcessSignal.sigkill);
          }
        } catch (_) {}
      }

      try {
        if (infoFile.existsSync()) {
          await infoFile.delete();
        }
      } catch (_) {}

      await Future<void>.delayed(const Duration(milliseconds: 300));
    } finally {
      _restarting = false;
    }
    await initialize();
  }

  /// Returns the daemon logs directory path for "Open diagnostics".
  String diagnosticsLogsDir() {
    return NovaDropPaths.resolve().logsDir;
  }

  Future<({ApiClient client, int? pid})?> _tryReadAndVerify(
    File infoFile,
  ) async {
    if (!infoFile.existsSync()) return null;
    try {
      final raw = await infoFile.readAsString();
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final port = (map['port'] as num?)?.toInt() ?? 0;
      final token = (map['token'] ?? '').toString();
      final pid = (map['pid'] as num?)?.toInt();
      if (port <= 0 || token.isEmpty) return null;
      final candidate = ApiClient(port: port, token: token);
      if (await candidate.health()) {
        return (client: candidate, pid: pid);
      }
      candidate.close();
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _launchDaemon(
    String exeDir,
    NovaDropPaths paths, {
    String? binDirOverride,
  }) async {
    final binary = Platform.isWindows ? 'novadropd.exe' : 'novadropd';
    String command = binary;
    if (binDirOverride != null && binDirOverride.isNotEmpty) {
      final persistent = File('$binDirOverride/$binary');
      if (persistent.existsSync()) {
        command = persistent.path;
      }
    }
    if (command == binary) {
      final adjacent = File('$exeDir${Platform.pathSeparator}$binary');
      if (adjacent.existsSync()) {
        command = adjacent.path;
      }
    }

    final childEnv = Map<String, String>.of(Platform.environment);
    if (Platform.isLinux) {
      childEnv['NOVADROP_UI_PATH'] = resolveLinuxLaunchCommand();
      if (NovaDropPaths.isAppImage()) {
        childEnv['NOVADROP_APPIMAGE'] = '1';
      }
      // Ensure logs dir exists and spawn detached (Setsid) with stdio
      // redirected to novadropd.log via sh -c exec on POSIX, or directly via
      // ProcessStartMode.detached.
      try {
        await Directory(paths.logsDir).create(recursive: true);
        final logPath = '${paths.logsDir}/novadropd.log';
        final quotedCmd = _shQuote(command);
        final quotedLog = _shQuote(logPath);
        await Process.start(
          '/bin/sh',
          <String>['-c', 'exec $quotedCmd </dev/null >>$quotedLog 2>&1'],
          environment: childEnv,
          mode: ProcessStartMode.detached,
        );
        return;
      } catch (_) {
        // Fall back to direct detached Process.start below.
      }
    }

    try {
      await Process.start(
        command,
        const <String>[],
        environment: childEnv,
        mode: ProcessStartMode.detached,
      );
    } catch (_) {
      // Retry loop reports the failure cleanly if daemon remains unreachable.
    }
  }

  static String _shQuote(String s) => "'${s.replaceAll("'", "'\\''")}'";

  @override
  void dispose() {
    _disposed = true;
    _watchdogTimer?.cancel();
    _wsSub?.cancel();
    state.events?.dispose();
    state.api?.close();
    super.dispose();
  }
}

/// Global Riverpod provider for the [DaemonService] connection state.
final daemonServiceProvider =
    StateNotifierProvider<DaemonService, DaemonState>((ref) {
  return DaemonService();
});
