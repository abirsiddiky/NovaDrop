import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:novadrop_ui/core/daemon_service.dart';
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/features/add_url/add_url_dialog.dart';
import 'package:novadrop_ui/features/capture_dialog/capture_dialog.dart';
import 'package:novadrop_ui/features/downloads/download_table.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/downloads/main_window.dart';
import 'package:novadrop_ui/features/language/language_picker_dialog.dart';
import 'package:novadrop_ui/features/torrents/add_torrent_dialog.dart';
import 'package:novadrop_ui/features/video/video_download_dialog.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

DownloadItem _sampleDownload({
  required String id,
  required String fileName,
  String status = 'downloading',
  int totalSize = 10 * 1024 * 1024,
  int downloaded = 5 * 1024 * 1024,
  int speedBps = 1024 * 1024,
  int etaSeconds = 5,
}) {
  return DownloadItem(
    id: id,
    url: 'https://example.com/$fileName',
    finalUrl: 'https://cdn.example.com/$fileName',
    fileName: fileName,
    filePath: 'C:\\Downloads\\NovaDrop\\Compressed\\$fileName',
    category: 'Compressed',
    totalSize: totalSize,
    downloaded: downloaded,
    status: status,
    speedBps: speedBps,
    etaSeconds: etaSeconds,
    createdAt: '2026-12-06T12:00:00Z',
    finishedAt: '',
    lastTryAt: '2026-12-06T12:01:00Z',
    description: 'Release bundle',
    errorMessage: '',
    queueId: 'main',
    maxConns: 8,
    kind: 'http',
  );
}

DownloadRowActions _noopActions() {
  return DownloadRowActions(
    onOpen: (_) {},
    onOpenFolder: (_) {},
    onResume: (_) {},
    onStop: (_) {},
    onRedownload: (_) {},
    onDelete: (_) {},
    onMoveToQueue: (_, _) {},
    onCopyAddress: (_) {},
    onProperties: (_) {},
    onOpenProgress: (_) {},
  );
}

class _SeededDownloadsNotifier extends DownloadsNotifier {
  _SeededDownloadsNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }
}

class _NoopDaemonService extends DaemonService {
  @override
  Future<void> initialize() async {}
}

Widget _localizedTestApp({
  required Widget home,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    theme: buildNovaTheme(Brightness.light),
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: home,
  );
}

