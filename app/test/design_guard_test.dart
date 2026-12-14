/// Design-guard pixel-exact screenshot capture suite.
///
/// Captures all 14 required UI states (ProgressWindow in connecting,
/// downloading, paused, error, complete; CaptureConfirmDialog; and MainWindow
/// in both Light and Dark themes) when invoked with:
///   flutter test --dart-define=DESIGN_GUARD_DIR=../docs/dev/design_guard/before test/design_guard_test.dart
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novadrop_ui/core/daemon_service.dart';
import 'package:novadrop_ui/core/demo_data.dart';
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/features/capture_dialog/capture_dialog.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/downloads/main_window.dart';
import 'package:novadrop_ui/features/progress/progress_window_app.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

const String _kOutDir = String.fromEnvironment('DESIGN_GUARD_DIR');

class _ConnectedDaemonService extends DaemonService {
  _ConnectedDaemonService() {
    state = const DaemonState(status: DaemonStatus.connected);
  }

  @override
  Future<void> initialize() async {}
}

class _SeededNotifier extends DownloadsNotifier {
  _SeededNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }
}

bool _fontsLoaded = false;

Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;

  Future<void> loadFontFiles(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future<ByteData>.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }

  await loadFontFiles('Inter', <String>[
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
  ]);
  await loadFontFiles('NotoSansBengali', <String>[
    'assets/fonts/NotoSansBengali-Regular.ttf',
    'assets/fonts/NotoSansBengali-Medium.ttf',
  ]);
  try {
    final symBytes = await rootBundle.load(
      'packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf',
    );
    for (final family in const <String>[
      'packages/material_symbols_icons/MaterialSymbolsRounded',
      'MaterialSymbolsRounded',
    ]) {
      final loader = FontLoader(family)
        ..addFont(Future<ByteData>.value(symBytes));
      await loader.load();
    }
  } catch (_) {}
}

Future<void> _saveBoundary(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  if (_kOutDir.isEmpty) return;
  final dir = Directory(_kOutDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData != null) {
      final out = File('${dir.path}${Platform.pathSeparator}$fileName');
      await out.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    }
  });
}

DownloadItem _progressItem({
  required String status,
  int totalSize = 5890 * 1024 * 1024,
  int downloaded = 3769 * 1024 * 1024,
  int speedBps = 41 * 1024 * 1024,
  int etaSeconds = 51,
  int activeConns = 8,
  String errorMessage = '',
  String finishedAt = '',
}) {
  return DownloadItem(
    id: 'guard-01',
    url: 'https://mirrors.kernel.org/ubuntu-releases/24.04.2/ubuntu-24.04.2-desktop-amd64.iso',
    finalUrl: 'https://mirrors.kernel.org/ubuntu-releases/24.04.2/ubuntu-24.04.2-desktop-amd64.iso',
    fileName: 'ubuntu-24.04.2-desktop-amd64.iso',
    filePath: r'C:\Downloads\NovaDrop\Compressed\ubuntu-24.04.2-desktop-amd64.iso',
    category: 'Compressed',
    totalSize: totalSize,
    downloaded: downloaded,
    status: status,
    speedBps: speedBps,
    etaSeconds: etaSeconds,
    createdAt: '2026-12-07T12:00:00Z',
    finishedAt: finishedAt,
    lastTryAt: '2026-12-07T12:00:10Z',
    description: 'Design guard snapshot',
    errorMessage: errorMessage,
    queueId: 'main',
    maxConns: 8,
    kind: 'http',
    activeConns: activeConns,
  );
}

List<SegmentInfo> _sampleSegments() {
  const segLen = 736 * 1024 * 1024;
  const pcts = <double>[1.0, 0.86, 1.0, 0.72, 0.64, 0.55, 0.48, 0.37];
  return List<SegmentInfo>.generate(pcts.length, (i) {
    final dl = (segLen * pcts[i]).round();
    return SegmentInfo(
      start: i * segLen,
      end: (i + 1) * segLen - 1,
      downloaded: dl,
      state: pcts[i] >= 1.0 ? 'done' : 'running',
    );
  });
}

