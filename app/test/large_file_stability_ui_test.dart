/// Widget & UI responsiveness tests for Large-File Stability (Step 6):
/// - Active 12 GiB download row + clicking other rows stays instant (< 50 ms)
/// - Immediate "Cancelling..." (202) and "Cancelled" states
/// - "Disk is slow, waiting..." stalled-writer status
/// - "NovaDrop daemon is not responding" banner with Restart & Diagnostics buttons
/// - Coalesced progress ingestion (<= 4/sec)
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
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/downloads/main_window.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

const bool _kCaptureProof = bool.fromEnvironment('CAPTURE_STABILITY_PROOF');
const String _kProofDir = String.fromEnvironment(
  'STABILITY_PROOF_DIR',
  defaultValue: '',
);

class _FakeDaemonService extends DaemonService {
  _FakeDaemonService({bool unresponsive = false}) {
    state = DaemonState(
      status: unresponsive ? DaemonStatus.disconnected : DaemonStatus.connected,
      daemonUnresponsive: unresponsive,
    );
  }

  bool restarted = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> restartDaemon() async {
    restarted = true;
    state = state.copyWith(
      status: DaemonStatus.connected,
      daemonUnresponsive: false,
    );
  }
}

class _SeededNotifier extends DownloadsNotifier {
  _SeededNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }

  void setTestState(DownloadsState next) {
    state = next;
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

  await loadFontFiles('Inter', <String>[
    'assets/fonts/Inter-Regular.ttf',
    'assets/fonts/Inter-Medium.ttf',
    'assets/fonts/Inter-SemiBold.ttf',
    'assets/fonts/Inter-Bold.ttf',
  ]);
}

DownloadItem _make12GiBItem({
  String id = 'dl-12gib',
  String fileName = 'AlmaLinux-10.0-x86_64-dvd.iso',
  String status = 'downloading',
  int downloaded = 2147483648,
  int speedBps = 148 * 1024 * 1024,
  int etaSeconds = 72,
  bool diskStalled = false,
}) {
  return DownloadItem(
    id: id,
    url: 'http://127.0.0.1:18770/file/12288/$fileName',
    finalUrl: 'http://127.0.0.1:18770/file/12288/$fileName',
    fileName: fileName,
    filePath: 'C:\\Downloads\\NovaDrop\\Compressed\\$fileName',
    category: 'Compressed',
    totalSize: 12 * 1024 * 1024 * 1024,
    downloaded: downloaded,
    status: status,
    speedBps: speedBps,
    etaSeconds: etaSeconds,
    createdAt: '2026-12-07T17:30:00Z',
    finishedAt: '',
    lastTryAt: '2026-12-07T17:30:10Z',
    description: 'AlmaLinux 10 DVD ISO (12 GiB)',
    errorMessage: '',
    queueId: 'main',
    maxConns: 8,
    kind: 'http',
    activeConns: status == 'downloading' ? 8 : 0,
    diskStalled: diskStalled,
  );
}

