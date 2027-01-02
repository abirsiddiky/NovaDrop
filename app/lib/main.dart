/// NovaDrop Flutter Windows desktop application entry point.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'core/daemon_service.dart';
import 'core/demo_data.dart';
import 'core/platform_linux.dart';
import 'core/theme.dart';
import 'core/timeline_trace.dart';
import 'features/downloads/downloads_provider.dart';
import 'features/downloads/main_window.dart';
import 'features/language/language_picker_dialog.dart';
import 'features/progress/progress_window_app.dart';
import 'l10n/app_localizations.dart';

class _DemoDaemonService extends DaemonService {
  _DemoDaemonService() {
    state = const DaemonState(status: DaemonStatus.connected);
  }

  @override
  Future<void> initialize() async {}
}

class _DemoDownloadsNotifier extends DownloadsNotifier {
  _DemoDownloadsNotifier(super.ref) {
    state = buildDemoDownloadsState();
  }
}

String? _extractOptionArg(List<String> args, String flag) {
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

Future<void> main(List<String> args) async {
  // Parse CLI arguments before anything else so --progress and
  // --progress-standby skip all main-window initialization.
  final launchArgs = ProgressLaunchArgs.parse(args);
  final isCaptureArg = args.contains('--capture');
  final traceProc = launchArgs.isProgressOrStandby
      ? 'progress_child'
      : (isCaptureArg ? 'capture_ui' : 'main_ui');
  TimelineTrace.log(traceProc, launchArgs.downloadId, 'main_entered', <String, Object?>{
    if (launchArgs.standbyMode) 'standby': true,
  });

  WidgetsFlutterBinding.ensureInitialized();

  // Detached progress window or pre-warmed standby process:
  // never touches tray, main window, single-instance forwarding, or daemon start.
  if (launchArgs.isProgressOrStandby) {
    TimelineTrace.log(traceProc, launchArgs.downloadId, 'args_parsed', <String, Object?>{
      'cascade': launchArgs.cascadeSlot,
      'auto': launchArgs.autoOpened,
      'standby': launchArgs.standbyMode,
    });
    await runProgressWindowApp(
      downloadId: launchArgs.downloadId,
      cascadeSlot: launchArgs.cascadeSlot,
      autoOpened: launchArgs.autoOpened,
      standbyMode: launchArgs.standbyMode,
      initialName: launchArgs.name,
      initialUrlHost: launchArgs.urlHost,
      initialSize: launchArgs.size,
      initialSaveFolder: launchArgs.saveFolder,
      initialTheme: launchArgs.theme,
      initialLang: launchArgs.lang,
    );
    return;
  }

  final startedForCapture = isCaptureArg;
  final initialVideoRequestId = _extractOptionArg(args, '--video');
  final startMinimized = args.contains('--minimized');
  final launchTargets = extractPositionalLaunchTargets(args);
  TimelineTrace.log(traceProc, '', 'args_parsed', <String, Object?>{
    'capture': startedForCapture,
    'minimized': startMinimized,
    if (launchTargets.isNotEmpty) 'targets': launchTargets.length,
  });

  // On Linux, enforce single main-window instance via Unix domain socket and
  // forward positional args (magnet:, .torrent, http(s)://) to the first
  // window. --capture, --video, and --progress stay independent processes.
  if (!kIsWeb &&
      Platform.isLinux &&
      !startedForCapture &&
      initialVideoRequestId == null) {
    final forwarded =
        await LinuxSingleInstance.tryForwardToRunningInstance(args);
    if (forwarded) {
      exit(0);
    }
    await LinuxSingleInstance.startServer();
  }

  final useCustomTitleBar =
      (!kIsWeb && Platform.isLinux) ? await loadUseCustomTitleBarPref() : true;

  final overrides = <Override>[
    if (kDemoMode) ...<Override>[
      daemonServiceProvider.overrideWith((_) => _DemoDaemonService()),
      downloadsProvider.overrideWith((ref) => _DemoDownloadsNotifier(ref)),
    ],
  ];

  // Start window_manager configuration in parallel with runApp so the first
  // frame renders without waiting serially on desktop window setup.
  if (isDesktopWindowManaged) {
    unawaited(() async {
      await windowManager.ensureInitialized();
      final wayland = isWaylandSession;
      final windowOptions = WindowOptions(
        size: const Size(1180, 720),
        minimumSize: const Size(900, 560),
        center: !wayland,
        title: 'NovaDrop',
        titleBarStyle:
            useCustomTitleBar ? TitleBarStyle.hidden : TitleBarStyle.normal,
      );
      await windowManager.waitUntilReadyToShow(windowOptions, () async {
        if (startMinimized &&
            !startedForCapture &&
            initialVideoRequestId == null &&
            launchTargets.isEmpty) {
          await windowManager.hide();
        } else {
          await windowManager.show();
          if (!wayland) {
            await windowManager.focus();
          }
          TimelineTrace.log(traceProc, '', 'window_shown');
        }
      });
    }());
  }

  TimelineTrace.log(traceProc, '', 'run_app_called');
  WidgetsBinding.instance.addPostFrameCallback((_) {
    TimelineTrace.log(traceProc, '', 'first_frame_rendered');
  });
  runApp(
    ProviderScope(
      overrides: overrides,
      child: NovaDropApp(
        startedForCapture: startedForCapture,
        initialVideoRequestId: initialVideoRequestId,
        initialLaunchTargets: launchTargets,
        initialUseCustomTitleBar: useCustomTitleBar,
      ),
    ),
  );
}

/// Root Material 3 application configured with dynamic theme and localization.
class NovaDropApp extends ConsumerWidget {
  const NovaDropApp({
    super.key,
    this.startedForCapture = false,
    this.initialVideoRequestId,
    this.initialLaunchTargets = const <String>[],
    this.initialUseCustomTitleBar = true,
  });

  final bool startedForCapture;
  final String? initialVideoRequestId;
  final List<String> initialLaunchTargets;
  final bool initialUseCustomTitleBar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themePref =
        ref.watch(downloadsProvider.select((s) => s.settings.theme));
    final langPref =
        ref.watch(downloadsProvider.select((s) => s.settings.language));

    final themeMode = switch (themePref) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };

    final localeCode = normalizeLanguageCode(langPref);

    return MaterialApp(
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
      debugShowCheckedModeBanner: false,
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
      home: MainWindow(
        startedForCapture: startedForCapture,
        initialVideoRequestId: initialVideoRequestId,
        initialLaunchTargets: initialLaunchTargets,
        initialUseCustomTitleBar: initialUseCustomTitleBar,
      ),
    );
  }
}
