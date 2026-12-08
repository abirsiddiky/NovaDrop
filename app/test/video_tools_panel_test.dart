/// Widget tests covering VideoToolsPanel states (missing, installing with
/// determinate progress, error with retry & manual picker, ready, management
/// mode) and live VideoDownloadDialog Analyze enablement via `tools_progress`.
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
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/video/video_download_dialog.dart';
import 'package:novadrop_ui/features/video/video_tools_panel.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

class _NoopDaemonService extends DaemonService {
  @override
  Future<void> initialize() async {}
}

class _SeededNotifier extends DownloadsNotifier {
  _SeededNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }

  void pushToolsProgress(Map<String, dynamic> payload) {
    handleDaemonEvent(DaemonEvent(type: 'tools_progress', data: payload));
  }
}

Widget _wrap(Widget child, {_SeededNotifier? notifier, DownloadsState? state}) {
  return ProviderScope(
    overrides: <Override>[
      daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
      downloadsProvider.overrideWith(
        (ref) => notifier ?? _SeededNotifier(ref, state ?? const DownloadsState()),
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
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 520, child: child),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('VideoToolsPanel missing state shows intro and triggers Install now', (
    tester,
  ) async {
    var installCalled = false;
    const missingStatus = ToolStatus(
      ytDlpInstalled: false,
      ytDlpPath: '',
      ffmpegInstalled: false,
      ffmpegPath: '',
      toolsDir: r'C:\Users\Test\AppData\Roaming\NovaDrop\tools',
    );

    await tester.pumpWidget(
      _wrap(
        VideoToolsPanel(
          statusOverride: missingStatus,
          onInstall: () async {
            installCalled = true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Video downloads need two small helper tools (yt-dlp and ffmpeg, about 90 MB in total).',
      ),
      findsOneWidget,
    );
    expect(find.text('Install now'), findsOneWidget);
    expect(find.text('Choose file manually...'), findsOneWidget);

    await tester.tap(find.text('Install now'));
    await tester.pumpAndSettle();
    expect(installCalled, isTrue);
  });

  testWidgets(
    'VideoToolsPanel installing state shows determinate bar, MB speed line, and Cancel',
    (tester) async {
      var cancelCalled = false;
      const mb = 1024 * 1024;
      final installingStatus = ToolStatus(
        ytDlpInstalled: false,
        ytDlpPath: '',
        ffmpegInstalled: false,
        ffmpegPath: '',
        toolsDir: r'C:\Tools',
        job: ToolInstallJob(
          id: 'job-1',
          state: 'downloading',
          tool: 'yt-dlp',
          percent: 40,
          bytesDone: (12.4 * mb).round(),
          bytesTotal: (31.0 * mb).round(),
          speedBps: (1.8 * mb).round(),
        ),
      );

      await tester.pumpWidget(
        _wrap(
          VideoToolsPanel(
            statusOverride: installingStatus,
            onCancel: () async {
              cancelCalled = true;
            },
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Downloading yt-dlp...'), findsOneWidget);
      expect(find.text('12.4 of 31.0 MB - 1.8 MB/s'), findsOneWidget);

      final bar = tester.widget<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bar.value, isNotNull);
      expect(bar.value!, closeTo(0.4, 0.01));

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(cancelCalled, isTrue);
    },
  );

  testWidgets(
    'VideoToolsPanel error state shows error message, Retry, and manual file picker',
    (tester) async {
      var retryCount = 0;
      String? setTool;
      String? setPath;

      const errorStatus = ToolStatus(
        ytDlpInstalled: true,
        ytDlpPath: r'C:\Tools\yt-dlp.exe',
        ffmpegInstalled: false,
        ffmpegPath: '',
        toolsDir: r'C:\Tools',
        ytDlp: ToolBinaryInfo(
          installed: true,
          version: '2026.03.17',
          path: r'C:\Tools\yt-dlp.exe',
        ),
        job: ToolInstallJob(
          id: 'job-2',
          state: 'error',
          tool: 'ffmpeg',
          error:
              'Cannot reach github.com (timeout after 30 s). Check your internet connection or proxy.',
        ),
      );

      await tester.pumpWidget(
        _wrap(
          VideoToolsPanel(
            statusOverride: errorStatus,
            onInstall: () async {
              retryCount++;
            },
            onPickManualFile: (tool) async => r'D:\bin\ffmpeg.exe',
            onSetManualPath: (tool, path) async {
              setTool = tool;
              setPath = path;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Cannot reach github.com (timeout after 30 s). Check your internet connection or proxy.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(retryCount, 1);

      await tester.tap(find.text('Choose file manually...'));
      await tester.pumpAndSettle();
      expect(setTool, 'ffmpeg');
      expect(setPath, r'D:\bin\ffmpeg.exe');
      expect(find.text('Updated ffmpeg path.'), findsOneWidget);
    },
  );

  testWidgets(
    'VideoToolsPanel ready state and VideoDownloadDialog live transition enable Analyze',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late _SeededNotifier seeded;
      const missingStatus = ToolStatus(
        ytDlpInstalled: false,
        ytDlpPath: '',
        ffmpegInstalled: false,
        ffmpegPath: '',
        toolsDir: r'C:\Tools',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
            downloadsProvider.overrideWith((ref) {
              seeded = _SeededNotifier(
                ref,
                const DownloadsState(toolsStatus: missingStatus),
              );
              return seeded;
            }),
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
            home: const Scaffold(
              body: Center(
                child: VideoDownloadDialog(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // When missing: Analyze is disabled AND clearly explained.
      final analyzeBtnBefore = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Analyze'),
      );
      expect(analyzeBtnBefore.onPressed, isNull);
      expect(
        find.text('Install yt-dlp and ffmpeg above to analyze and download videos.'),
        findsOneWidget,
      );

      // Simulate daemon WebSocket tools_progress finishing both tools.
      seeded.pushToolsProgress(<String, dynamic>{
        'ytDlpInstalled': true,
        'ytDlpPath': r'C:\Tools\yt-dlp.exe',
        'ffmpegInstalled': true,
        'ffmpegPath': r'C:\Tools\ffmpeg.exe',
        'toolsDir': r'C:\Tools',
        'ytDlp': <String, dynamic>{
          'installed': true,
          'version': '2026.03.17',
          'path': r'C:\Tools\yt-dlp.exe',
        },
        'ffmpeg': <String, dynamic>{
          'installed': true,
          'version': 'N-123456',
          'path': r'C:\Tools\ffmpeg.exe',
        },
        'job': <String, dynamic>{
          'id': 'job-ok',
          'state': 'done',
          'percent': 100,
        },
      });
      await tester.pumpAndSettle();

      expect(find.text('Ready'), findsOneWidget);
      expect(find.textContaining('yt-dlp 2026.03.17'), findsOneWidget);
      expect(find.textContaining('ffmpeg N-123456'), findsOneWidget);

      // Analyze button is now automatically enabled and hint is gone.
      final analyzeBtnAfter = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Analyze'),
      );
      expect(analyzeBtnAfter.onPressed, isNotNull);
      expect(
        find.text('Install yt-dlp and ffmpeg above to analyze and download videos.'),
        findsNothing,
      );
    },
  );

  testWidgets(
    'VideoDownloadDialog auto-analyzes detected video URL with Reading video info spinner',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final completer = Completer<VideoAnalyzeResult>();
      String? analyzedUrl;

      const readyStatus = ToolStatus(
        ytDlpInstalled: true,
        ytDlpPath: r'C:\Tools\yt-dlp.exe',
        ffmpegInstalled: true,
        ffmpegPath: r'C:\Tools\ffmpeg.exe',
        toolsDir: r'C:\Tools',
        ytDlp: ToolBinaryInfo(installed: true, version: '2026.12.06'),
        ffmpeg: ToolBinaryInfo(installed: true, version: 'N-129634'),
      );

      await tester.pumpWidget(
        _wrap(
          VideoDownloadDialog(
            detected: const VideoDetectedEvent(
              requestId: 'req-yt-1',
              pageUrl: 'https://www.youtube.com/watch?v=Bzm2XpYwsGM',
              title: 'Secret Bunker',
              browser: 'chrome',
            ),
            toolsStatusOverride: readyStatus,
            onAnalyze: (url) {
              analyzedUrl = url;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(analyzedUrl, 'https://www.youtube.com/watch?v=Bzm2XpYwsGM');
      expect(find.text('Reading video info...'), findsOneWidget);

      completer.complete(
        const VideoAnalyzeResult(
          title: 'I Built a Secret Bunker Under a Supermarket',
          thumbnail: '',
          pageUrl: 'https://www.youtube.com/watch?v=Bzm2XpYwsGM',
          formats: <VideoFormat>[
            VideoFormat(
              id: '248+bestaudio/best',
              label: '1080p (MP4 + best audio)',
              ext: 'mp4',
              height: 1080,
              sizeApprox: 147980710,
              hasAudio: true,
              hasVideo: true,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reading video info...'), findsNothing);
      expect(
        find.text('I Built a Secret Bunker Under a Supermarket'),
        findsOneWidget,
      );
      expect(find.textContaining('1080p (MP4 + best audio)'), findsOneWidget);
    },
  );

  const analyzeFile = String.fromEnvironment('VIDEO_ANALYZE_FILE');
  const proofDir = String.fromEnvironment('VIDEO_PROOF_DIR');
  if (analyzeFile.isNotEmpty && proofDir.isNotEmpty) {
    testWidgets('render live video dialog proof screenshots', (tester) async {
      tester.view.physicalSize = const Size(700, 620);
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

      final raw = jsonDecode(File(analyzeFile).readAsStringSync())
          as Map<String, dynamic>;
      final det =
          VideoDetectedEvent.fromJson(raw['detected'] as Map<String, dynamic>);
      final an =
          VideoAnalyzeResult.fromJson(raw['analyzed'] as Map<String, dynamic>);
      Directory(proofDir).createSync(recursive: true);

      const readyStatus = ToolStatus(
        ytDlpInstalled: true,
        ytDlpPath: r'C:\Tools\yt-dlp.exe',
        ffmpegInstalled: true,
        ffmpegPath: r'C:\Tools\ffmpeg.exe',
        toolsDir: r'C:\Tools',
        ytDlp: ToolBinaryInfo(installed: true, version: '2026.12.06'),
        ffmpeg: ToolBinaryInfo(installed: true, version: 'N-129634'),
      );
      const missingStatus = ToolStatus(
        ytDlpInstalled: false,
        ytDlpPath: '',
        ffmpegInstalled: false,
        ffmpegPath: '',
        toolsDir: r'C:\Tools',
      );

      Future<void> snap(GlobalKey key, String fileName) async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.5));
        final bd = await tester.runAsync(
          () => img!.toByteData(format: ui.ImageByteFormat.png),
        );
        img!.dispose();
        File('$proofDir${Platform.pathSeparator}$fileName')
            .writeAsBytesSync(bd!.buffer.asUint8List());
      }

      // 1. Reading video info spinner state
      final k1 = GlobalKey();
      final pending = Completer<VideoAnalyzeResult>();
      await tester.pumpWidget(
        RepaintBoundary(
          key: k1,
          child: _wrap(
            VideoDownloadDialog(
              detected: det,
              toolsStatusOverride: readyStatus,
              onAnalyze: (_) => pending.future,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      await snap(k1, '01_reading_video_info.png');

      // 2. Analyzed live YouTube formats state
      pending.complete(
        VideoAnalyzeResult(
          title: an.title,
          thumbnail: '',
          pageUrl: an.pageUrl,
          formats: an.formats,
        ),
      );
      await tester.pumpAndSettle();
      await snap(k1, '02_analyzed_youtube_dialog.png');

      // 3. Missing tools state (Scenario d)
      final k3 = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: k3,
          child: _wrap(
            VideoDownloadDialog(
              detected: det,
              toolsStatusOverride: missingStatus,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await snap(k3, '03_missing_tools_panel.png');
    });
  }
}
