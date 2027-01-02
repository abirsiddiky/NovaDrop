/// First-run and on-demand "Catch downloads from your browser" setup dialog
/// plus reusable browser integration cards shared with Options -> Browser.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';
import 'browser_detector.dart';

/// Callback to launch a URL in a detected browser (overridable in tests).
typedef LaunchBrowserCallback = Future<bool> Function(
  DetectedBrowser browser,
  String url,
);

/// Callback to open a folder path in Explorer (overridable in tests).
typedef OpenFolderCallback = Future<bool> Function(String dirPath);

/// Result returned when closing [BrowserSetupDialog].
enum BrowserSetupAction {
  done,
  remindLater,
  dontShowAgain,
}

/// First-run / on-demand browser integration wizard dialog (width 640).
class BrowserSetupDialog extends ConsumerStatefulWidget {
  const BrowserSetupDialog({
    super.key,
    this.initialBrowsers,
    this.extensionDirOverride,
    this.testDownloadUrl = kBrowserTestDownloadUrl,
    this.onLaunchBrowser,
    this.onOpenFolder,
    this.onRepairHost,
    this.enablePolling = true,
    this.showDismissActions = true,
    this.autoCloseOnConnect = true,
  });

  final List<DetectedBrowser>? initialBrowsers;
  final String? extensionDirOverride;
  final String testDownloadUrl;
  final LaunchBrowserCallback? onLaunchBrowser;
  final OpenFolderCallback? onOpenFolder;
  final Future<HostStatus?> Function()? onRepairHost;
  final bool enablePolling;
  final bool showDismissActions;
  final bool autoCloseOnConnect;

  @override
  ConsumerState<BrowserSetupDialog> createState() => _BrowserSetupDialogState();
}

class _BrowserSetupDialogState extends ConsumerState<BrowserSetupDialog> {
  final ScrollController _scrollCtrl = ScrollController();
  List<DetectedBrowser>? _browsers;
  final Set<String> _expandedIds = <String>{};
  Timer? _pollTimer;
  Timer? _autoCloseTimer;
  int _initialConnectedCount = 0;
  bool _autoClosing = false;
  bool _repairingHost = false;
  String? _statusNotice;
  String? _errorText;

  String get _extensionDir =>
      widget.extensionDirOverride ?? resolveExtensionDirectory();