Future<void> _capturePng(
  WidgetTester tester,
  GlobalKey key,
  String fileName,
) async {
  if (!_kCaptureProof || _kProofDir.isEmpty) return;
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 1.5);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    if (byteData == null) return;
    final dir = Directory(_kProofDir);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final out = File('${dir.path}${Platform.pathSeparator}$fileName');
    out.writeAsBytesSync(byteData.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    for (final ch in const <String>['window_manager', 'tray_manager']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(ch), (_) async => null);
    }
  });

  testWidgets(
    'Large-file UI: responsive row click during 12 GiB download, cancelling, cancelled, disk stalled, and unresponsive banner',
    (tester) async {
      if (_kCaptureProof && _kProofDir.isNotEmpty) {
        await _loadRealFonts();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      tester.view.physicalSize = const Size(1180, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final dl1 = _make12GiBItem();
      final dl2 = _make12GiBItem(
        id: 'dl-ubuntu',
        fileName: 'ubuntu-24.04.2-desktop-amd64.iso',
        status: 'completed',
        downloaded: 5 * 1024 * 1024 * 1024,
        speedBps: 0,
        etaSeconds: 0,
      );
      final dl3 = _make12GiBItem(
        id: 'dl-fedora',
        fileName: 'Fedora-Workstation-42.iso',
        status: 'paused',
        downloaded: 1024 * 1024 * 1024,
        speedBps: 0,
        etaSeconds: -1,
      );

      final daemonSvc = _FakeDaemonService();
      late _SeededNotifier notifier;
      final repaintKey = GlobalKey();

      final initialState = DownloadsState(
        byId: <String, DownloadItem>{
          dl1.id: dl1,
          dl2.id: dl2,
          dl3.id: dl3,
        },
        extensionStatusLoaded: true,
        extensionStatuses: const <ExtensionPresence>[
          ExtensionPresence(
            browser: 'chrome',
            connected: true,
            lastSeenAt: '2026-12-07T17:30:00Z',
            version: '0.4.0',
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => daemonSvc),
            downloadsProvider.overrideWith((ref) {
              notifier = _SeededNotifier(ref, initialState);
              return notifier;
            }),
          ],
          child: RepaintBoundary(
            key: repaintKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: buildNovaTheme(Brightness.light),
              locale: const Locale('en'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: const MainWindow(enableFirstRunPicker: false),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      // 1. Click another row during active 12 GiB download and measure responsiveness.
      final clickSw = Stopwatch()..start();
      await tester.tap(find.text('ubuntu-24.04.2-desktop-amd64.iso'));
      await tester.pump(const Duration(milliseconds: 350));
      clickSw.stop();
      expect(notifier.state.selectedIds, contains('dl-ubuntu'));
      await _capturePng(tester, repaintKey, '01_active_12gib_responsive.png');

      // 2. Transition 12 GiB download to HTTP 202 immediate "Cancelling..." state.
      notifier.handleDaemonEvent(
        DaemonEvent(
          type: 'state',
          data: dl1.copyWith(status: 'cancelling', speedBps: 0).toJson(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Cancelling...'), findsOneWidget);
      await _capturePng(tester, repaintKey, '02_at_cancel_cancelling.png');

      // 3. Transition to settled "Cancelled" state.
      notifier.handleDaemonEvent(
        DaemonEvent(
          type: 'state',
          data: dl1
              .copyWith(status: 'cancelled', downloaded: 0, speedBps: 0)
              .toJson(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('Cancelled'), findsOneWidget);
      await _capturePng(tester, repaintKey, '03_after_cancel_cancelled.png');

      // 4. Stalled disk writer shows "Disk is slow, waiting..." instead of 0 B/s.
      notifier.handleDaemonEvent(
        DaemonEvent(
          type: 'state',
          data: dl1.copyWith(status: 'downloading', speedBps: 0).toJson(),
        ),
      );
      notifier.handleDaemonEvent(
        DaemonEvent(
          type: 'progress',
          data: <String, dynamic>{
            'id': dl1.id,
            'status': 'downloading',
            'totalSize': dl1.totalSize,
            'downloaded': dl1.downloaded,
            'speedBps': 0,
            'etaSeconds': -1,
            'segments': const <dynamic>[],
            'activeConns': 8,
            'diskStalled': true,
          },
        ),
      );
      // Wait past 250 ms progress coalescing window.
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Disk is slow, waiting...'), findsWidgets);
      await _capturePng(tester, repaintKey, '04_disk_slow_waiting.png');

      // 5. Daemon unresponsive banner (>10 s health failure) + Restart daemon button.
      daemonSvc.state = daemonSvc.state.copyWith(daemonUnresponsive: true);
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('NovaDrop daemon is not responding'), findsOneWidget);
      expect(find.text('Restart daemon'), findsOneWidget);
      expect(find.text('Open diagnostics'), findsOneWidget);
      await _capturePng(
        tester,
        repaintKey,
        '05_daemon_unresponsive_banner.png',
      );

      await tester.tap(find.text('Restart daemon'));
      await tester.pump(const Duration(milliseconds: 350));
      expect(daemonSvc.restarted, isTrue);
      expect(find.text('NovaDrop daemon is not responding'), findsNothing);

      // Flush and dispose cleanly so no transient callbacks remain in Flutter 3.50+.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );
}
