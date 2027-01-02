/// Linux desktop helpers: Wayland/X11 session detection, AppIndicator D-Bus
/// availability check, autostart .desktop entry, xdg-open / FileManager1,
/// xdg-mime handler registration, AppImage persistent binary extraction, and
/// Unix-socket single-instance argument forwarding.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'paths.dart';

/// Application ID matching CMake `APPLICATION_ID`, `.desktop` filename, and
/// `StartupWMClass`.
const String kLinuxAppId = 'io.github.abirsiddiky.NovaDrop';
const String kLinuxDesktopFileName = '$kLinuxAppId.desktop';

/// SharedPreferences keys for Linux-specific preferences and one-time hints.
abstract final class LinuxDesktopPrefs {
  static const String useCustomTitleBar = 'novadrop.use_custom_title_bar';
  static const String trayHintShown = 'novadrop.linux_tray_hint_shown';
  static const String appImageMenuPromptDismissed =
      'novadrop.appimage_menu_prompt_dismissed';
}

/// Active Linux display session type.
enum LinuxSessionType { wayland, x11, unknown }

/// Detects the current Linux display session type from `XDG_SESSION_TYPE`
/// (falling back to `WAYLAND_DISPLAY` and `DISPLAY`).
LinuxSessionType detectLinuxSessionType({Map<String, String>? env}) {
  if (!Platform.isLinux) return LinuxSessionType.unknown;
  final e = env ?? Platform.environment;
  final raw = (e['XDG_SESSION_TYPE'] ?? '').trim().toLowerCase();
  if (raw == 'wayland') return LinuxSessionType.wayland;
  if (raw == 'x11') return LinuxSessionType.x11;
  if ((e['WAYLAND_DISPLAY'] ?? '').trim().isNotEmpty) {
    return LinuxSessionType.wayland;
  }
  if ((e['DISPLAY'] ?? '').trim().isNotEmpty) {
    return LinuxSessionType.x11;
  }
  return LinuxSessionType.unknown;
}

/// True when running on a Linux Wayland compositor where client-driven window
/// positioning, always-on-top, and force-focus APIs are ignored or unsupported.
bool get isWaylandSession =>
    !kIsWeb &&
    Platform.isLinux &&
    detectLinuxSessionType() == LinuxSessionType.wayland;

/// True when running under `flutter test` (widget/unit test harness).
bool get isFlutterTest => Platform.environment.containsKey('FLUTTER_TEST');

/// True on desktop platforms managed through `window_manager` (Windows & Linux),
/// disabled during automated `flutter test` runs so tests never touch real OS
/// windows, D-Bus, or spawn background child processes.
bool get isDesktopWindowManaged =>
    !kIsWeb && !isFlutterTest && (Platform.isWindows || Platform.isLinux);

/// Reads whether the user enabled the custom frameless title bar.
/// Defaults to `false` on Linux (native GTK title bar) and `true` on Windows.
Future<bool> loadUseCustomTitleBarPref() async {
  if (!Platform.isLinux) return true;
  try {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(LinuxDesktopPrefs.useCustomTitleBar) ?? false;
  } catch (_) {
    return false;
  }
}

Future<void> saveUseCustomTitleBarPref(bool enabled) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(LinuxDesktopPrefs.useCustomTitleBar, enabled);
  } catch (_) {}
}

/// Checks whether a system tray host (`org.kde.StatusNotifierWatcher` or
/// `org.freedesktop.StatusNotifierWatcher`) is active on the session D-Bus.
Future<bool> hasLinuxStatusNotifierWatcher() async {
  if (!Platform.isLinux) return true;
  for (final name in const <String>[
    'org.kde.StatusNotifierWatcher',
    'org.freedesktop.StatusNotifierWatcher',
  ]) {
    try {
      final res = await Process.run(
        'dbus-send',
        <String>[
          '--session',
          '--dest=org.freedesktop.DBus',
          '--type=method_call',
          '--print-reply',
          '/org/freedesktop/DBus',
          'org.freedesktop.DBus.NameHasOwner',
          'string:$name',
        ],
      ).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0 &&
          res.stdout.toString().contains('boolean true')) {
        return true;
      }
    } catch (_) {}
  }
  return false;
}

