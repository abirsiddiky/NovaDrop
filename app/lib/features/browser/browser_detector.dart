/// Windows browser detection via App Paths registry and common install folders,
/// store URL constants, extension path resolution, and launch helpers.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/platform_linux.dart';

/// Future extension store URLs per browser. Empty until published; when
/// non-empty, the setup UI opens the store listing directly ("Add to browser").
const Map<String, String> kBrowserStoreUrls = <String, String>{
  'chrome': '',
  'edge': '',
  'brave': '',
  'firefox': '',
  'opera': '',
  'vivaldi': '',
};

/// Controlled tiny test download URL for the "Test" button on connected
/// browsers. Empty disables the Test button gracefully.
const String kBrowserTestDownloadUrl = '';

/// SharedPreferences keys for browser setup dialog & main-window nudge state.
abstract final class BrowserSetupPrefs {
  static const String remindUntilMs = 'novadrop.browser_setup_remind_until';
  static const String dontShowAgain = 'novadrop.browser_setup_dont_show';
  static const String nudgeDismissedUntilMs =
      'novadrop.browser_nudge_dismissed_until';
}

/// One locally installed desktop browser supported by NovaDrop's extension.
class DetectedBrowser {
  const DetectedBrowser({
    required this.id,
    required this.displayName,
    required this.exePath,
    required this.extensionsPageUrl,
    required this.icon,
    this.isFirefox = false,
    this.storeUrlOverride,
    this.sandboxKind,
    this.launchArgs = const <String>[],
  });

  final String id; // chrome | chromium | edge | brave | firefox | opera | vivaldi
  final String displayName;
  final String exePath;
  final String extensionsPageUrl;
  final IconData icon;
  final bool isFirefox;
  final String? storeUrlOverride;
  final String? sandboxKind; // null | 'Snap' | 'Flatpak'
  final List<String> launchArgs;

  bool get isSandboxed => sandboxKind != null && sandboxKind!.isNotEmpty;

  /// Store page URL for this browser (empty while not yet published).
  String get storeUrl =>
      (storeUrlOverride ?? kBrowserStoreUrls[id] ?? '').trim();

  bool get hasStoreUrl => storeUrl.isNotEmpty;
}

class _BrowserSpec {
  const _BrowserSpec({
    required this.id,
    required this.displayName,
    required this.exeName,
    required this.extensionsPageUrl,
    required this.icon,
    this.isFirefox = false,
    this.fallbackRelPaths = const <String>[],
  });

  final String id;
  final String displayName;
  final String exeName;
  final String extensionsPageUrl;
  final IconData icon;
  final bool isFirefox;
  final List<String> fallbackRelPaths;
}

const List<_BrowserSpec> _kBrowserSpecs = <_BrowserSpec>[
  _BrowserSpec(
    id: 'chrome',
    displayName: 'Google Chrome',
    exeName: 'chrome.exe',
    extensionsPageUrl: 'chrome://extensions',
    icon: Symbols.public_rounded,
    fallbackRelPaths: <String>[
      r'Google\Chrome\Application\chrome.exe',
    ],
  ),
  _BrowserSpec(
    id: 'edge',
    displayName: 'Microsoft Edge',
    exeName: 'msedge.exe',
    extensionsPageUrl: 'edge://extensions',
    icon: Symbols.language_rounded,
    fallbackRelPaths: <String>[
      r'Microsoft\Edge\Application\msedge.exe',
    ],
  ),
  _BrowserSpec(
    id: 'brave',
    displayName: 'Brave',
    exeName: 'brave.exe',
    extensionsPageUrl: 'brave://extensions',
    icon: Symbols.shield_rounded,
    fallbackRelPaths: <String>[
      r'BraveSoftware\Brave-Browser\Application\brave.exe',
    ],
  ),
  _BrowserSpec(
    id: 'firefox',
    displayName: 'Mozilla Firefox',
    exeName: 'firefox.exe',
    extensionsPageUrl: 'about:debugging#/runtime/this-firefox',
    icon: Symbols.explore_rounded,
    isFirefox: true,
    fallbackRelPaths: <String>[
      r'Mozilla Firefox\firefox.exe',
    ],
  ),
  _BrowserSpec(
    id: 'opera',
    displayName: 'Opera',
    exeName: 'opera.exe',
    extensionsPageUrl: 'opera://extensions',
    icon: Symbols.travel_explore_rounded,
    fallbackRelPaths: <String>[
      r'Programs\Opera\opera.exe',
      r'Opera\opera.exe',
    ],
  ),
  _BrowserSpec(
    id: 'vivaldi',
    displayName: 'Vivaldi',
    exeName: 'vivaldi.exe',
    extensionsPageUrl: 'vivaldi://extensions',
    icon: Symbols.web_rounded,
    fallbackRelPaths: <String>[
      r'Vivaldi\Application\vivaldi.exe',
    ],
  ),
];