void main() {
  group('Events reducer', () {
    test('progress event updates only the target download row and its segments',
        () {
      final d1 = _sampleDownload(
        id: 'dl-1',
        fileName: 'alpha.zip',
        downloaded: 1024,
        speedBps: 500,
      );
      final d2 = _sampleDownload(
        id: 'dl-2',
        fileName: 'beta.iso',
        status: 'paused',
        downloaded: 2048,
        speedBps: 0,
      );

      final initial = DownloadsState(
        byId: <String, DownloadItem>{'dl-1': d1, 'dl-2': d2},
      );

      final next = reduceDaemonEvent(
        initial,
        DaemonEvent(
          type: 'progress',
          data: <String, dynamic>{
            'id': 'dl-1',
            'status': 'downloading',
            'totalSize': 10 * 1024 * 1024,
            'downloaded': 4 * 1024 * 1024,
            'speedBps': 2 * 1024 * 1024,
            'etaSeconds': 3,
            'activeConns': 4,
            'segments': <Map<String, dynamic>>[
              <String, dynamic>{
                'start': 0,
                'end': 5 * 1024 * 1024 - 1,
                'downloaded': 2 * 1024 * 1024,
                'state': 'running',
              },
              <String, dynamic>{
                'start': 5 * 1024 * 1024,
                'end': 10 * 1024 * 1024 - 1,
                'downloaded': 2 * 1024 * 1024,
                'state': 'running',
              },
            ],
          },
        ),
      );

      expect(next.byId['dl-1']!.downloaded, 4 * 1024 * 1024);
      expect(next.byId['dl-1']!.speedBps, 2 * 1024 * 1024);
      expect(next.byId['dl-1']!.etaSeconds, 3);
      expect(next.segmentsById['dl-1']!.length, 2);
      expect(identical(next.byId['dl-2'], d2), isTrue);
    });
  });

  group('DownloadTable row rendering', () {
    testWidgets('renders file name, size, transfer rate, and accessibility label',
        (tester) async {
      final item = _sampleDownload(
        id: 'row-1',
        fileName: 'novadrop-bundle.zip',
        status: 'downloading',
        totalSize: 10 * 1024 * 1024,
        downloaded: 5 * 1024 * 1024,
        speedBps: 2 * 1024 * 1024,
        etaSeconds: 3,
      );

      final seeded = DownloadsState(
        byId: <String, DownloadItem>{item.id: item},
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            downloadsProvider.overrideWith(
              (ref) => _SeededDownloadsNotifier(ref, seeded),
            ),
          ],
          child: _localizedTestApp(
            home: Scaffold(
              body: SizedBox(
                width: 1100,
                height: 400,
                child: DownloadTable(actions: _noopActions()),
              ),
            ),
          ),
        ),
      );

      expect(find.text('novadrop-bundle.zip'), findsOneWidget);
      expect(find.text('10.00 MiB'), findsOneWidget);
      expect(find.text('2.00 MiB/s'), findsOneWidget);
      expect(find.text('Release bundle'), findsOneWidget);

      final semantics = tester.getSemantics(
        find.byKey(const ValueKey<String>('row-1')),
      );
      expect(semantics.label, contains('novadrop-bundle.zip, Downloading, 50%'));
    });
  });

  group('AddUrlDialog validation and probe', () {
    testWidgets('validates empty/invalid URLs and probes valid URL after 500ms',
        (tester) async {
      var probedUrl = '';
      bool? submittedStartNow;

      await tester.pumpWidget(
        ProviderScope(
          child: _localizedTestApp(
            home: Scaffold(
              body: AddUrlDialog(
                autoReadClipboard: false,
                onProbe: (url, _) async {
                  probedUrl = url;
                  return const ProbeResult(
                    finalUrl: 'https://cdn.example.com/archive.zip',
                    fileName: 'archive.zip',
                    totalSize: 2048,
                    acceptRanges: true,
                    contentType: 'application/zip',
                    category: 'Compressed',
                  );
                },
                onSubmit: ({
                  required String url,
                  required Map<String, String> headers,
                  required String fileName,
                  required String savePath,
                  required String category,
                  required bool startNow,
                  required String description,
                  required bool allowDuplicate,
                }) async {
                  submittedStartNow = startNow;
                  return AddDownloadResult(
                    duplicate: false,
                    download: _sampleDownload(id: 'new-1', fileName: fileName),
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Start now'));
      await tester.pump();
      expect(find.text('Enter a URL'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'not-a-valid-url',
      );
      await tester.tap(find.text('Start now'));
      await tester.pump();
      expect(
        find.text('Enter a valid http:// or https:// URL'),
        findsOneWidget,
      );

      await tester.enterText(
        find.byType(TextFormField).first,
        'https://example.com/archive.zip',
      );
      await tester.pump(const Duration(milliseconds: 550));
      await tester.pumpAndSettle();

      expect(probedUrl, 'https://example.com/archive.zip');
      expect(find.text('Resume supported: yes'), findsOneWidget);

      await tester.tap(find.text('Download later'));
      await tester.pumpAndSettle();
      expect(submittedStartNow, isFalse);
    });
  });

  group('CaptureConfirmDialog buttons and preferences', () {
    testWidgets('submits Start Download / Download Later and persists checkboxes',
        (tester) async {
      bool? capturedStartNow;
      String? capturedFileName;
      Map<String, dynamic>? settingsPatch;

      const req = CaptureRequest(
        url: 'https://files.example.org/installer.exe',
        fileName: 'installer.exe',
        size: 12 * 1024 * 1024,
        source: 'browser',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: _localizedTestApp(
            home: Scaffold(
              body: CaptureConfirmDialog(
                request: req,
                onSubmit: ({
                  required String url,
                  required Map<String, String> headers,
                  required String fileName,
                  required String savePath,
                  required String category,
                  required String description,
                  required bool startNow,
                }) async {
                  capturedStartNow = startNow;
                  capturedFileName = fileName;
                },
                onUpdateSettings: (patch) async {
                  settingsPatch = patch;
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Download File Info'), findsOneWidget);
      expect(find.text('12.00 MiB'), findsOneWidget);

      await tester.tap(find.text('Always start immediately'));
      await tester.pump();
      await tester.tap(find.text('Start Download'));
      await tester.pumpAndSettle();

      expect(capturedStartNow, isTrue);
      expect(capturedFileName, 'installer.exe');
      expect(settingsPatch, containsPair('askBeforeStart', false));
    });
  });

  group('Phase 5 Video and Torrent dialogs', () {
    testWidgets('VideoDownloadDialog displays formats and starts selected format',
        (tester) async {
      String? startedFormat;
      const sample = VideoAnalyzeResult(
        title: 'Demo Lecture 1080p',
        thumbnail: '',
        pageUrl: 'https://video.example.com/watch?v=1',
        formats: <VideoFormat>[
          VideoFormat(
            id: '137+bestaudio/best',
            label: '1080p (MP4 + best audio)',
            ext: 'mp4',
            height: 1080,
            sizeApprox: 42 * 1024 * 1024,
            hasAudio: true,
            hasVideo: true,
          ),
          VideoFormat(
            id: 'audio:mp3',
            label: 'Audio only (MP3)',
            ext: 'mp3',
            height: 0,
            sizeApprox: 4 * 1024 * 1024,
            hasAudio: true,
            hasVideo: false,
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          child: _localizedTestApp(
            home: Scaffold(
              body: VideoDownloadDialog(
                initialResult: sample,
                onAnalyze: (_) async => sample,
                onStart: ({
                  required String pageUrl,
                  required String formatId,
                  required String savePath,
                  required String title,
                }) async {
                  startedFormat = formatId;
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Demo Lecture 1080p'), findsOneWidget);
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(startedFormat, '137+bestaudio/best');
    });

    testWidgets('AddTorrentDialog shows first-use firewall dialog once, then loads magnet metadata',
        (tester) async {
      List<int>? startedIndexes;
      Map<String, dynamic>? updatedSettings;
      var probeCalls = 0;

      await tester.pumpWidget(
        ProviderScope(
          child: _localizedTestApp(
            home: Scaffold(
              body: AddTorrentDialog(
                onUpdateSettings: (patch) async {
                  updatedSettings = patch;
                },
                onProbe: ({String? magnet, String? torrentFileBase64}) async {
                  probeCalls++;
                  return const TorrentMetadata(
                    id: 'abc123',
                    name: 'Linux-ISO-Bundle',
                    infoHash: 'abc123',
                    totalSize: 1024 * 1024 * 100,
                    files: <TorrentFileEntry>[
                      TorrentFileEntry(
                        index: 0,
                        path: 'ubuntu.iso',
                        size: 99 * 1024 * 1024,
                      ),
                      TorrentFileEntry(
                        index: 1,
                        path: 'SHA256SUMS.txt',
                        size: 1024 * 1024,
                      ),
                    ],
                  );
                },
                onStart: (id, indexes, _) async {
                  startedIndexes = indexes;
                },
              ),
            ),
          ),
        ),
      );

      await tester.enterText(
        find.byType(TextField).first,
        'magnet:?xt=urn:btih:abc123',
      );
      await tester.tap(find.text('Load'));
      await tester.pumpAndSettle();

      // First-use firewall explanation dialog appears before probing.
      expect(find.text('Allow torrent connections?'), findsOneWidget);
      expect(probeCalls, 0);

      // Clicking Cancel aborts without calling probe or persisting acknowledgement.
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(probeCalls, 0);
      expect(updatedSettings, isNull);

      // Clicking Load again and then Continue acknowledges and loads metadata.
      await tester.tap(find.text('Load'));
      await tester.pumpAndSettle();
      expect(find.text('Allow torrent connections?'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(
        updatedSettings,
        containsPair('torrentFirstUseAcknowledged', true),
      );
      expect(probeCalls, 1);
      expect(find.text('Linux-ISO-Bundle'), findsOneWidget);
      expect(find.text('ubuntu.iso'), findsOneWidget);

      await tester.tap(find.text('Start Torrent'));
      await tester.pumpAndSettle();
      expect(startedIndexes, <int>[0, 1]);
    });
  });

  group('Phase 6 Internationalization and RTL layout', () {
    testWidgets('toolbar order flips horizontally for Arabic and Urdu RTL locales',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      Future<void> pumpMainWithLocale(Locale locale) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
              downloadsProvider.overrideWith(
                (ref) => _SeededDownloadsNotifier(ref, const DownloadsState()),
              ),
            ],
            child: _localizedTestApp(
              locale: locale,
              home: const MainWindow(enableFirstRunPicker: false),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      // LTR: English — Add URL is to the left of Stop Queue.
      await pumpMainWithLocale(const Locale('en'));
      final enAddUrl =
          tester.getCenter(find.byKey(const ValueKey<String>('toolbar_add_url')));
      final enStopQueue = tester
          .getCenter(find.byKey(const ValueKey<String>('toolbar_stop_queue')));
      expect(enAddUrl.dx, lessThan(enStopQueue.dx));

      // RTL: Arabic — Add URL flips to the right of Stop Queue.
      await pumpMainWithLocale(const Locale('ar'));
      final arCtx =
          tester.element(find.byKey(const ValueKey<String>('toolbar_add_url')));
      expect(Directionality.of(arCtx), TextDirection.rtl);
      final arAddUrl =
          tester.getCenter(find.byKey(const ValueKey<String>('toolbar_add_url')));
      final arStopQueue = tester
          .getCenter(find.byKey(const ValueKey<String>('toolbar_stop_queue')));
      expect(arAddUrl.dx, greaterThan(arStopQueue.dx));

      // RTL: Urdu — Add URL also flips to the right of Stop Queue.
      await pumpMainWithLocale(const Locale('ur'));
      final urCtx =
          tester.element(find.byKey(const ValueKey<String>('toolbar_add_url')));
      expect(Directionality.of(urCtx), TextDirection.rtl);
      final urAddUrl =
          tester.getCenter(find.byKey(const ValueKey<String>('toolbar_add_url')));
      final urStopQueue = tester
          .getCenter(find.byKey(const ValueKey<String>('toolbar_stop_queue')));
      expect(urAddUrl.dx, greaterThan(urStopQueue.dx));
    });

    testWidgets('LanguagePickerDialog displays all 5 native language names',
        (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: _localizedTestApp(
            home: const Scaffold(
              body: LanguagePickerDialog(initialLanguage: 'en'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('English'), findsAtLeastNWidgets(1));
      expect(find.text('বাংলা'), findsOneWidget);
      expect(find.text('العربية'), findsOneWidget);
      expect(find.text('हिन्दी'), findsOneWidget);
      expect(find.text('اردو'), findsOneWidget);
    });
  });
}