/// Returns the preferred command line executable for `.desktop` autostart and
/// menu entries on Linux.
String resolveLinuxLaunchCommand() {
  final env = Platform.environment;
  if (NovaDropPaths.isAppImage(env: env)) {
    final appImagePath = (env['APPIMAGE'] ?? '').trim();
    if (appImagePath.isNotEmpty) {
      return appImagePath;
    }
  }
  // Prefer the system or user wrapper `novadrop-ui` if present in PATH.
  for (final cand in const <String>[
    '/usr/bin/novadrop-ui',
  ]) {
    if (File(cand).existsSync()) return cand;
  }
  final home = (env['HOME'] ?? '').trim();
  if (home.isNotEmpty) {
    final userBin = '$home/.local/bin/novadrop-ui';
    if (File(userBin).existsSync()) return userBin;
  }
  return Platform.resolvedExecutable;
}

/// Creates or removes `~/.config/autostart/io.github.abirsiddiky.NovaDrop.desktop`.
Future<void> syncLinuxAutostart(bool enable) async {
  if (!Platform.isLinux) return;
  final env = Platform.environment;
  final home = (env['HOME'] ?? '').trim();
  if (home.isEmpty) return;
  final rawCfg = (env['XDG_CONFIG_HOME'] ?? '').trim();
  final cfgBase =
      rawCfg.isNotEmpty && rawCfg.startsWith('/') ? rawCfg : '$home/.config';
  final file = File('$cfgBase/autostart/$kLinuxDesktopFileName');

  try {
    if (!enable) {
      if (file.existsSync()) {
        await file.delete();
      }
      return;
    }
    await file.parent.create(recursive: true);
    final cmd = resolveLinuxLaunchCommand();
    final quotedCmd = cmd.contains(' ') ? '"$cmd"' : cmd;
    final content = '''[Desktop Entry]
Type=Application
Name=NovaDrop
Comment=Multi-segment desktop download manager
Exec=$quotedCmd --minimized
Icon=$kLinuxAppId
Terminal=false
Categories=Network;FileTransfer;P2P;
X-GNOME-Autostart-enabled=true
''';
    await file.writeAsString(content);
  } catch (_) {}
}

