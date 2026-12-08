/// Widget tests covering BrowserSetupDialog states (not added, waiting,
/// connected), Firefox vs Chromium manual steps, host registration warning +
/// repair, and the main window browser-integration nudge banner.
library;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'package:novadrop_ui/core/daemon_service.dart';
import 'package:novadrop_ui/core/models.dart';
import 'package:novadrop_ui/core/theme.dart';
import 'package:novadrop_ui/core/widgets/nova_dialog.dart';
import 'package:novadrop_ui/features/browser/browser_detector.dart';
import 'package:novadrop_ui/features/browser/browser_setup_dialog.dart';
import 'package:novadrop_ui/features/downloads/downloads_provider.dart';
import 'package:novadrop_ui/features/downloads/main_window.dart';
import 'package:novadrop_ui/l10n/app_localizations.dart';

class _SeededNotifier extends DownloadsNotifier {
  _SeededNotifier(super.ref, DownloadsState initial) {
    state = initial;
  }

  void pushExtensionStatuses(List<ExtensionPresence> statuses) {
    handleDaemonEvent(
      DaemonEvent(
        type: 'extension_status',
        data: statuses
            .map(
              (s) => <String, dynamic>{
                'browser': s.browser,
                'connected': s.connected,
                'lastSeenAt': s.lastSeenAt,
                'version': s.version,
              },
            )
            .toList(growable: false),
      ),
    );
  }
}

class _NoopDaemonService extends DaemonService {
  @override
  Future<void> initialize() async {}
}

