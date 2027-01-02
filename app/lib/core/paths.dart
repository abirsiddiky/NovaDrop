/// Cross-platform NovaDrop path resolver shared between Flutter UI and Go
/// daemon (`internal/appdirs`).
///
/// Linux follows XDG Base Directory Specification:
///   - config:   $XDG_CONFIG_HOME/NovaDrop (default ~/.config/NovaDrop)
///   - data:     $XDG_DATA_HOME/NovaDrop   (default ~/.local/share/NovaDrop)
///   - logs:     $XDG_STATE_HOME/NovaDrop/logs (default ~/.local/state/NovaDrop/logs)
///   - runtime:  `$XDG_RUNTIME_DIR/novadrop` (fallback `/tmp/novadrop-<uid>`)
///   - downloads: XDG_DOWNLOAD_DIR from user-dirs.dirs, else `xdg-user-dir DOWNLOAD`,
///                else ~/Downloads, then /NovaDrop
///
/// When `portable.flag` exists next to the executable, all paths stay under
/// `<exeDir>/data`.
library;

import 'dart:io';

/// Resolved NovaDrop filesystem paths matching `novadropd --print-paths`.
class NovaDropPaths {
  const NovaDropPaths({
    required this.portable,
    required this.configDir,
    required this.dataDir,
    required this.logsDir,
    required this.runtimeDir,
    required this.downloadsRoot,
    required this.daemonJsonPath,
    required this.lockPath,
  });

  final bool portable;
  final String configDir;
  final String dataDir;
  final String logsDir;
  final String runtimeDir;
  final String downloadsRoot;
  final String daemonJsonPath;
  final String lockPath;

  String get uiSingleInstanceSocketPath =>
      _join(runtimeDir, 'novadrop_ui.sock', _sepForPath(runtimeDir));

  String get traceFlagPath =>
      _join(configDir, 'trace.enabled', _sepForPath(configDir));

  String get timelineLogPath =>
      _join(logsDir, 'timeline.log', _sepForPath(logsDir));

  String get persistentBinRoot =>
      _join(dataDir, 'bin', _sepForPath(dataDir));

  Map<String, Object?> toJson() => <String, Object?>{
        'portable': portable,
        'configDir': configDir,
        'dataDir': dataDir,
        'logsDir': logsDir,
        'runtimeDir': runtimeDir,
        'downloadsRoot': downloadsRoot,
        'daemonJsonPath': daemonJsonPath,
        'lockPath': lockPath,
      };

  static bool isAppImage({Map<String, String>? env}) {
    final e = env ?? Platform.environment;
    return (e['NOVADROP_APPIMAGE'] ?? '').trim() == '1';
  }

  /// Resolves all NovaDrop paths using the same rules as `internal/appdirs`.
  static NovaDropPaths resolve({
    String? executablePath,
    Map<String, String>? env,
    bool? isLinuxOverride,
    bool? isWindowsOverride,
    int? uidOverride,
    String? xdgUserDirDownloadOutput,
  }) {
    final e = env ?? Platform.environment;
    final isWin = isWindowsOverride ?? Platform.isWindows;
    final isLinux = isLinuxOverride ?? Platform.isLinux;
    final sep = isWin ? r'\' : '/';

    final resolvedExe = executablePath ?? Platform.resolvedExecutable;
    final exeDir = File(resolvedExe).parent.path;
    final portable = File(_join(exeDir, 'portable.flag', sep)).existsSync();

    if (portable) {
      final base = _join(exeDir, 'data', sep);
      return NovaDropPaths(
        portable: true,
        configDir: base,
        dataDir: base,
        logsDir: _join(base, 'logs', sep),
        runtimeDir: base,
        downloadsRoot: _join(base, 'Downloads', sep),
        daemonJsonPath: _join(base, 'daemon.json', sep),
        lockPath: _join(base, 'novadropd.lock', sep),
      );
    }

    if (isWin) {
      final appData = (e['APPDATA'] ?? '').trim();
      final base = appData.isNotEmpty
          ? _join(appData, 'NovaDrop', sep)
          : _join(exeDir, 'NovaDrop', sep);
      final userProfile = (e['USERPROFILE'] ?? '').trim();
      final dlBase = userProfile.isNotEmpty
          ? _join(userProfile, 'Downloads', sep)
          : _join(base, 'Downloads', sep);
      return NovaDropPaths(
        portable: false,
        configDir: base,
        dataDir: base,
        logsDir: _join(base, 'logs', sep),
        runtimeDir: base,
        downloadsRoot: _join(dlBase, 'NovaDrop', sep),
        daemonJsonPath: _join(base, 'daemon.json', sep),
        lockPath: _join(base, 'novadropd.lock', sep),
      );
    }

    if (isLinux) {
      final home = _cleanPosixPath((e['HOME'] ?? '').trim().isNotEmpty
          ? e['HOME']!.trim()
          : exeDir);

      final xdgCfg = _xdgAbsDir(e['XDG_CONFIG_HOME']) ?? '$home/.config';
      final xdgData = _xdgAbsDir(e['XDG_DATA_HOME']) ?? '$home/.local/share';
      final xdgState = _xdgAbsDir(e['XDG_STATE_HOME']) ?? '$home/.local/state';
      final xdgRun = _xdgAbsDir(e['XDG_RUNTIME_DIR']);

      final configDir = '$xdgCfg/NovaDrop';
      final dataDir = '$xdgData/NovaDrop';
      final logsDir = '$xdgState/NovaDrop/logs';
      final uid = uidOverride ?? _linuxCurrentUid();
      final runtimeDir =
          xdgRun != null ? '$xdgRun/novadrop' : '/tmp/novadrop-$uid';

      final dlBase = _resolveLinuxDownloadsDir(
        home: home,
        xdgConfigHome: xdgCfg,
        xdgUserDirOverride: xdgUserDirDownloadOutput,
      );

      return NovaDropPaths(
        portable: false,
        configDir: configDir,
        dataDir: dataDir,
        logsDir: logsDir,
        runtimeDir: runtimeDir,
        downloadsRoot: '$dlBase/NovaDrop',
        daemonJsonPath: '$runtimeDir/daemon.json',
        lockPath: '$runtimeDir/novadropd.lock',
      );
    }

    // macOS / other Unix fallback.
    final home = _cleanPosixPath((e['HOME'] ?? '').trim().isNotEmpty
        ? e['HOME']!.trim()
        : exeDir);
    final base = Platform.isMacOS
        ? '$home/Library/Application Support/NovaDrop'
        : '$home/.config/NovaDrop';
    return NovaDropPaths(
      portable: false,
      configDir: base,
      dataDir: base,
      logsDir: '$base/logs',
      runtimeDir: base,
      downloadsRoot: '$home/Downloads/NovaDrop',
      daemonJsonPath: '$base/daemon.json',
      lockPath: '$base/novadropd.lock',
    );
  }

