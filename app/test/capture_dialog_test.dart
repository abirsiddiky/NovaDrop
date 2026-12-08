/// Widget tests for CaptureConfirmDialog live `capture_update` enrichment,
/// per-field dirty flags, probing spinner, and 15 s timeout warning chip.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novadrop_ui/core/daemon_service.dart';
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/features/capture_dialog/capture_dialog.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

class _NoopDaemonService extends DaemonService {
  @override
  Future<void> initialize() async {}
}

class _SeededNotifier extends DownloadsNotifier {
  _SeededNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }
}

Widget _wrapDialog(Widget dialog) {
  return ProviderScope(
    overrides: <Override>[
      daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
      downloadsProvider.overrideWith(
        (ref) => _SeededNotifier(
          ref,
          const DownloadsState(
            settings: AppSettings(downloadsRoot: r'C:\Downloads'),
          ),
        ),
      ),
    ],
    child: MaterialApp(
      theme: buildNovaTheme(Brightness.light),
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: Center(child: dialog)),
    ),
  );
}

void main() {
  testWidgets(
    'CaptureConfirmDialog derives URL name immediately, shows probing spinner, and applies capture_update',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final updates = StreamController<CaptureUpdate>.broadcast();
      addTearDown(updates.close);

      await tester.pumpWidget(
        _wrapDialog(
          CaptureConfirmDialog(
            request: const CaptureRequest(
              captureId: 'cap-1',
              url: 'https://pub.linuxmint.io/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso',
              fileName: '',
              size: -1,
            ),
            captureUpdates: updates.stream,
          ),
        ),
      );
      await tester.pump();

      // Never falls back to download.bin — derives real ISO name & Compressed immediately.
      expect(find.text('download.bin'), findsNothing);
      expect(find.text('linuxmint-22.3-cinnamon-64bit.iso'), findsOneWidget);
      expect(find.text('Reading file info...'), findsOneWidget);

      // Start Download remains enabled while probing.
      final startBtn = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start Download'),
      );
      expect(startBtn.onPressed, isNotNull);

      // Deliver capture_update with probed size and redirected filename.
      updates.add(
        const CaptureUpdate(
          captureId: 'cap-1',
          finalUrl: 'https://mirror.example.org/linuxmint-22.3-cinnamon-64bit.iso',
          fileName: 'linuxmint-22.3-cinnamon-64bit.iso',
          totalSize: 2950000000,
          acceptRanges: true,
          category: 'Compressed',
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reading file info...'), findsNothing);
      expect(find.text('Could not read file info'), findsNothing);
      expect(find.textContaining('2.75 GiB'), findsOneWidget);
    },
  );

  testWidgets(
    'CaptureConfirmDialog preserves user-edited fileName while updating untouched fields',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final updates = StreamController<CaptureUpdate>.broadcast();
      addTearDown(updates.close);

      await tester.pumpWidget(
        _wrapDialog(
          CaptureConfirmDialog(
            request: const CaptureRequest(
              captureId: 'cap-2',
              url: 'http://127.0.0.1:9999/download?id=1',
              fileName: '',
              size: -1,
            ),
            captureUpdates: updates.stream,
          ),
        ),
      );
      await tester.pump();

      // User edits the filename before capture_update arrives.
      final nameField = find.byType(TextField).first;
      await tester.enterText(nameField, 'my-custom-name.pdf');
      await tester.pump();

      updates.add(
        const CaptureUpdate(
          captureId: 'cap-2',
          finalUrl: 'http://127.0.0.1:9999/download?id=1',
          fileName: 'server-name.pdf',
          totalSize: 5 * 1024 * 1024,
          acceptRanges: true,
          category: 'Documents',
        ),
      );
      await tester.pumpAndSettle();

      // User-edited filename stays untouched; untouched category & size update!
      expect(find.text('my-custom-name.pdf'), findsOneWidget);
      expect(find.text('server-name.pdf'), findsNothing);
      expect(find.text('5.00 MiB'), findsOneWidget);
      expect(
        find.text('C:\\Downloads${Platform.pathSeparator}Documents'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'CaptureConfirmDialog shows warning chip after probe timeout while keeping best name',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final updates = StreamController<CaptureUpdate>.broadcast();
      addTearDown(updates.close);

      await tester.pumpWidget(
        _wrapDialog(
          CaptureConfirmDialog(
            request: const CaptureRequest(
              captureId: 'cap-3',
              url: 'https://cdn.example.org/file.zip?token=abc',
              fileName: '',
              size: -1,
            ),
            captureUpdates: updates.stream,
            probeTimeout: const Duration(milliseconds: 200),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Reading file info...'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.text('Reading file info...'), findsNothing);
      expect(find.text('Could not read file info'), findsOneWidget);
      expect(find.text('file.zip'), findsOneWidget);
    },
  );

  const eventsFile = String.fromEnvironment('CAPTURE_EVENTS_FILE');
  const proofDir = String.fromEnvironment('CAPTURE_PROOF_DIR');
  if (eventsFile.isNotEmpty && proofDir.isNotEmpty) {
    testWidgets('render live capture proof screenshots', (tester) async {
      tester.view.physicalSize = const Size(700, 560);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> loadFont(String family, List<String> paths) async {
        final loader = FontLoader(family);
        for (final p in paths) {
          final f = File(p);
          if (f.existsSync()) {
            loader.addFont(
              Future<ByteData>.value(ByteData.sublistView(f.readAsBytesSync())),
            );
          }
        }
        await loader.load();
      }

      await loadFont('Inter', <String>[
        'assets/fonts/Inter-Regular.ttf',
        'assets/fonts/Inter-Medium.ttf',
        'assets/fonts/Inter-SemiBold.ttf',
      ]);
      try {
        final sym = await rootBundle.load(
          'packages/material_symbols_icons/lib/fonts/MaterialSymbolsRounded.ttf',
        );
        await (FontLoader(
          'packages/material_symbols_icons/MaterialSymbolsRounded',
        )..addFont(Future<ByteData>.value(sym)))
            .load();
        await (FontLoader('MaterialSymbolsRounded')
              ..addFont(Future<ByteData>.value(sym)))
            .load();
      } catch (_) {}

      final rawList =
          jsonDecode(File(eventsFile).readAsStringSync()) as List<dynamic>;
      Directory(proofDir).createSync(recursive: true);

      for (final raw in rawList) {
        final entry = raw as Map<String, dynamic>;
        final id = entry['id'] as String;
        final req = CaptureRequest.fromJson(
          entry['request'] as Map<String, dynamic>,
        );
        final upd = CaptureUpdate.fromJson(
          entry['update'] as Map<String, dynamic>,
        );

        final key = GlobalKey();
        final updates = StreamController<CaptureUpdate>.broadcast();

        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: _wrapDialog(
              CaptureConfirmDialog(
                request: req,
                captureUpdates: updates.stream,
              ),
            ),
          ),
        );
        await tester.pump();
        updates.add(upd);
        await tester.pumpAndSettle();

        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.5));
        final byteData = await tester.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.png),
        );
        image!.dispose();
        await updates.close();

        final outFile = File('$proofDir${Platform.pathSeparator}$id.png');
        outFile.writeAsBytesSync(byteData!.buffer.asUint8List());
      }
    });
  }
}