class _LinuxBrowserSpec {
  const _LinuxBrowserSpec({
    required this.id,
    required this.displayName,
    required this.binaries,
    required this.desktopFiles,
    required this.extensionsPageUrl,
    required this.icon,
    this.isFirefox = false,
    this.snapBinary,
    this.flatpakAppId,
  });

  final String id;
  final String displayName;
  final List<String> binaries;
  final List<String> desktopFiles;
  final String extensionsPageUrl;
  final IconData icon;
  final bool isFirefox;
  final String? snapBinary;
  final String? flatpakAppId;
}

const List<_LinuxBrowserSpec> _kLinuxBrowserSpecs = <_LinuxBrowserSpec>[
  _LinuxBrowserSpec(
    id: 'chrome',
    displayName: 'Google Chrome',
    binaries: <String>['google-chrome', 'google-chrome-stable'],
    desktopFiles: <String>['google-chrome.desktop'],
    extensionsPageUrl: 'chrome://extensions',
    icon: Symbols.public_rounded,
    flatpakAppId: 'com.google.Chrome',
  ),
  _LinuxBrowserSpec(
    id: 'chromium',
    displayName: 'Chromium',
    binaries: <String>['chromium', 'chromium-browser'],
    desktopFiles: <String>['chromium.desktop', 'chromium-browser.desktop'],
    extensionsPageUrl: 'chrome://extensions',
    icon: Symbols.public_rounded,
    snapBinary: '/snap/bin/chromium',
    flatpakAppId: 'org.chromium.Chromium',
  ),
  _LinuxBrowserSpec(
    id: 'brave',
    displayName: 'Brave',
    binaries: <String>['brave-browser', 'brave'],
    desktopFiles: <String>['brave-browser.desktop'],
    extensionsPageUrl: 'brave://extensions',
    icon: Symbols.shield_rounded,
    snapBinary: '/snap/bin/brave',
    flatpakAppId: 'com.brave.Browser',
  ),
  _LinuxBrowserSpec(
    id: 'edge',
    displayName: 'Microsoft Edge',
    binaries: <String>['microsoft-edge', 'microsoft-edge-stable'],
    desktopFiles: <String>['microsoft-edge.desktop'],
    extensionsPageUrl: 'edge://extensions',
    icon: Symbols.language_rounded,
    flatpakAppId: 'com.microsoft.Edge',
  ),
  _LinuxBrowserSpec(
    id: 'vivaldi',
    displayName: 'Vivaldi',
    binaries: <String>['vivaldi', 'vivaldi-stable'],
    desktopFiles: <String>['vivaldi-stable.desktop', 'vivaldi.desktop'],
    extensionsPageUrl: 'vivaldi://extensions',
    icon: Symbols.web_rounded,
    snapBinary: '/snap/bin/vivaldi',
    flatpakAppId: 'com.vivaldi.Vivaldi',
  ),
  _LinuxBrowserSpec(
    id: 'firefox',
    displayName: 'Mozilla Firefox',
    binaries: <String>['firefox-esr', 'firefox'],
    desktopFiles: <String>['firefox-esr.desktop', 'firefox.desktop'],
    extensionsPageUrl: 'about:debugging#/runtime/this-firefox',
    icon: Symbols.explore_rounded,
    isFirefox: true,
    snapBinary: '/snap/bin/firefox',
    flatpakAppId: 'org.mozilla.firefox',
  ),
];

