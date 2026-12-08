/// Visual regression & screenshot capture suite rendering every NovaDrop
/// desktop screen and dialog in both Light and Dark themes using the bundled
/// Inter, NotoSansBengali, and MaterialSymbolsRounded fonts.
///
/// Run with:
///   flutter test --dart-define=CAPTURE_SCREENSHOTS=true test/screenshot_capture_test.dart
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
import 'package:novadrop_ui/features/add_url/add_url_dialog.dart';
import 'package:novadrop_ui/features/capture_dialog/capture_dialog.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/downloads/main_window.dart';
import 'package:novadrop_ui/features/options/options_dialog.dart';
import 'package:novadrop_ui/features/progress/progress_dialog.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

const bool _kWriteScreenshots = bool.fromEnvironment('CAPTURE_SCREENSHOTS');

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

Future<void> _loadRealFonts() async {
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

  // Load Inter & NotoSansBengali directly from app/assets/fonts
  await loadFontFiles('Inter', <String>[
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
  ]);
  await loadFontFiles('NotoSansBengali', <String>[
    'assets/fonts/NotoSansBengali-Regular.ttf',
    'assets/fonts/NotoSansBengali-Medium.ttf',
  ]);

  // Load Material Symbols Rounded from package assets bundle
  try {
    final symBytes = await rootBundle.load(
      'packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf',
    );
    final loaderPkg =
        FontLoader('packages/material_symbols_icons/MaterialSymbolsRounded')
          ..addFont(Future<ByteData>.value(symBytes));
    await loaderPkg.load();

    final loaderRaw = FontLoader('MaterialSymbolsRounded')
      ..addFont(Future<ByteData>.value(symBytes));
    await loaderRaw.load();
  } catch (_) {}
}

Future<void> _captureBoundary(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  if (!_kWriteScreenshots) return;
  final outDir = Directory('../docs/screenshots');
  if (!outDir.existsSync()) {
    outDir.createSync(recursive: true);
  }
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData != null) {
      final file = File('${outDir.path}/$fileName');
      await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
    }
  });
}

Future<void> _pumpAndCapture({
  required WidgetTester tester,
  required Brightness brightness,
  required DownloadsState state,
  required Widget child,
  required String fileName,
  Size surfaceSize = const Size(1180, 720),
}) async {
  await _loadRealFonts();
  tester.view.physicalSize = surfaceSize;
  tester.view.devicePixelRatio = 1.0;

  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    ProviderScope(
      overrides: <Override>[
        daemonServiceProvider.overrideWith((_) => _ConnectedDaemonService()),
        downloadsProvider.overrideWith((ref) => _SeededNotifier(ref, state)),
      ],
      child: MaterialApp(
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
          key: boundaryKey,
          child: child,
        ),
      ),
    ),
  );

  // Advance frames for image precache & TweenAnimationBuilder progress bars
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pump(const Duration(milliseconds: 250));

  await _captureBoundary(tester, boundaryKey, fileName);
}

Widget _dialogOverBackdrop(Widget dialog) {
  return Stack(
    children: <Widget>[
      const MainWindow(enableFirstRunPicker: false),
      Positioned.fill(
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.45),
          child: Center(child: dialog),
        ),
      ),
    ],
  );
}

void main() {
  final demoState = buildDemoDownloadsState(
    referenceNow: DateTime.utc(2026, 12, 7, 12, 0),
  );
  const emptyState = DownloadsState(
    queues: <QueueItem>[
      QueueItem(
        id: 'main',
        name: 'Main',
        maxConcurrent: 4,
        enabled: true,
        startTime: '',
        stopTime: '',
        daysMask: 127,
        onFinish: 'none',
      ),
    ],
  );

  for (final brightness in <Brightness>[Brightness.light, Brightness.dark]) {
    final suffix = brightness == Brightness.dark ? 'dark' : 'light';

    testWidgets('capture main window empty ($suffix)', (tester) async {
      await _pumpAndCapture(
        tester: tester,
        brightness: brightness,
        state: emptyState,
        child: const MainWindow(enableFirstRunPicker: false),
        fileName: 'main-empty-$suffix.png',
      );
      expect(find.text('No downloads yet'), findsOneWidget);
    });

    testWidgets('capture main window with 12 demo downloads ($suffix)',
        (tester) async {
      await _pumpAndCapture(
        tester: tester,
        brightness: brightness,
        state: demoState,
        child: const MainWindow(enableFirstRunPicker: false),
        fileName: 'main-demo-$suffix.png',
      );
      expect(find.text('ubuntu-24.04.2-desktop-amd64.iso'), findsOneWidget);
    });

    final optionTabs = <(int, String)>[
      (0, 'general'),
      (1, 'connection'),
      (2, 'filetypes'),
      (3, 'saveto'),
      (4, 'appearance'),
    ];
    for (final (tabIndex, tabName) in optionTabs) {
      testWidgets('capture Options $tabName tab ($suffix)', (tester) async {
        await _pumpAndCapture(
          tester: tester,
          brightness: brightness,
          state: demoState,
          child: _dialogOverBackdrop(OptionsDialog(initialTabIndex: tabIndex)),
          fileName: 'options-$tabName-$suffix.png',
        );
        expect(find.text('Options'), findsAtLeastNWidgets(1));
      });
    }

    testWidgets('capture Add URL dialog ($suffix)', (tester) async {
      await _pumpAndCapture(
        tester: tester,
        brightness: brightness,
        state: demoState,
        child: _dialogOverBackdrop(
          const AddUrlDialog(
            initialUrl:
                'https://releases.ubuntu.com/24.04.2/ubuntu-24.04.2-desktop-amd64.iso',
            initialProbeResult: ProbeResult(
              finalUrl:
                  'https://mirrors.kernel.org/ubuntu-releases/24.04.2/ubuntu-24.04.2-desktop-amd64.iso',
              fileName: 'ubuntu-24.04.2-desktop-amd64.iso',
              totalSize: 5890 * 1024 * 1024,
              acceptRanges: true,
              contentType: 'application/x-iso9660-image',
              category: 'Compressed',
            ),
            autoReadClipboard: false,
          ),
        ),
        fileName: 'dialog-add-url-$suffix.png',
      );
      expect(find.text('Resume supported: yes'), findsOneWidget);
    });

    testWidgets('capture Capture dialog ($suffix)', (tester) async {
      await _pumpAndCapture(
        tester: tester,
        brightness: brightness,
        state: demoState,
        child: _dialogOverBackdrop(
          const CaptureConfirmDialog(
            request: CaptureRequest(
              url:
                  'https://cdn.blender.org/release/Blender4.3/blender-4.3.2-windows-x64.msi',
              fileName: 'blender-4.3.2-windows-x64.msi',
              size: 348 * 1024 * 1024,
              source: 'browser',
            ),
          ),
        ),
        fileName: 'dialog-capture-$suffix.png',
      );
      expect(find.text('Download File Info'), findsOneWidget);
    });

    testWidgets('capture Progress dialog ($suffix)', (tester) async {
      await _pumpAndCapture(
        tester: tester,
        brightness: brightness,
        state: demoState,
        child: _dialogOverBackdrop(
          const DownloadProgressDialog(downloadId: 'demo-01'),
        ),
        fileName: 'dialog-progress-$suffix.png',
      );
      expect(find.text('Download Progress'), findsOneWidget);
    });
  }
}
