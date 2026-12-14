import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:novadrop_ui/core/api_client.dart';
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/features/progress/progress_window_app.dart';
import 'package:novadrop_ui/features/progress/progress_window_launcher.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

DownloadItem _sampleItem({
  String id = 'dl-1',
  String fileName = 'archive.zip',
  String url = 'https://cdn.example.com/releases/archive.zip',
  String filePath = r'C:\Users\Abir\Downloads\NovaDrop\Compressed\archive.zip',
  String category = 'Compressed',
  String kind = 'http',
  String status = 'downloading',
  int totalSize = 100 * 1024 * 1024,
  int downloaded = 42 * 1024 * 1024,
  int speedBps = 5 * 1024 * 1024,
  int etaSeconds = 12,
  int activeConns = 8,
  int maxConns = 8,
  bool acceptRanges = true,
  int peers = 0,
  int seeds = 0,
  String stage = '',
  String errorMessage = '',
  String createdAt = '2026-12-07T10:00:00Z',
  String finishedAt = '',
}) {
  return DownloadItem(
    id: id,
    url: url,
    finalUrl: url,
    fileName: fileName,
    filePath: filePath,
    category: category,
    totalSize: totalSize,
    downloaded: downloaded,
    status: status,
    speedBps: speedBps,
    etaSeconds: etaSeconds,
    createdAt: createdAt,
    finishedAt: finishedAt,
    lastTryAt: createdAt,
    description: '',
    errorMessage: errorMessage,
    queueId: 'main',
    maxConns: maxConns,
    kind: kind,
    activeConns: activeConns,
    peers: peers,
    seeds: seeds,
    acceptRanges: acceptRanges,
    stage: stage,
  );
}

List<SegmentInfo> _sampleSegments() => const <SegmentInfo>[
      SegmentInfo(start: 0, end: 24999999, downloaded: 25000000, state: 'done'),
      SegmentInfo(
        start: 25000000,
        end: 49999999,
        downloaded: 12000000,
        state: 'running',
      ),
      SegmentInfo(
        start: 50000000,
        end: 74999999,
        downloaded: 5000000,
        state: 'running',
      ),
      SegmentInfo(
        start: 75000000,
        end: 99999999,
        downloaded: 0,
        state: 'pending',
      ),
    ];