  /// Ensures [runtimeDir] exists with mode 0700 on Linux.
  Future<void> ensureRuntimeDir() async {
    final dir = Directory(runtimeDir);
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    if (Platform.isLinux && !portable) {
      try {
        await Process.run('chmod', <String>['700', runtimeDir]);
      } catch (_) {}
    }
  }

  static String? _xdgAbsDir(String? raw) {
    final v = (raw ?? '').trim();
    if (v.isEmpty || !v.startsWith('/')) return null;
    return _cleanPosixPath(v);
  }

  static String _cleanPosixPath(String p) {
    var out = p.replaceAll(RegExp(r'/+'), '/');
    if (out.length > 1 && out.endsWith('/')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static int _linuxCurrentUid() {
    try {
      final raw = File('/proc/self/status').readAsStringSync();
      for (final line in raw.split('\n')) {
        if (line.startsWith('Uid:')) {
          final parts = line.split(RegExp(r'\s+'));
          if (parts.length >= 2) {
            final uid = int.tryParse(parts[1]);
            if (uid != null) return uid;
          }
        }
      }
    } catch (_) {}
    try {
      final res = Process.runSync('id', const <String>['-u']);
      if (res.exitCode == 0) {
        final uid = int.tryParse(res.stdout.toString().trim());
        if (uid != null) return uid;
      }
    } catch (_) {}
    return 1000;
  }

  static String _resolveLinuxDownloadsDir({
    required String home,
    required String xdgConfigHome,
    String? xdgUserDirOverride,
  }) {
    final fromFile =
        parseUserDirsDownload('$xdgConfigHome/user-dirs.dirs', home);
    if (fromFile != null && fromFile.isNotEmpty) {
      return fromFile;
    }

    if (xdgUserDirOverride != null) {
      final trimmed = xdgUserDirOverride.trim();
      if (trimmed.startsWith('/')) {
        return _cleanPosixPath(trimmed);
      }
    } else {
      try {
        final res = Process.runSync(
          'xdg-user-dir',
          const <String>['DOWNLOAD'],
          environment: <String, String>{
            ...Platform.environment,
            'HOME': home,
            'XDG_CONFIG_HOME': xdgConfigHome,
          },
        );
        if (res.exitCode == 0) {
          final cand = res.stdout.toString().trim();
          if (cand.startsWith('/')) {
            return _cleanPosixPath(cand);
          }
        }
      } catch (_) {}
    }

    return '$home/Downloads';
  }

  static String? parseUserDirsDownload(String filePath, String home) {
    final f = File(filePath);
    if (!f.existsSync()) return null;
    try {
      for (final rawLine in f.readAsLinesSync()) {
        final line = rawLine.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        if (!line.startsWith('XDG_DOWNLOAD_DIR=')) continue;
        var val = line.substring('XDG_DOWNLOAD_DIR='.length).trim();
        if (val.length >= 2 && val.startsWith('"') && val.endsWith('"')) {
          val = val.substring(1, val.length - 1);
        }
        val = val
            .replaceAll(r'\"', '"')
            .replaceAll(r'\$', r'$')
            .replaceAll(r'\\', r'\');
        if (val == r'$HOME' || val == r'${HOME}') {
          val = home;
        } else if (val.startsWith(r'$HOME/')) {
          val = '$home/${val.substring(r'$HOME/'.length)}';
        } else if (val.startsWith(r'${HOME}/')) {
          val = '$home/${val.substring(r'${HOME}/'.length)}';
        }
        val = val.trim();
        if (val.startsWith('/')) {
          return _cleanPosixPath(val);
        }
      }
    } catch (_) {}
    return null;
  }

  static String _sepForPath(String p) => p.contains(r'\') ? r'\' : '/';

  static String _join(String a, String b, String sep) {
    if (a.endsWith(sep)) return '$a$b';
    return '$a$sep$b';
  }
}