/// Registers NovaDrop as the default handler for `magnet:` URIs and `.torrent`
/// files on Linux via `xdg-mime default`.
Future<bool> registerLinuxMimeHandlers() async {
  if (!Platform.isLinux) return false;
  try {
    final res = await Process.run(
      'xdg-mime',
      const <String>[
        'default',
        kLinuxDesktopFileName,
        'x-scheme-handler/magnet',
        'application/x-bittorrent',
      ],
    ).timeout(const Duration(seconds: 5));
    return res.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Opens a file or folder path on Linux using `xdg-open`.
Future<bool> openLinuxPath(String targetPath) async {
  if (!Platform.isLinux || targetPath.trim().isEmpty) return false;
  try {
    await Process.start(
      'xdg-open',
      <String>[targetPath],
      mode: ProcessStartMode.detached,
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Reveals [filePath] in the Linux file manager via freedesktop FileManager1
/// D-Bus interface, falling back to `xdg-open` on its parent folder.
Future<bool> showLinuxFileInFolder(String filePath) async {
  if (!Platform.isLinux || filePath.trim().isEmpty) return false;
  final file = File(filePath);
  if (file.existsSync()) {
    try {
      final uri = Uri.file(file.absolute.path).toString();
      final res = await Process.run(
        'dbus-send',
        <String>[
          '--session',
          '--dest=org.freedesktop.FileManager1',
          '--type=method_call',
          '/org/freedesktop/FileManager1',
          'org.freedesktop.FileManager1.ShowItems',
          'array:string:$uri',
          'string:',
        ],
      ).timeout(const Duration(seconds: 2));
      if (res.exitCode == 0) {
        return true;
      }
    } catch (_) {}
  }
  return openLinuxPath(file.parent.path);
}

/// Extracts bundled Go binaries (`novadropd`, `nmhost`, `novadrop`,
/// `novadrop-mcp`) out of the ephemeral AppImage mount into
/// `<DataDir>/bin/<version>/` so the daemon and native messaging host survive
/// after the AppImage UI exits.
Future<String?> ensureAppImagePersistentBinaries({
  String? exeDirOverride,
  NovaDropPaths? pathsOverride,
}) async {
  if (!Platform.isLinux || !NovaDropPaths.isAppImage()) return null;
  final paths = pathsOverride ?? NovaDropPaths.resolve();
  final exeDir =
      exeDirOverride ?? File(Platform.resolvedExecutable).parent.path;

  var ver = '1.0.1';
  final verFile = File('$exeDir/VERSION');
  if (verFile.existsSync()) {
    final raw = verFile.readAsStringSync().trim();
    if (raw.isNotEmpty) ver = raw;
  }

  final targetDir = Directory('${paths.persistentBinRoot}/$ver');
  if (!targetDir.existsSync()) {
    await targetDir.create(recursive: true);
  }

  const binaries = <String>[
    'novadropd',
    'nmhost',
    'novadrop',
    'novadrop-mcp',
  ];

  var copiedAny = false;
  for (final name in binaries) {
    final src = File('$exeDir/$name');
    if (!src.existsSync()) continue;
    final dst = File('${targetDir.path}/$name');
    final srcStat = src.statSync();
    var needsCopy = !dst.existsSync();
    if (!needsCopy) {
      final dstStat = dst.statSync();
      if (dstStat.size != srcStat.size) {
        needsCopy = true;
      }
    }
    if (needsCopy) {
      final tmp = File('${dst.path}.tmp.$pid');
      await src.copy(tmp.path);
      try {
        await Process.run('chmod', <String>['755', tmp.path]);
      } catch (_) {}
      if (dst.existsSync()) {
        try {
          await dst.delete();
        } catch (_) {}
      }
      await tmp.rename(dst.path);
      copiedAny = true;
    }
  }

  // Register nmhost from the persistent copy (never from /tmp/.mount_*).
  final nmhostBin = File('${targetDir.path}/nmhost');
  if (copiedAny && nmhostBin.existsSync()) {
    try {
      await Process.run(nmhostBin.path, const <String>['--register'])
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  return targetDir.path;
}

/// Checks whether a per-user `.desktop` entry already exists for the AppImage.
bool isAppImageMenuInstalled() {
  if (!Platform.isLinux) return true;
  final env = Platform.environment;
  final home = (env['HOME'] ?? '').trim();
  if (home.isEmpty) return true;
  final rawData = (env['XDG_DATA_HOME'] ?? '').trim();
  final dataBase = rawData.isNotEmpty && rawData.startsWith('/')
      ? rawData
      : '$home/.local/share';
  return File('$dataBase/applications/$kLinuxDesktopFileName').existsSync();
}

/// Installs a per-user `.desktop` entry and icon for the running AppImage.
Future<bool> installAppImageMenuEntry() async {
  if (!Platform.isLinux) return false;
  final env = Platform.environment;
  final appImagePath = (env['APPIMAGE'] ?? '').trim();
  if (appImagePath.isEmpty) return false;

  final home = (env['HOME'] ?? '').trim();
  if (home.isEmpty) return false;
  final rawData = (env['XDG_DATA_HOME'] ?? '').trim();
  final dataBase = rawData.isNotEmpty && rawData.startsWith('/')
      ? rawData
      : '$home/.local/share';

  try {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final srcIcon =
        File('$exeDir/data/flutter_assets/assets/brand/logo-mark-512.png');
    if (srcIcon.existsSync()) {
      final dstIcon = File(
          '$dataBase/icons/hicolor/512x512/apps/$kLinuxAppId.png');
      await dstIcon.parent.create(recursive: true);
      await srcIcon.copy(dstIcon.path);
    }

    final desktopFile = File('$dataBase/applications/$kLinuxDesktopFileName');
    await desktopFile.parent.create(recursive: true);
    final quoted = appImagePath.contains(' ') ? '"$appImagePath"' : appImagePath;
    await desktopFile.writeAsString('''[Desktop Entry]
Type=Application
Name=NovaDrop
GenericName=Download Manager
Comment=Multi-segment desktop download manager
Exec=$quoted %U
Icon=$kLinuxAppId
Terminal=false
Categories=Network;FileTransfer;P2P;
MimeType=x-scheme-handler/magnet;application/x-bittorrent;
StartupWMClass=$kLinuxAppId
''');

    try {
      await Process.run(
        'update-desktop-database',
        <String>['$dataBase/applications'],
      ).timeout(const Duration(seconds: 5));
    } catch (_) {}
    return true;
  } catch (_) {
    return false;
  }
}

/// Parses positional CLI arguments (`magnet:`, `.torrent`, `http://`, `https://`)
/// passed to `novadrop_ui`.
List<String> extractPositionalLaunchTargets(List<String> args) {
  final out = <String>[];
  var skipNext = false;
  const valueFlags = <String>{
    '--progress',
    '--cascade',
    '--video',
    '--name',
    '--url-host',
    '--size',
    '--save',
    '--theme',
    '--lang',
    '--data-dir',
  };
  for (final raw in args) {
    final a = raw.trim();
    if (a.isEmpty) continue;
    if (skipNext) {
      skipNext = false;
      continue;
    }
    if (valueFlags.contains(a)) {
      skipNext = true;
      continue;
    }
    if (a.startsWith('-')) continue;
    final low = a.toLowerCase();
    if (low.startsWith('magnet:') ||
        low.startsWith('http://') ||
        low.startsWith('https://') ||
        low.endsWith('.torrent') ||
        low.startsWith('file://')) {
      out.add(a);
    }
  }
  return out;
}

/// Single-instance Unix domain socket coordinator for Linux main windows.
class LinuxSingleInstance {
  LinuxSingleInstance._();

  static ServerSocket? _server;
  static String? _boundSocketPath;
  static final StreamController<List<String>> _incomingArgs =
      StreamController<List<String>>.broadcast();

  /// Stream of CLI argument lists forwarded by secondary launches.
  static Stream<List<String>> get forwardedArgs => _incomingArgs.stream;

  /// Attempts to connect to an already-running main window instance and forward
  /// [args]. Returns `true` if another instance received the message.
  static Future<bool> tryForwardToRunningInstance(List<String> args) async {
    if (!Platform.isLinux) return false;
    final paths = NovaDropPaths.resolve();
    final sockPath = paths.uiSingleInstanceSocketPath;
    if (!File(sockPath).existsSync() &&
        FileSystemEntity.typeSync(sockPath) == FileSystemEntityType.notFound) {
      return false;
    }
    try {
      final socket = await Socket.connect(
        InternetAddress(sockPath, type: InternetAddressType.unix),
        0,
        timeout: const Duration(milliseconds: 500),
      );
      socket.writeln(jsonEncode(<String, Object?>{'args': args}));
      await socket.flush();
      await socket.close();
      return true;
    } catch (_) {
      // Stale socket from a previous crash; clean up so we can bind cleanly.
      try {
        File(sockPath).deleteSync();
      } catch (_) {}
      return false;
    }
  }

  /// Starts listening on the per-user Unix socket for future secondary launches.
  static Future<void> startServer() async {
    if (!Platform.isLinux || _server != null) return;
    final paths = NovaDropPaths.resolve();
    await paths.ensureRuntimeDir();
    final sockPath = paths.uiSingleInstanceSocketPath;
    try {
      if (FileSystemEntity.typeSync(sockPath) !=
          FileSystemEntityType.notFound) {
        File(sockPath).deleteSync();
      }
      final server = await ServerSocket.bind(
        InternetAddress(sockPath, type: InternetAddressType.unix),
        0,
      );
      _server = server;
      _boundSocketPath = sockPath;
      server.listen((Socket client) {
        unawaited(_handleClient(client));
      });
    } catch (_) {
      // Non-fatal: app still runs normally even if socket binding fails.
    }
  }

  static Future<void> _handleClient(Socket client) async {
    try {
      final raw = await utf8.decoder
          .bind(client)
          .join()
          .timeout(const Duration(seconds: 2));
      final line = raw.trim();
      if (line.isNotEmpty) {
        final decoded = jsonDecode(line);
        if (decoded is Map<String, dynamic> && decoded['args'] is List) {
          final args = (decoded['args'] as List<dynamic>)
              .map((e) => e.toString())
              .toList(growable: false);
          _incomingArgs.add(args);
          return;
        }
      }
      _incomingArgs.add(const <String>[]);
    } catch (_) {
      _incomingArgs.add(const <String>[]);
    } finally {
      try {
        await client.close();
      } catch (_) {}
    }
  }

  static Future<void> dispose() async {
    final s = _server;
    _server = null;
    if (s != null) {
      try {
        await s.close();
      } catch (_) {}
    }
    final p = _boundSocketPath;
    _boundSocketPath = null;
    if (p != null) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
  }
}