  @override
  void initState() {
    super.initState();
    _initialConnectedCount = ref
        .read(downloadsProvider)
        .extensionStatuses
        .where((e) => e.connected)
        .length;
    if (widget.initialBrowsers != null) {
      _browsers = widget.initialBrowsers;
    } else {
      unawaited(_detectBrowsers());
    }
    if (widget.enablePolling) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(ref.read(downloadsProvider.notifier).refreshBrowserStatus());
      });
      _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        if (mounted) {
          unawaited(ref.read(downloadsProvider.notifier).refreshBrowserStatus());
        }
      });
    }
  }

  Future<void> _detectBrowsers() async {
    final found = await detectInstalledBrowsers();
    if (mounted) {
      setState(() => _browsers = found);
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _autoCloseTimer?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleRemindLater() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final until =
          DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch;
      await prefs.setInt(BrowserSetupPrefs.remindUntilMs, until);
      await prefs.setBool(BrowserSetupPrefs.dontShowAgain, false);
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pop(BrowserSetupAction.remindLater);
    }
  }

  Future<void> _handleDontShowAgain() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(BrowserSetupPrefs.dontShowAgain, true);
    } catch (_) {}
    if (mounted) {
      Navigator.of(context).pop(BrowserSetupAction.dontShowAgain);
    }
  }

  Future<void> _handleRepairHost() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _repairingHost = true;
      _errorText = null;
      _statusNotice = null;
    });
    try {
      final HostStatus? status;
      if (widget.onRepairHost != null) {
        status = await widget.onRepairHost!();
      } else {
        status =
            await ref.read(downloadsProvider.notifier).repairHostRegistration();
      }
      if (!mounted) return;
      setState(() {
        _repairingHost = false;
        if (status != null && status.ok) {
          _statusNotice = l10n.browserHostRepaired;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _repairingHost = false;
        _errorText = e.toString();
      });
    }
  }

  Future<void> _copyExtensionPath() async {
    final l10n = AppLocalizations.of(context)!;
    await Clipboard.setData(ClipboardData(text: _extensionDir));
    if (!mounted) return;
    setState(() => _statusNotice = l10n.snackExtensionPathCopied);
  }

  Future<void> _openExtensionFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final path = _extensionDir;
    if (widget.onOpenFolder != null) {
      await widget.onOpenFolder!(path);
      return;
    }
    if (!Directory(path).existsSync()) {
      if (mounted) {
        setState(() => _errorText = l10n.snackExtensionFolderMissing(path));
      }
      return;
    }
    await openFolderInExplorer(path);
  }

  Future<void> _openBrowserUrl(DetectedBrowser browser, String url) async {
    if (widget.onLaunchBrowser != null) {
      await widget.onLaunchBrowser!(browser, url);
      return;
    }
    await launchBrowserUrl(browser, url);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    ref.listen<List<ExtensionPresence>>(
      downloadsProvider.select((s) => s.extensionStatuses),
      (prev, next) {
        if (!widget.autoCloseOnConnect || _autoClosing) return;
        final connectedCount = next.where((e) => e.connected).length;
        if (connectedCount > _initialConnectedCount) {
          _autoClosing = true;
          _autoCloseTimer?.cancel();
          _autoCloseTimer = Timer(const Duration(milliseconds: 700), () {
            if (mounted && Navigator.of(context).canPop()) {
              Navigator.of(context).pop(BrowserSetupAction.done);
            }
          });
        }
      },
    );

    final state = ref.watch(downloadsProvider);
    final presenceByBrowser = <String, ExtensionPresence>{
      for (final p in state.extensionStatuses) p.browser: p,
    };
    final hostStatus = state.hostStatus;
    final showHostWarning = hostStatus != null && !hostStatus.ok;
    final browsers = _browsers;

    return NovaDialogShell(
      width: 640,
      height: 580,
      title: l10n.dialogBrowserSetupTitle,
      leading: const CategoryIconTile(
        category: 'Documents',
        icon: Symbols.extension_rounded,
      ),
      bodyPadding: EdgeInsets.zero,
      errorText: _errorText,
      body: Scrollbar(
        controller: _scrollCtrl,
        thumbVisibility: true,
        child: ListView(
          controller: _scrollCtrl,
          padding: const EdgeInsets.all(NovaSpace.s24),
          children: <Widget>[
            Text(
              l10n.dialogBrowserSetupSubtitle,
              style: NovaType.style(
                size: NovaType.body,
                color: nova.textSecondary,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            if (showHostWarning) ...<Widget>[
              HostMissingWarningRow(
                repairing: _repairingHost,
                onRepair: _handleRepairHost,
              ),
              const SizedBox(height: NovaSpace.s16),
            ],
            if (_statusNotice != null) ...<Widget>[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: NovaSpace.s12,
                  vertical: NovaSpace.s8,
                ),
                decoration: BoxDecoration(
                  color: nova.statusDone.withValues(alpha: 0.12),
                  borderRadius: NovaRadius.smallBorder,
                  border: Border.all(
                    color: nova.statusDone.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Symbols.check_circle_rounded,
                      size: NovaDimens.iconTable,
                      color: nova.statusDone,
                    ),
                    const SizedBox(width: NovaSpace.s8),
                    Expanded(
                      child: Text(
                        _statusNotice!,
                        style: NovaType.style(
                          size: NovaType.caption,
                          weight: NovaType.medium,
                          color: nova.statusDone,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: NovaSpace.s16),
            ],
            if (browsers == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: NovaSpace.s32),
                child: Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            else if (browsers.isEmpty)
              NovaSectionCard(
                child: Row(
                  children: <Widget>[
                    Icon(
                      Symbols.public_off_rounded,
                      size: NovaDimens.iconToolbar,
                      color: nova.textMuted,
                    ),
                    const SizedBox(width: NovaSpace.s12),
                    Expanded(
                      child: Text(
                        l10n.browserNoneDetected,
                        style: NovaType.style(
                          size: NovaType.tableBody,
                          color: nova.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              for (var i = 0; i < browsers.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: NovaSpace.s12),
                BrowserIntegrationCard(
                  browser: browsers[i],
                  presence: presenceByBrowser[browsers[i].id] ??
                      (browsers[i].id == 'chromium'
                          ? presenceByBrowser['chrome']
                          : null),
                  expanded: _expandedIds.contains(browsers[i].id),
                  extensionDir: _extensionDir,
                  testDownloadUrl: widget.testDownloadUrl,
                  onToggleExpanded: () {
                    setState(() {
                      if (!_expandedIds.remove(browsers[i].id)) {
                        _expandedIds.add(browsers[i].id);
                      }
                    });
                  },
                  onOpenStore: () =>
                      _openBrowserUrl(browsers[i], browsers[i].storeUrl),
                  onOpenExtensionsPage: () => _openBrowserUrl(
                    browsers[i],
                    browsers[i].extensionsPageUrl,
                  ),
                  onCopyExtensionPath: _copyExtensionPath,
                  onOpenExtensionFolder: _openExtensionFolder,
                  onTestDownload: widget.testDownloadUrl.trim().isEmpty
                      ? null
                      : () => _openBrowserUrl(
                            browsers[i],
                            widget.testDownloadUrl,
                          ),
                ),
              ],
          ],
        ),
      ),
      actions: <Widget>[
        if (widget.showDismissActions) ...<Widget>[
          TextButton(
            onPressed: _handleRemindLater,
            child: Text(l10n.btnRemindMeLater),
          ),
          TextButton(
            onPressed: _handleDontShowAgain,
            child: Text(l10n.btnDontShowAgain),
          ),
        ],
        FilledButton(
          onPressed: () => Navigator.of(context).pop(BrowserSetupAction.done),
          child: Text(l10n.btnDone),
        ),
      ],
    );
  }
}

/// Warning strip shown when `nmhost` native messaging registry keys are missing
/// or broken, offering a one-click Repair action.
class HostMissingWarningRow extends StatelessWidget {
  const HostMissingWarningRow({
    super.key,
    required this.repairing,
    required this.onRepair,
  });

  final bool repairing;
  final VoidCallback onRepair;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s12,
        vertical: NovaSpace.s12,
      ),
      decoration: BoxDecoration(
        color: nova.statusWarning.withValues(alpha: 0.12),
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(color: nova.statusWarning.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Symbols.warning_rounded,
            size: NovaDimens.iconTable,
            color: nova.statusWarning,
          ),
          const SizedBox(width: NovaSpace.s12),
          Expanded(
            child: Text(
              l10n.browserHostMissingWarning,
              style: NovaType.style(
                size: NovaType.tableBody,
                weight: NovaType.medium,
                color: nova.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: NovaSpace.s12),
          OutlinedButton(
            onPressed: repairing ? null : onRepair,
            child: Text(
              repairing ? l10n.btnRepairingHost : l10n.btnRepairHost,
            ),
          ),
        ],
      ),
    );
  }
}

/// Reusable per-browser card showing generic Material Symbol icon, browser name,
/// live Connected / Not added chip, Test button, Store or "Set up manually" CTA,
/// and the expandable 4-step manual installation guide with live waiting indicator.
class BrowserIntegrationCard extends StatelessWidget {
  const BrowserIntegrationCard({
    super.key,
    required this.browser,
    required this.presence,
    required this.expanded,
    required this.extensionDir,
    required this.testDownloadUrl,
    required this.onToggleExpanded,
    required this.onOpenStore,
    required this.onOpenExtensionsPage,
    required this.onCopyExtensionPath,
    required this.onOpenExtensionFolder,
    this.onTestDownload,
  });

  final DetectedBrowser browser;
  final ExtensionPresence? presence;
  final bool expanded;
  final String extensionDir;
  final String testDownloadUrl;
  final VoidCallback onToggleExpanded;
  final VoidCallback onOpenStore;
  final VoidCallback onOpenExtensionsPage;
  final VoidCallback onCopyExtensionPath;
  final VoidCallback onOpenExtensionFolder;
  final VoidCallback? onTestDownload;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final connected = presence?.connected == true;

    final chipColor = connected ? nova.statusDone : nova.textMuted;
    final chipBg = connected
        ? nova.statusDone.withValues(alpha: 0.14)
        : scheme.surfaceContainerHighest.withValues(alpha: 0.75);

    var stepNum = 1;
    final step1Num = stepNum++;
    final step2Num = browser.isFirefox ? null : stepNum++;
    final step3Num = stepNum++;
    final step4Num = stepNum++;

    return NovaSectionCard(
      padding: const EdgeInsets.all(NovaSpace.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: NovaRadius.smallBorder,
                  border: Border.all(color: scheme.outlineVariant),
                ),
                alignment: Alignment.center,
                child: Icon(
                  browser.icon,
                  size: NovaDimens.iconToolbar,
                  color: connected ? scheme.primary : nova.textSecondary,
                ),
              ),
              const SizedBox(width: NovaSpace.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      browser.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NovaType.style(
                        size: NovaType.body,
                        weight: NovaType.semiBold,
                        color: nova.textPrimary,
                      ),
                    ),
                    const SizedBox(height: NovaSpace.s4),
                    Wrap(
                      spacing: NovaSpace.s8,
                      runSpacing: NovaSpace.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: NovaSpace.s8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: chipBg,
                            borderRadius: NovaRadius.smallBorder,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: chipColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: NovaSpace.s4),
                              Text(
                                connected
                                    ? l10n.browserStatusConnected
                                    : l10n.browserStatusNotAdded,
                                style: NovaType.style(
                                  size: NovaType.caption,
                                  weight: NovaType.medium,
                                  color: chipColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (connected &&
                            (presence?.version ?? '').isNotEmpty)
                          Text(
                            'v${presence!.version}',
                            style: NovaType.style(
                              size: NovaType.caption,
                              color: nova.textMuted,
                              tabularFigures: true,
                            ),
                          ),
                      ],
                    ),
                    if (browser.isSandboxed) ...<Widget>[
                      const SizedBox(height: NovaSpace.s4),
                      Text(
                        l10n.linuxBrowserSandboxedNote(browser.sandboxKind!),
                        style: NovaType.style(
                          size: NovaType.caption,
                          color: nova.statusWarning,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              if (connected) ...<Widget>[
                Tooltip(
                  message: onTestDownload == null
                      ? l10n.tooltipTestDownloadDisabled
                      : l10n.btnTestBrowser,
                  child: OutlinedButton(
                    onPressed: onTestDownload,
                    child: Text(l10n.btnTestBrowser),
                  ),
                ),
                const SizedBox(width: NovaSpace.s8),
              ],
              if (browser.hasStoreUrl)
                FilledButton(
                  onPressed: onOpenStore,
                  child: Text(l10n.btnAddToBrowser(browser.displayName)),
                )
              else
                OutlinedButton(
                  onPressed: onToggleExpanded,
                  child: Text(
                    expanded ? l10n.btnHideSteps : l10n.btnSetUpManually,
                  ),
                ),
            ],
          ),
          AnimatedCrossFade(
            duration: NovaMotion.standard,
            sizeCurve: NovaMotion.curve,
            crossFadeState:
                expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: NovaSpace.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const Divider(height: 1),
                  const SizedBox(height: NovaSpace.s12),
                  // Step 1: Open extensions page
                  _GuideStepRow(
                    number: step1Num,
                    child: Wrap(
                      spacing: NovaSpace.s8,
                      runSpacing: NovaSpace.s8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        OutlinedButton.icon(
                          onPressed: onOpenExtensionsPage,
                          icon: const Icon(
                            Symbols.open_in_new_rounded,
                            size: NovaDimens.iconTable,
                          ),
                          label: Text(l10n.btnOpenExtensionsPage),
                        ),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            browser.extensionsPageUrl,
                            style: NovaType.style(
                              size: NovaType.caption,
                              color: nova.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Step 2: Turn on Developer mode (Chromium only; skipped for Firefox)
                  if (step2Num != null) ...<Widget>[
                    const SizedBox(height: NovaSpace.s12),
                    _GuideStepRow(
                      number: step2Num,
                      child: Text(
                        l10n.browserStepTurnOnDevMode,
                        style: NovaType.style(
                          size: NovaType.tableBody,
                          color: nova.textPrimary,
                        ),
                      ),
                    ),
                  ],
                  // Step 3: Copy path + Open folder + Load instructions
                  const SizedBox(height: NovaSpace.s12),
                  _GuideStepRow(
                    number: step3Num,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          browser.isFirefox
                              ? l10n.browserStepLoadTemporary
                              : l10n.browserStepLoadUnpacked,
                          style: NovaType.style(
                            size: NovaType.tableBody,
                            color: nova.textPrimary,
                          ),
                        ),
                        const SizedBox(height: NovaSpace.s8),
                        Wrap(
                          spacing: NovaSpace.s8,
                          runSpacing: NovaSpace.s8,
                          children: <Widget>[
                            OutlinedButton.icon(
                              onPressed: onCopyExtensionPath,
                              icon: const Icon(
                                Symbols.content_copy_rounded,
                                size: NovaDimens.iconTable,
                              ),
                              label: Text(l10n.btnCopyExtensionPath),
                            ),
                            OutlinedButton.icon(
                              onPressed: onOpenExtensionFolder,
                              icon: const Icon(
                                Symbols.folder_open_rounded,
                                size: NovaDimens.iconTable,
                              ),
                              label: Text(l10n.btnOpenExtensionFolder),
                            ),
                          ],
                        ),
                        const SizedBox(height: NovaSpace.s4),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: SelectableText(
                            extensionDir,
                            style: NovaType.style(
                              size: NovaType.caption,
                              color: nova.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Step 4: Live waiting / connected status line
                  const SizedBox(height: NovaSpace.s12),
                  _GuideStepRow(
                    number: step4Num,
                    child: connected
                        ? Row(
                            children: <Widget>[
                              Icon(
                                Symbols.check_circle_rounded,
                                size: NovaDimens.iconTable,
                                color: nova.statusDone,
                              ),
                              const SizedBox(width: NovaSpace.s8),
                              Expanded(
                                child: Text(
                                  l10n.browserConnectedTryDownload,
                                  style: NovaType.style(
                                    size: NovaType.tableBody,
                                    weight: NovaType.medium,
                                    color: nova.statusDone,
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: <Widget>[
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              const SizedBox(width: NovaSpace.s8),
                              Expanded(
                                child: Text(
                                  l10n.browserWaitingForExtension,
                                  style: NovaType.style(
                                    size: NovaType.tableBody,
                                    color: nova.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GuideStepRow extends StatelessWidget {
  const _GuideStepRow({
    required this.number,
    required this.child,
  });

  final int number;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            '$number',
            style: NovaType.style(
              size: NovaType.caption,
              weight: NovaType.semiBold,
              color: scheme.onSecondaryContainer,
              tabularFigures: true,
            ),
          ),
        ),
        const SizedBox(width: NovaSpace.s12),
        Expanded(child: child),
      ],
    );
  }
}
