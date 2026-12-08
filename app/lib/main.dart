/// NovaDrop Flutter Windows desktop application entry point.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:window_manager/window_manager.dart';

import 'core/daemon_service.dart';
import 'core/demo_data.dart';
import 'core/theme.dart';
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
  WidgetsFlutterBinding.ensureInitialized();

  // Detached progress window mode (`novadrop_ui.exe --progress <downloadId>`):
  // never touches tray, main window, single-instance forwarding, or daemon start.
  final progressDownloadId = _extractOptionArg(args, '--progress');
  if (progressDownloadId != null && progressDownloadId.isNotEmpty) {
    final cascadeRaw = _extractOptionArg(args, '--cascade');
    final cascadeSlot = int.tryParse(cascadeRaw ?? '') ?? 0;
    final autoOpened = args.contains('--auto');
    await runProgressWindowApp(
      downloadId: progressDownloadId,
      cascadeSlot: cascadeSlot < 0 ? 0 : cascadeSlot,
      autoOpened: autoOpened,
    );
    return;
  }

  final startedForCapture = args.contains('--capture');
  final initialVideoRequestId = _extractOptionArg(args, '--video');
  final startMinimized = args.contains('--minimized');

  if (!kIsWeb && Platform.isWindows) {
    await windowManager.ensureInitialized();
    const windowOptions = WindowOptions(
      size: Size(1180, 720),
      minimumSize: Size(900, 560),
      center: true,
      title: 'NovaDrop',
      titleBarStyle: TitleBarStyle.hidden,
    );
    await windowManager.waitUntilReadyToShow(windowOptions, () async {
      if (startMinimized && !startedForCapture && initialVideoRequestId == null) {
        await windowManager.hide();
      } else {
        await windowManager.show();
        await windowManager.focus();
      }
    });
  }

  final overrides = <Override>[
    if (kDemoMode) ...<Override>[
      daemonServiceProvider.overrideWith((_) => _DemoDaemonService()),
      downloadsProvider.overrideWith((ref) => _DemoDownloadsNotifier(ref)),
    ],
  ];

  runApp(
    ProviderScope(
      overrides: overrides,
      child: NovaDropApp(
        startedForCapture: startedForCapture,
        initialVideoRequestId: initialVideoRequestId,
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
  });

  final bool startedForCapture;
  final String? initialVideoRequestId;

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
      ),
    );
  }
}
