/// Windows browser detection via App Paths registry and common install folders,
/// store URL constants, extension path resolution, and launch helpers.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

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
  });

  final String id; // chrome | edge | brave | firefox | opera | vivaldi
  final String displayName;
  final String exePath;
  final String extensionsPageUrl;
  final IconData icon;
  final bool isFirefox;
  final String? storeUrlOverride;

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

/// Detects installed browsers on Windows via HKLM/HKCU App Paths registry keys
/// and standard Program Files / LocalAppData installation folders.
Future<List<DetectedBrowser>> detectInstalledBrowsers() async {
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

/// Launches [url] directly in [browser.exePath].
Future<bool> launchBrowserUrl(DetectedBrowser browser, String url) async {
  try {
    await Process.start(
      browser.exePath,
      <String>[url],
      mode: ProcessStartMode.detached,
    );
    return true;
  } catch (_) {
    return false;
  }
}

/// Opens [dirPath] in Windows Explorer (or platform file manager).
Future<bool> openFolderInExplorer(String dirPath) async {
  try {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', <String>[dirPath]);
      return true;
    }
    return false;
  } catch (_) {
    return false;
  }
}
