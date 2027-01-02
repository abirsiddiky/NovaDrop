/// System tray integration and desktop window visibility/close controller.
library;

import 'dart:io';

import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';

import '../../core/platform_linux.dart';
import '../../l10n/app_localizations.dart';

/// Localized labels passed into the native Windows system tray menu.
class TrayLabels {
  const TrayLabels({
    required this.appTitle,
    required this.showApp,
    this.showProgressWindow = 'Show progress window',
    required this.pauseAll,
    required this.resumeAll,
    required this.speedLimit,
    required this.unlimited,
    required this.exit,
  });

  factory TrayLabels.fromL10n(AppLocalizations l10n) => TrayLabels(
        appTitle: l10n.appTitle,
        showApp: l10n.trayShowApp,
        showProgressWindow: l10n.actionShowProgressWindow,
        pauseAll: l10n.actionPauseAll,
        resumeAll: l10n.actionResumeAll,
        speedLimit: l10n.traySpeedLimit,
        unlimited: l10n.trayUnlimited,
        exit: l10n.actionExit,
      );

  final String appTitle;
  final String showApp;
  final String showProgressWindow;
  final String pauseAll;
  final String resumeAll;
  final String speedLimit;
  final String unlimited;
  final String exit;
}

/// Bridges `tray_manager` and `window_manager` for minimize-to-tray, global
/// speed-limit submenu, bring-to-front on browser capture, and clean exit.
class NovaTrayController with TrayListener, WindowListener {
  NovaTrayController({
    required this.onPauseAll,
    required this.onResumeAll,
    required this.onSetGlobalSpeedLimit,
    required this.onExitRequested,
    required this.shouldMinimizeToTray,
    this.onShowProgressWindow,
  });

  final Future<void> Function() onPauseAll;
  final Future<void> Function() onResumeAll;
  final Future<void> Function(int bytesPerSec) onSetGlobalSpeedLimit;
  final Future<void> Function() onExitRequested;
  final bool Function() shouldMinimizeToTray;
  final Future<void> Function()? onShowProgressWindow;

  bool _initialized = false;
  bool _isDarkTaskbar = true;
  bool _trayAvailable = true;

  /// True when a system tray host is available in this desktop session.
  bool get trayAvailable => _trayAvailable;

  /// Initializes the system tray icon, context menu, and window listeners.
  /// Returns whether a tray host is available (always true on Windows; checks
  /// D-Bus `StatusNotifierWatcher` on Linux).
  Future<bool> init(TrayLabels labels, {bool isDarkTaskbar = true}) async {
    if (_initialized || !isDesktopWindowManaged) return _trayAvailable;
    _initialized = true;
    _isDarkTaskbar = isDarkTaskbar;

    windowManager.addListener(this);

    if (Platform.isLinux) {
      _trayAvailable = await hasLinuxStatusNotifierWatcher();
    } else {
      _trayAvailable = true;
    }

    try {
      await windowManager.setPreventClose(true);
    } catch (_) {}

    if (_trayAvailable) {
      trayManager.addListener(this);
      try {
        await _applyTrayIcon();
        await trayManager.setToolTip(labels.appTitle);
        await updateLabels(labels);
      } catch (_) {
        // Tray initialization is best-effort in headless or restricted sessions.
        if (Platform.isLinux) {
          _trayAvailable = false;
        }
      }
    }
    return _trayAvailable;
  }

  /// Updates the tray icon live when the taskbar/system theme changes.
  Future<void> updateTaskbarTheme({required bool isDarkTaskbar}) async {
    if (!_initialized || !_trayAvailable || !isDesktopWindowManaged) return;
    if (_isDarkTaskbar == isDarkTaskbar) return;
    _isDarkTaskbar = isDarkTaskbar;
    try {
      await _applyTrayIcon();
    } catch (_) {}
  }

  Future<void> _applyTrayIcon() async {
    final ext = Platform.isWindows ? 'ico' : 'png';
    final asset = _isDarkTaskbar
        ? 'assets/tray/tray_dark.$ext'
        : 'assets/tray/tray_light.$ext';
    await trayManager.setIcon(asset);
  }

  /// Rebuilds the tray menu when the interface language changes.
  Future<void> updateLabels(TrayLabels labels) async {
    if (!_initialized || !_trayAvailable || !isDesktopWindowManaged) return;
    try {
      await trayManager.setToolTip(labels.appTitle);
      final menu = Menu(
        items: <MenuItem>[
          MenuItem(key: 'show', label: labels.showApp),
          MenuItem(key: 'show_progress', label: labels.showProgressWindow),
          MenuItem.separator(),
          MenuItem(key: 'pause_all', label: labels.pauseAll),
          MenuItem(key: 'resume_all', label: labels.resumeAll),
          MenuItem.submenu(
            key: 'speed_limit',
            label: labels.speedLimit,
            submenu: Menu(
              items: <MenuItem>[
                MenuItem(key: 'limit_0', label: labels.unlimited),
                MenuItem(key: 'limit_512', label: '512 KB/s'),
                MenuItem(key: 'limit_1024', label: '1 MB/s'),
                MenuItem(key: 'limit_5120', label: '5 MB/s'),
                MenuItem(key: 'limit_10240', label: '10 MB/s'),
              ],
            ),
          ),
          MenuItem.separator(),
          MenuItem(key: 'exit', label: labels.exit),
        ],
      );
      await trayManager.setContextMenu(menu);
    } catch (_) {}
  }

  /// Restores and focuses the main window (even when hidden in the tray).
  Future<void> bringToFront({bool alwaysOnTop = false}) async {
    if (!isDesktopWindowManaged) return;
    try {
      if (!isWaylandSession && await windowManager.isMinimized()) {
        await windowManager.restore();
      }
      await windowManager.show();
      if (alwaysOnTop && !isWaylandSession) {
        await windowManager.setAlwaysOnTop(true);
      }
      if (!isWaylandSession) {
        await windowManager.focus();
      }
    } catch (_) {}
  }

  /// Clears temporary always-on-top state after a capture dialog closes.
  Future<void> clearAlwaysOnTop() async {
    if (!isDesktopWindowManaged || isWaylandSession) return;
    try {
      await windowManager.setAlwaysOnTop(false);
    } catch (_) {}
  }

  @override
  void onTrayIconMouseDown() {
    bringToFront();
  }

  @override
  void onTrayIconRightMouseDown() {
    trayManager.popUpContextMenu();
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    switch (menuItem.key) {
      case 'show':
        bringToFront();
      case 'show_progress':
        onShowProgressWindow?.call();
      case 'pause_all':
        onPauseAll();
      case 'resume_all':
        onResumeAll();
      case 'limit_0':
        onSetGlobalSpeedLimit(0);
      case 'limit_512':
        onSetGlobalSpeedLimit(512 * 1024);
      case 'limit_1024':
        onSetGlobalSpeedLimit(1024 * 1024);
      case 'limit_5120':
        onSetGlobalSpeedLimit(5120 * 1024);
      case 'limit_10240':
        onSetGlobalSpeedLimit(10240 * 1024);
      case 'exit':
        onExitRequested();
    }
  }

  @override
  void onWindowClose() async {
    if (shouldMinimizeToTray() && _trayAvailable) {
      await windowManager.hide();
    } else {
      await onExitRequested();
    }
  }

  Future<void> dispose() async {
    if (!_initialized) return;
    if (_trayAvailable) {
      trayManager.removeListener(this);
      try {
        await trayManager.destroy();
      } catch (_) {}
    }
    windowManager.removeListener(this);
  }
}