Widget _wrapWindow(
  Widget child, {
  Brightness brightness = Brightness.light,
  Locale locale = const Locale('en'),
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildNovaTheme(Brightness.light),
    darkTheme: buildNovaTheme(Brightness.dark),
    themeMode:
        brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: SizedBox(
      width: kProgressWindowSize.width,
      height: kProgressWindowSize.height,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  testWidgets('ProgressWindowBody renders restored original UI and live title', (
    tester,
  ) async {
    tester.view.physicalSize = kProgressWindowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final titles = <String>[];
    var hideTapped = false;
    var pauseTapped = false;

    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(),
          segments: _sampleSegments(),
          onTitleChanged: (item) => titles.add(formatProgressWindowTitle(item)),
          onHide: () => hideTapped = true,
          onPauseResume: () => pauseTapped = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(titles, contains('42% - archive.zip - NovaDrop'));
    expect(find.text('Download Progress'), findsOneWidget);
    expect(find.text('archive.zip'), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('Connection segments'), findsOneWidget);
    expect(find.text('4 slices'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('#4'), findsOneWidget);
    expect(find.text('Downloading'), findsOneWidget);
    expect(find.text('8 / 8'), findsOneWidget);

    await tester.tap(find.text('Hide'));
    await tester.pump();
    expect(hideTapped, isTrue);

    await tester.tap(find.text('Pause'));
    await tester.pump();
    expect(pauseTapped, isTrue);
  });

  testWidgets('ProgressWindowBody shows connecting, paused, torrent, video states', (
    tester,
  ) async {
    tester.view.physicalSize = kProgressWindowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Connecting (0 downloaded, 0 speed)
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(downloaded: 0, speedBps: 0),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Connecting'), findsOneWidget);
    expect(
      formatProgressWindowTitle(_sampleItem(downloaded: 0, speedBps: 0)),
      '0% - archive.zip - NovaDrop',
    );

    // Paused
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(status: 'paused', speedBps: 0),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Resume'), findsOneWidget);

    // Torrent adds Peers / Seeds
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(kind: 'torrent', peers: 14, seeds: 6),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Peers'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('Seeds'), findsOneWidget);
    expect(find.text('6'), findsOneWidget);

    // Video shows Stage
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(
            kind: 'video',
            category: 'Video',
            stage: 'merging',
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Stage'), findsOneWidget);
    expect(find.text('Merging video & audio'), findsOneWidget);
  });

  testWidgets('ProgressWindowBody triggers cancel and close header button', (
    tester,
  ) async {
    tester.view.physicalSize = kProgressWindowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var canceled = false;
    var closed = false;

    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(),
          onCancel: () => canceled = true,
          onClose: () => closed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(canceled, isTrue);

    await tester.tap(find.byTooltip('Close'));
    await tester.pump();
    expect(closed, isTrue);
  });

  testWidgets('ProgressWindowBody renders error, complete, and daemon-unreachable', (
    tester,
  ) async {
    tester.view.physicalSize = kProgressWindowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    var retried = false;
    var opened = false;
    var closed = false;

    // Error state
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(
            status: 'error',
            errorMessage: 'connection reset by peer',
          ),
          onRetry: () => retried = true,
          onClose: () => closed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download failed'), findsOneWidget);
    expect(find.text('connection reset by peer'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retried, isTrue);

    // Complete state
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(
            status: 'completed',
            downloaded: 100 * 1024 * 1024,
            createdAt: '2026-12-07T10:00:00Z',
            finishedAt: '2026-12-07T10:00:20Z',
          ),
          onOpenFile: () => opened = true,
          onClose: () => closed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Download complete'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('20s'), findsOneWidget);
    await tester.tap(find.text('Open'));
    expect(opened, isTrue);

    // Daemon unreachable state
    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: null,
          daemonUnreachable: true,
          onClose: () => closed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('NovaDrop is not running'), findsOneWidget);
    await tester.tap(find.text('Close'));
    expect(closed, isTrue);
  });

  testWidgets('ProgressWindowBody renders cleanly in RTL Arabic and Dark mode', (
    tester,
  ) async {
    tester.view.physicalSize = kProgressWindowSize;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrapWindow(
        ProgressWindowBody(
          item: _sampleItem(),
          segments: _sampleSegments(),
        ),
        brightness: Brightness.dark,
        locale: const Locale('ar'),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  test('ProgressWindowLauncher enforces max limit, cascades, and focuses existing', () async {
    final spawned = <List<String>>[];
    final commands = <Map<String, dynamic>>[];
    var nextPid = 4000;
    final livePids = <int>{};

    final mockClient = MockClient((req) async {
      if (req.url.path == '/api/v1/ui/command') {
        commands.add(jsonDecode(req.body) as Map<String, dynamic>);
        return http.Response('{"ok":true}', 200);
      }
      return http.Response('{}', 200);
    });
    final api = ApiClient(port: 12345, token: 'tok', httpClient: mockClient);

    final launcher = ProgressWindowLauncher(
      executablePath: r'C:\NovaDrop\novadrop_ui.exe',
      spawner: (exe, args) async {
        spawned.add(args);
        final p = ++nextPid;
        livePids.add(p);
        return p;
      },
      livePidsResolver: (_) async => Set<int>.of(livePids),
    );

    expect(
      await launcher.openForDownload(
        'dl-1',
        auto: true,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isTrue,
    );
    expect(
      await launcher.openForDownload(
        'dl-2',
        auto: true,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isTrue,
    );
    expect(
      await launcher.openForDownload(
        'dl-3',
        auto: true,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isTrue,
    );
    expect(
      await launcher.openForDownload(
        'dl-4',
        auto: true,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isFalse,
    );
    expect(spawned.length, 3);
    expect(spawned[0], <String>['--progress', 'dl-1', '--cascade', '0', '--auto']);
    expect(spawned[1], <String>['--progress', 'dl-2', '--cascade', '1', '--auto']);
    expect(spawned[2], <String>['--progress', 'dl-3', '--cascade', '2', '--auto']);

    expect(
      await launcher.openForDownload(
        'dl-2',
        auto: false,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isFalse,
    );
    expect(spawned.length, 3);
    expect(commands.length, 1);
    expect(commands.first['target'], 'progress:dl-2');
    expect(commands.first['cmd'], 'focus');

    launcher.handleMainUiCommand('progress_closed:dl-2');
    expect(
      await launcher.openForDownload(
        'dl-4',
        auto: true,
        api: api,
        enabled: true,
        maxWindows: 3,
      ),
      isTrue,
    );
    expect(spawned.length, 4);
    expect(spawned[3], <String>['--progress', 'dl-4', '--cascade', '1', '--auto']);
  });

  test('ProgressWindowLauncher serializes concurrent auto-opens under maxWindows', () async {
    final spawned = <List<String>>[];
    var nextPid = 5000;
    final livePids = <int>{};

    final launcher = ProgressWindowLauncher(
      executablePath: r'C:\NovaDrop\novadrop_ui.exe',
      spawner: (exe, args) async {
        await Future<void>.delayed(const Duration(milliseconds: 15));
        spawned.add(args);
        final p = ++nextPid;
        livePids.add(p);
        return p;
      },
      livePidsResolver: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return Set<int>.of(livePids);
      },
    );

    final results = await Future.wait<bool>(<Future<bool>>[
      launcher.openForDownload('c1', auto: true, api: null, enabled: true, maxWindows: 3),
      launcher.openForDownload('c2', auto: true, api: null, enabled: true, maxWindows: 3),
      launcher.openForDownload('c3', auto: true, api: null, enabled: true, maxWindows: 3),
      launcher.openForDownload('c4', auto: true, api: null, enabled: true, maxWindows: 3),
    ]);

    expect(results.where((r) => r).length, 3);
    expect(spawned.length, 3);
    expect(spawned.map((a) => a[3]).toList(), <String>['0', '1', '2']);
  });

  test('ProgressWindowLauncher skips auto-open if download already finished', () async {
    final spawned = <List<String>>[];
    final launcher = ProgressWindowLauncher(
      executablePath: r'C:\NovaDrop\novadrop_ui.exe',
      spawner: (exe, args) async {
        spawned.add(args);
        return 6001;
      },
      livePidsResolver: (_) async => <int>{},
    );

    final opened = await launcher.openForDownload(
      'dl-done',
      auto: true,
      api: null,
      enabled: true,
      maxWindows: 3,
      shouldStillOpen: () => false,
    );
    expect(opened, isFalse);
    expect(spawned, isEmpty);
  });

  test('shouldAbortProgressWindowOnStartup aborts auto-opened completed/cancelled downloads', () {
    expect(
      shouldAbortProgressWindowOnStartup(
        _sampleItem(status: 'completed', downloaded: 100, totalSize: 100),
        autoOpened: true,
      ),
      isTrue,
    );
    expect(
      shouldAbortProgressWindowOnStartup(
        _sampleItem(status: 'cancelled'),
        autoOpened: true,
      ),
      isTrue,
    );
    expect(
      shouldAbortProgressWindowOnStartup(null, autoOpened: true),
      isTrue,
    );
    expect(
      shouldAbortProgressWindowOnStartup(
        _sampleItem(status: 'downloading'),
        autoOpened: true,
      ),
      isFalse,
    );
    expect(
      shouldAbortProgressWindowOnStartup(
        _sampleItem(status: 'completed', downloaded: 100, totalSize: 100),
        autoOpened: false,
      ),
      isFalse,
    );
  });

  test('safeUrlHost strips query strings, tokens, userinfo, and paths', () {
    expect(
      safeUrlHost('https://user:secret@cdn.example.com:8443/path/file.iso?token=abc123&sig=xyz'),
      'https://cdn.example.com:8443',
    );
    expect(
      safeUrlHost('http://127.0.0.1:18080/file/300?auth=topsecret'),
      'http://127.0.0.1:18080',
    );
    expect(safeUrlHost(''), '');
  });

  test('ProgressLaunchArgs parses direct --progress and --progress-standby', () {
    final direct = ProgressLaunchArgs.parse(<String>[
      '--progress',
      'dl-42',
      '--cascade',
      '2',
      '--auto',
      '--name',
      'linuxmint.iso',
      '--url-host',
      'https://pub.linuxmint.io',
      '--size',
      '3090000000',
      '--save',
      r'C:\Users\Test\Downloads',
      '--theme',
      'dark',
      '--lang',
      'en',
    ]);
    expect(direct.standbyMode, isFalse);
    expect(direct.isProgressOrStandby, isTrue);
    expect(direct.downloadId, 'dl-42');
    expect(direct.cascadeSlot, 2);
    expect(direct.autoOpened, isTrue);
    expect(direct.name, 'linuxmint.iso');
    expect(direct.urlHost, 'https://pub.linuxmint.io');
    expect(direct.size, 3090000000);
    expect(direct.saveFolder, r'C:\Users\Test\Downloads');
    expect(direct.theme, 'dark');
    expect(direct.lang, 'en');

    final standby = ProgressLaunchArgs.parse(<String>['--progress-standby']);
    expect(standby.standbyMode, isTrue);
    expect(standby.isProgressOrStandby, isTrue);
    expect(standby.downloadId, '');
  });

  test('ProgressWindowLauncher wakes ready standby via ui_command and strips secrets on direct spawn', () async {
    final spawned = <List<String>>[];
    final commands = <Map<String, dynamic>>[];
    final mockApi = ApiClient(
      port: 12345,
      token: 'tok',
      httpClient: MockClient((req) async {
        if (req.url.path == '/api/v1/ui/command') {
          commands.add(jsonDecode(req.body) as Map<String, dynamic>);
        }
        return http.Response('{}', 200);
      }),
    );

    final launcher = ProgressWindowLauncher(
      executablePath: r'C:\NovaDrop\novadrop_ui.exe',
      spawner: (exe, args) async {
        spawned.add(args);
        return 7000 + spawned.length;
      },
      livePidsResolver: (_) async => <int>{9999, 7001, 7002},
    );

    // Register ready standby PID 9999.
    launcher.handleMainUiCommand('standby_ready:9999');
    expect(launcher.readyStandbyPid, 9999);

    final secretItem = _sampleItem(
      id: 'dl-secret',
      fileName: 'release.iso',
      url: 'https://cdn.example.com/private/release.iso?token=SUPERSECRET',
    );

    final openedViaStandby = await launcher.openForDownload(
      'dl-secret',
      auto: true,
      api: mockApi,
      enabled: true,
      maxWindows: 3,
      initialItem: secretItem,
      theme: 'dark',
      language: 'en',
      keepStandby: false,
    );
    expect(openedViaStandby, isTrue);
    expect(spawned, isEmpty);
    expect(commands.length, 1);
    expect(commands.first['target'], 'progress-standby:9999');
    final showPayload = jsonDecode(commands.first['cmd'] as String) as Map<String, dynamic>;
    expect(showPayload['cmd'], 'show');
    expect(showPayload['id'], 'dl-secret');
    expect(showPayload['name'], 'release.iso');
    expect(showPayload['urlHost'], 'https://cdn.example.com');
    expect(commands.first['cmd'].toString(), isNot(contains('SUPERSECRET')));
    launcher.handleMainUiCommand('progress_opened:dl-secret:9999');

    // Second open falls back to direct spawn with safe CLI args (no query/token).
    final openedDirect = await launcher.openForDownload(
      'dl-direct',
      auto: true,
      api: mockApi,
      enabled: true,
      maxWindows: 3,
      initialItem: _sampleItem(
        id: 'dl-direct',
        fileName: 'archive.zip',
        url: 'https://cdn.example.com/a.zip?sig=TOPSECRET',
      ),
      theme: 'light',
      language: 'en',
      keepStandby: false,
    );
    expect(openedDirect, isTrue);
    expect(spawned.length, 1);
    final args = spawned.first;
    expect(args, containsAll(<String>['--progress', 'dl-direct', '--name', 'archive.zip', '--url-host', 'https://cdn.example.com']));
    expect(args.join(' '), isNot(contains('TOPSECRET')));
    launcher.disposeStandby(mockApi);
  });
}
