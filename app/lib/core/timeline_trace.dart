/// Opt-in multi-process JSONL timeline tracing for NovaDrop UI processes.
///
/// Activated by `NOVADROP_TRACE=1` or `%APPDATA%\NovaDrop\trace.enabled`.
/// Off by default; never logs query strings, cookies, or auth tokens.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

class TimelineTrace {
  TimelineTrace._();

  static bool? _enabledCache;
  static String? _logPathCache;
  static Timer? _lagTimer;

  static String _resolveDataDir() {
    if (kIsWeb) return '';
    try {
      final exeDir = File(Platform.resolvedExecutable).parent.path;
      if (File('$exeDir${Platform.pathSeparator}portable.flag').existsSync()) {
        return '$exeDir${Platform.pathSeparator}data';
      }
      if (Platform.isWindows) {
        final appData = Platform.environment['APPDATA'];
        if (appData != null && appData.isNotEmpty) {
          return '$appData\\NovaDrop';
        }
      }
      final home = Platform.environment['HOME'] ?? exeDir;
      return '$home/.config/NovaDrop';
    } catch (_) {
      return '';
    }
  }

  static bool get enabled {
    if (kIsWeb) return false;
    final cached = _enabledCache;
    if (cached != null) return cached;
    if (Platform.environment['NOVADROP_TRACE']?.trim() == '1') {
      _enabledCache = true;
      return true;
    }
    final dir = _resolveDataDir();
    if (dir.isNotEmpty &&
        File('$dir${Platform.pathSeparator}trace.enabled').existsSync()) {
      _enabledCache = true;
      return true;
    }
    _enabledCache = false;
    return false;
  }

  /// Toggles the hidden diagnostics trace flag on disk and in memory.
  static void setEnabled(bool on) {
    if (kIsWeb) return;
    _enabledCache = on;
    final dir = _resolveDataDir();
    if (dir.isEmpty) return;
    final flag = File('$dir${Platform.pathSeparator}trace.enabled');
    try {
      if (on) {
        flag.parent.createSync(recursive: true);
        flag.writeAsStringSync('1\n', flush: true);
      } else if (flag.existsSync()) {
        flag.deleteSync();
      }
    } catch (_) {}
  }

  static String get _logPath {
    final existing = _logPathCache;
    if (existing != null) return existing;
    final dir = _resolveDataDir();
    final path = '$dir${Platform.pathSeparator}logs${Platform.pathSeparator}timeline.log';
    _logPathCache = path;
    return path;
  }

  /// Appends one JSONL trace record to `%APPDATA%\NovaDrop\logs\timeline.log`.
  static void log(
    String proc,
    String id,
    String stage, [
    Map<String, Object?>? extra,
  ]) {
    if (!enabled) return;
    final payload = <String, Object?>{
      'tsMs': DateTime.now().millisecondsSinceEpoch,
      'id': id,
      'stage': stage,
      'proc': proc,
      if (extra != null && extra.isNotEmpty) 'extra': extra,
    };
    final line = '${jsonEncode(payload)}\n';
    try {
      final f = File(_logPath);
      if (!f.parent.existsSync()) {
        f.parent.createSync(recursive: true);
      }
      final raf = f.openSync(mode: FileMode.append);
      try {
        raf.writeStringSync(line);
      } finally {
        raf.closeSync();
      }
    } catch (_) {}
  }

  /// Starts a 100 ms periodic UI isolate lag monitor that logs whenever the
  /// actual callback interval drifts more than 250 ms past 100 ms.
  static void startLagMonitor(String proc) {
    if (!enabled || _lagTimer != null) return;
    var expectedMs = DateTime.now().millisecondsSinceEpoch + 100;
    _lagTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final driftMs = nowMs - expectedMs;
      expectedMs = nowMs + 100;
      if (driftMs > 250) {
        log(proc, '', 'ui_isolate_lag', <String, Object?>{'driftMs': driftMs});
      }
    });
  }

  static void stopLagMonitor() {
    _lagTimer?.cancel();
    _lagTimer = null;
  }
}