Future<void> _renderProgressState({
  required WidgetTester tester,
  required Brightness brightness,
  required String fileName,
  required DownloadItem? item,
  List<SegmentInfo> segments = const <SegmentInfo>[],
  bool loading = false,
}) async {
  if (_kOutDir.isNotEmpty) {
    await _loadFonts();
  }
  tester.view.physicalSize = kProgressWindowSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildNovaTheme(Brightness.light),
      darkTheme: buildNovaTheme(Brightness.dark),
      themeMode:
          brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: RepaintBoundary(
        key: key,
        child: Builder(
          builder: (ctx) {
            final scheme = Theme.of(ctx).colorScheme;
            final isDark = Theme.of(ctx).brightness == Brightness.dark;
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: Padding(
                padding: const EdgeInsets.all(12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: NovaRadius.dialogBorder,
                    border: Border.all(color: scheme.outlineVariant),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.45 : 0.18,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: NovaRadius.dialogBorder,
                    child: Material(
                      color: scheme.surfaceContainerHigh,
                      child: ProgressWindowBody(
                        item: item,
                        segments: segments,
                        loading: loading,
                        startedAtFallback: DateTime.utc(2026, 12, 7, 12, 0),
                        finishedAtFallback: DateTime.utc(2026, 12, 7, 12, 2, 24),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await _saveBoundary(tester, key, fileName);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  if (_kOutDir.isEmpty) {
    test('design guard capture skipped unless DESIGN_GUARD_DIR is set', () {
      expect(_kOutDir, isEmpty);
    });
    return;
  }

  final demoState = buildDemoDownloadsState(
    referenceNow: DateTime.utc(2026, 12, 7, 12, 0),
  );

  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    final suffix = brightness == Brightness.dark ? 'dark' : 'light';

    testWidgets('guard progress connecting ($suffix)', (tester) async {
      await _renderProgressState(
        tester: tester,
        brightness: brightness,
        fileName: 'progress-connecting-$suffix.png',
        item: _progressItem(
          status: 'queued',
          totalSize: -1,
          downloaded: 0,
          speedBps: 0,
          etaSeconds: -1,
          activeConns: 0,
        ),
      );
    });

    testWidgets('guard progress downloading ($suffix)', (tester) async {
      await _renderProgressState(
        tester: tester,
        brightness: brightness,
        fileName: 'progress-downloading-$suffix.png',
        item: _progressItem(status: 'downloading'),
        segments: _sampleSegments(),
      );
    });

    testWidgets('guard progress paused ($suffix)', (tester) async {
      await _renderProgressState(
        tester: tester,
        brightness: brightness,
        fileName: 'progress-paused-$suffix.png',
        item: _progressItem(
          status: 'paused',
          speedBps: 0,
          etaSeconds: -1,
          activeConns: 0,
        ),
        segments: _sampleSegments(),
      );
    });

    testWidgets('guard progress error ($suffix)', (tester) async {
      await _renderProgressState(
        tester: tester,
        brightness: brightness,
        fileName: 'progress-error-$suffix.png',
        item: _progressItem(
          status: 'error',
          speedBps: 0,
          etaSeconds: -1,
          activeConns: 0,
          errorMessage: 'HTTP 503 Service Unavailable',
        ),
      );
    });

    testWidgets('guard progress complete ($suffix)', (tester) async {
      await _renderProgressState(
        tester: tester,
        brightness: brightness,
        fileName: 'progress-complete-$suffix.png',
        item: _progressItem(
          status: 'completed',
          downloaded: 5890 * 1024 * 1024,
          speedBps: 0,
          etaSeconds: 0,
          activeConns: 0,
          finishedAt: '2026-12-07T12:02:24Z',
        ),
      );
    });

    testWidgets('guard capture dialog ($suffix)', (tester) async {
      await _loadFonts();
      tester.view.physicalSize = const Size(1180, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => _ConnectedDaemonService()),
            downloadsProvider.overrideWith((ref) => _SeededNotifier(ref, demoState)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNovaTheme(Brightness.light),
            darkTheme: buildNovaTheme(Brightness.dark),
            themeMode: brightness == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: RepaintBoundary(
              key: key,
              child: const Scaffold(
                body: Center(
                  child: CaptureConfirmDialog(
                    request: CaptureRequest(
                      url:
                          'https://cdn.blender.org/release/Blender4.3/blender-4.3.2-windows-x64.msi',
                      fileName: 'blender-4.3.2-windows-x64.msi',
                      size: 348 * 1024 * 1024,
                      source: 'browser',
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await _saveBoundary(tester, key, 'capture-dialog-$suffix.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets('guard main window ($suffix)', (tester) async {
      await _loadFonts();
      tester.view.physicalSize = const Size(1180, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => _ConnectedDaemonService()),
            downloadsProvider.overrideWith((ref) => _SeededNotifier(ref, demoState)),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: buildNovaTheme(Brightness.light),
            darkTheme: buildNovaTheme(Brightness.dark),
            themeMode: brightness == Brightness.dark
                ? ThemeMode.dark
                : ThemeMode.light,
            locale: const Locale('en'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: RepaintBoundary(
              key: key,
              child: const MainWindow(enableFirstRunPicker: false),
            ),
          ),
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await _saveBoundary(tester, key, 'main-window-$suffix.png');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}