/// Detects installed desktop browsers on Windows or Linux.
Future<List<DetectedBrowser>> detectInstalledBrowsers() async {
  if (isFlutterTest) return const <DetectedBrowser>[];
  if (Platform.isLinux) {
    return _detectLinuxBrowsers();
  }
  if (!Platform.isWindows) return const <DetectedBrowser>[];

  final env = Platform.environment;
  final roots = <String>[
    if ((env['ProgramFiles'] ?? '').isNotEmpty) env['ProgramFiles']!,
    if ((env['ProgramFiles(x86)'] ?? '').isNotEmpty) env['ProgramFiles(x86)']!,
    if ((env['LOCALAPPDATA'] ?? '').isNotEmpty) env['LOCALAPPDATA']!,
  ];

  final detected = <DetectedBrowser>[];
  for (final spec in _kBrowserSpecs) {
    final exe = await _findBrowserExe(spec, roots);
    if (exe != null && exe.isNotEmpty) {
      detected.add(
        DetectedBrowser(
          id: spec.id,
          displayName: spec.displayName,
          exePath: exe,
          extensionsPageUrl: spec.extensionsPageUrl,
          icon: spec.icon,
          isFirefox: spec.isFirefox,
        ),
      );
    }
  }
  return detected;
}

Future<String?> _findBrowserExe(_BrowserSpec spec, List<String> roots) async {
  final regKeys = <String>[
    r'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\' + spec.exeName,
    r'HKCU\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\' + spec.exeName,
  ];
  for (final key in regKeys) {
    final path = await _queryRegistryDefault(key);
    if (path != null && File(path).existsSync()) {
      return path;
    }
  }

  for (final root in roots) {
    for (final rel in spec.fallbackRelPaths) {
      final candidate = '$root${Platform.pathSeparator}$rel';
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
  }
  return null;
}

Future<String?> _queryRegistryDefault(String keyPath) async {
  try {
    final res = await Process.run(
      'reg',
      <String>['query', keyPath, '/ve'],
      runInShell: false,
    );
    if (res.exitCode != 0) return null;
    final lines = res.stdout.toString().split(RegExp(r'\r?\n'));
    for (final line in lines) {
      final match = RegExp(r'REG_(?:EXPAND_)?SZ\s+(.+)$').firstMatch(line);
      if (match != null) {
        var value = match.group(1)!.trim();
        if (value.startsWith('"') && value.endsWith('"') && value.length >= 2) {
          value = value.substring(1, value.length - 1).trim();
        }
        if (value.isNotEmpty) return value;
      }
    }
  } catch (_) {}
  return null;
}

/// Resolves the absolute path of the bundled `extension` folder installed next
/// to the app executable (with a development-repo fallback).
String resolveExtensionDirectory() {
  final sep = Platform.pathSeparator;
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  final candidates = <String>[
    '$exeDir${sep}extension',
    '${Directory.current.path}${sep}extension',
    '${Directory.current.parent.path}${sep}extension',
  ];
  for (final dir in candidates) {
    final d = Directory(dir);
    if (d.existsSync() && File('${d.path}${sep}manifest.json').existsSync()) {
      return d.absolute.path;
    }
  }
  return Directory(candidates.first).absolute.path;
}

/// Launches [url] directly in [browser.exePath] (never via xdg-open so
/// `chrome://` / `about:` URLs work on Linux).
Future<bool> launchBrowserUrl(DetectedBrowser browser, String url) async {
  try {
    await Process.start(
      browser.exePath,
      <String>[...browser.launchArgs, url],
      mode: ProcessStartMode.detached,
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Opens [dirPath] in Windows Explorer or Linux file manager (`xdg-open`).
Future<bool> openFolderInExplorer(String dirPath) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', <String>[dirPath]);
      return true;
    }
    if (Platform.isLinux) {
      return await openLinuxPath(dirPath);
    }
    return false;
  } catch (_) {
    return false;
  }
}

Future<List<DetectedBrowser>> _detectLinuxBrowsers() async {
  final home = (Platform.environment['HOME'] ?? '').trim();
  final desktopDirs = <String>[
    if (home.isNotEmpty) '$home/.local/share/applications',
    '/usr/share/applications',
    '/usr/local/share/applications',
  ];

  final installedFlatpaks = await _listInstalledFlatpakApps();
  final detected = <DetectedBrowser>[];

  for (final spec in _kLinuxBrowserSpecs) {
    String? foundPath;
    String? sandboxKind;
    var launchArgs = const <String>[];

    // 1. Check PATH via `which` (skip snap shims for native first).
    for (final bin in spec.binaries) {
      final p = await _whichLinux(bin);
      if (p != null && p.isNotEmpty) {
        foundPath = p;
        if (p.startsWith('/snap/')) {
          sandboxKind = 'Snap';
        }
        break;
      }
    }

    // 2. Fallback to `.desktop` Exec= entry in standard application directories.
    if (foundPath == null) {
      for (final dir in desktopDirs) {
        for (final fileName in spec.desktopFiles) {
          final exe = _parseDesktopExec('$dir/$fileName');
          if (exe != null && exe.isNotEmpty) {
            if (exe.startsWith('/')) {
              if (File(exe).existsSync()) {
                foundPath = exe;
                if (exe.startsWith('/snap/')) sandboxKind = 'Snap';
                break;
              }
            } else {
              final resolved = await _whichLinux(exe);
              if (resolved != null && resolved.isNotEmpty) {
                foundPath = resolved;
                if (resolved.startsWith('/snap/')) sandboxKind = 'Snap';
                break;
              }
            }
          }
        }
        if (foundPath != null) break;
      }
    }

    // 3. Explicit Snap check.
    if (foundPath == null &&
        spec.snapBinary != null &&
        File(spec.snapBinary!).existsSync()) {
      foundPath = spec.snapBinary!;
      sandboxKind = 'Snap';
    }

    // 4. Flatpak check.
    if (foundPath == null &&
        spec.flatpakAppId != null &&
        installedFlatpaks.contains(spec.flatpakAppId)) {
      final fp = await _whichLinux('flatpak');
      if (fp != null) {
        foundPath = fp;
        launchArgs = <String>['run', spec.flatpakAppId!];
        sandboxKind = 'Flatpak';
      }
    }

    if (foundPath != null) {
      detected.add(
        DetectedBrowser(
          id: spec.id,
          displayName: spec.displayName,
          exePath: foundPath,
          extensionsPageUrl: spec.extensionsPageUrl,
          icon: spec.icon,
          isFirefox: spec.isFirefox,
          sandboxKind: sandboxKind,
          launchArgs: launchArgs,
        ),
      );
    }
  }
  return detected;
}

Future<String?> _whichLinux(String binary) async {
  try {
    final res = await Process.run('which', <String>[binary])
        .timeout(const Duration(seconds: 2));
    if (res.exitCode == 0) {
      final p = res.stdout.toString().trim().split('\n').first.trim();
      if (p.isNotEmpty && File(p).existsSync()) return p;
    }
  } catch (_) {}
  return null;
}

String? _parseDesktopExec(String path) {
  final f = File(path);
  if (!f.existsSync()) return null;
  try {
    for (final raw in f.readAsLinesSync()) {
      final line = raw.trim();
      if (!line.startsWith('Exec=')) continue;
      var val = line.substring('Exec='.length).trim();
      if (val.isEmpty) continue;
      if (val.startsWith('"')) {
        final end = val.indexOf('"', 1);
        if (end > 1) return val.substring(1, end);
      }
      final first = val.split(RegExp(r'\s+')).first.trim();
      if (first.isNotEmpty) return first;
    }
  } catch (_) {}
  return null;
}

Future<Set<String>> _listInstalledFlatpakApps() async {
  final fp = await _whichLinux('flatpak');
  if (fp == null) return const <String>{};
  try {
    final res = await Process.run(
      fp,
      const <String>['list', '--app', '--columns=application'],
    ).timeout(const Duration(seconds: 3));
    if (res.exitCode != 0) return const <String>{};
    return res.stdout
        .toString()
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toSet();
  } catch (_) {
    return const <String>{};
  }
}