Widget _app({required Widget home, Brightness brightness = Brightness.light}) {
  return MaterialApp(
    theme: buildNovaTheme(brightness),
    locale: const Locale('en'),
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

const List<DetectedBrowser> _sampleBrowsers = <DetectedBrowser>[
  DetectedBrowser(
    id: 'chrome',
    displayName: 'Google Chrome',
    exePath: r'C:\Program Files\Google\Chrome\Application\chrome.exe',
    extensionsPageUrl: 'chrome://extensions',
    icon: Symbols.public_rounded,
  ),
  DetectedBrowser(
    id: 'firefox',
    displayName: 'Mozilla Firefox',
    exePath: r'C:\Program Files\Mozilla Firefox\firefox.exe',
    extensionsPageUrl: 'about:debugging#/runtime/this-firefox',
    icon: Symbols.explore_rounded,
    isFirefox: true,
  ),
];

void main() {
  testWidgets(
    'BrowserSetupDialog transitions live from Not added -> Waiting -> Connected',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late _SeededNotifier notifier;
      String? launchedUrl;
      String? openedFolder;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
            downloadsProvider.overrideWith((ref) {
              notifier = _SeededNotifier(
                ref,
                const DownloadsState(
                  extensionStatusLoaded: true,
                  hostStatus: HostStatus(ok: true, browsers: <HostBrowserStatus>[]),
                ),
              );
              return notifier;
            }),
          ],
          child: _app(
            home: Scaffold(
              body: BrowserSetupDialog(
                initialBrowsers: _sampleBrowsers,
                extensionDirOverride: r'C:\Program Files\NovaDrop\extension',
                enablePolling: false,
                onLaunchBrowser: (browser, url) async {
                  launchedUrl = '${browser.id}:$url';
                  return true;
                },
                onOpenFolder: (path) async {
                  openedFolder = path;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Initial "Not added" state for both browsers.
      expect(find.text('Catch downloads from your browser'), findsOneWidget);
      expect(find.text('Google Chrome'), findsOneWidget);
      expect(find.text('Mozilla Firefox'), findsOneWidget);
      expect(find.text('Not added'), findsNWidgets(2));
      expect(find.text('Set up manually'), findsNWidgets(2));

      // 2. Expand Chrome manual guide -> "Waiting for the extension..." state.
      await tester.tap(find.text('Set up manually').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Open extensions page'), findsOneWidget);
      expect(find.text('Turn on Developer mode'), findsOneWidget);
      expect(find.text('Copy extension folder path'), findsOneWidget);
      expect(find.text('Open extension folder'), findsOneWidget);
      expect(
        find.text("Click 'Load unpacked' and pick this folder"),
        findsOneWidget,
      );
      expect(find.text('Waiting for the extension...'), findsOneWidget);

      // Verify helper buttons fire callbacks cleanly.
      await tester.tap(find.text('Open extensions page'));
      await tester.pump();
      expect(launchedUrl, 'chrome:chrome://extensions');

      await tester.tap(find.text('Open extension folder'));
      await tester.pump();
      expect(openedFolder, r'C:\Program Files\NovaDrop\extension');

      // 3. Push live WS extension_status -> flips to Connected without pressing any button.
      notifier.pushExtensionStatuses(const <ExtensionPresence>[
        ExtensionPresence(
          browser: 'chrome',
          connected: true,
          lastSeenAt: '2026-12-07T10:00:00Z',
          version: '0.4.0',
        ),
      ]);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Connected! Try downloading a file.'), findsOneWidget);
      expect(find.text('Waiting for the extension...'), findsNothing);
      expect(find.text('Test'), findsOneWidget);

      // Test button is disabled when kBrowserTestDownloadUrl is empty.
      final testButton = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Test'),
          matching: find.byType(OutlinedButton),
        ),
      );
      expect(testButton.onPressed, isNull);
    },
  );

  testWidgets(
    'BrowserSetupDialog skips Developer mode for Firefox and shows host repair warning',
    (tester) async {
      tester.view.physicalSize = const Size(1180, 720);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      var repairCalled = false;

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
            downloadsProvider.overrideWith(
              (ref) => _SeededNotifier(
                ref,
                const DownloadsState(
                  extensionStatusLoaded: true,
                  hostStatus: HostStatus(
                    ok: false,
                    browsers: <HostBrowserStatus>[
                      HostBrowserStatus(
                        browser: 'firefox',
                        registered: false,
                        manifestPath: '',
                        hostPath: '',
                        hostExists: false,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          child: _app(
            brightness: Brightness.dark,
            home: Scaffold(
              body: BrowserSetupDialog(
                initialBrowsers: <DetectedBrowser>[_sampleBrowsers[1]],
                extensionDirOverride: r'C:\Program Files\NovaDrop\extension',
                enablePolling: false,
                onRepairHost: () async {
                  repairCalled = true;
                  return const HostStatus(ok: true, browsers: <HostBrowserStatus>[]);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Host registration warning row + Repair button visible.
      expect(
        find.text('Browser messaging host registration is missing or out of date.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Repair'));
      await tester.pumpAndSettle();
      expect(repairCalled, isTrue);

      // Expand Firefox guide: NO Developer mode step, shows Load Temporary Add-on.
      await tester.tap(find.text('Set up manually'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      expect(find.text('Turn on Developer mode'), findsNothing);
      expect(
        find.text("Click 'Load Temporary Add-on' and pick manifest.json in this folder"),
        findsOneWidget,
      );
    },
  );

  testWidgets('MainWindow displays dismissible browser setup nudge when never connected',
      (tester) async {
    tester.view.physicalSize = const Size(1180, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
          downloadsProvider.overrideWith(
            (ref) => _SeededNotifier(
              ref,
              const DownloadsState(extensionStatusLoaded: true),
            ),
          ),
        ],
        child: _app(home: const MainWindow(enableFirstRunPicker: false)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Browser integration is not set up.'), findsOneWidget);
    expect(find.text('Set up now'), findsOneWidget);

    await tester.tap(find.byTooltip('Dismiss for 7 days'));
    await tester.pumpAndSettle();
    expect(find.text('Browser integration is not set up.'), findsNothing);
  });

  testWidgets('BrowserSetupDialog auto-closes when extension connects', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1180, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late _SeededNotifier notifier;
    BrowserSetupAction? dialogResult;

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          daemonServiceProvider.overrideWith((_) => _NoopDaemonService()),
          downloadsProvider.overrideWith((ref) {
            notifier = _SeededNotifier(
              ref,
              const DownloadsState(
                extensionStatusLoaded: true,
                hostStatus: HostStatus(ok: true, browsers: <HostBrowserStatus>[]),
              ),
            );
            return notifier;
          }),
        ],
        child: _app(
          home: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () async {
                  dialogResult = await showNovaDialog<BrowserSetupAction>(
                    context: context,
                    builder: (_) => const BrowserSetupDialog(
                      initialBrowsers: _sampleBrowsers,
                      extensionDirOverride: r'C:\Program Files\NovaDrop\extension',
                      enablePolling: false,
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Catch downloads from your browser'), findsOneWidget);

    // Extension connects -> popup automatically closes with BrowserSetupAction.done.
    notifier.pushExtensionStatuses(const <ExtensionPresence>[
      ExtensionPresence(
        browser: 'chrome',
        connected: true,
        lastSeenAt: '2026-12-07T12:00:00Z',
        version: '0.4.0',
      ),
    ]);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pumpAndSettle();

    expect(find.text('Catch downloads from your browser'), findsNothing);
    expect(dialogResult, BrowserSetupAction.done);
  });
}
