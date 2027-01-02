/// Five-section Options dialog with vertical NavigationRail-style sidebar,
/// scrollable `surfaceContainerLow` card groups with helper text, visible
/// scrollbars, Material Symbols dropdown chevrons, and instant theme/language preview.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/platform_linux.dart';
import '../../core/theme.dart';
import '../../core/timeline_trace.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../browser/browser_detector.dart';
import '../browser/browser_setup_dialog.dart';
import '../downloads/downloads_provider.dart';
import '../language/language_picker_dialog.dart';
import '../video/video_tools_panel.dart';

/// Modal Options dialog for configuring every NovaDrop daemon and UI setting.
class OptionsDialog extends ConsumerStatefulWidget {
  const OptionsDialog({
    super.key,
    this.initialTabIndex = 0,
  });

  /// Initial section index (0=General, 1=Connection, 2=File types, 3=Save to,
  /// 4=Appearance, 5=Browser, 6=Video).
  final int initialTabIndex;

  @override
  ConsumerState<OptionsDialog> createState() => _OptionsDialogState();
}

class _OptionsDialogState extends ConsumerState<OptionsDialog> {
  late int _selectedTab;
  final ScrollController _scrollCtrl = ScrollController();

  // General
  late final TextEditingController _downloadsRootCtrl;
  late bool _startWithWindows;
  bool _useCustomTitleBar = false;
  String? _assocNotice;
  bool _assocError = false;
  late bool _minimizeToTray;
  late bool _askBeforeStart;
  late bool _keepDaemonRunning;
  late bool _showProgressWindow;
  late bool _showCompletionDialog;
  late int _maxProgressWindows;
  late bool _keepProgressStandby;
  bool _showDiagnostics = false;
  late bool _timelineTraceEnabled;

  // Connection
  late int _maxConnsDefault;
  late final TextEditingController _globalSpeedCtrl;
  late final TextEditingController _perDownloadSpeedCtrl;
  late String _proxyMode;
  late final TextEditingController _proxyHostCtrl;
  late final TextEditingController _userAgentCtrl;
  late bool _torrentEnabled;
  late final TextEditingController _torrentPortCtrl;
  late final TextEditingController _torrentUploadCtrl;
  late bool _seedAfterFinish;
  late final TextEditingController _seedRatioCtrl;
  late final TextEditingController _seedMinutesCtrl;

  // File types
  late final TextEditingController _extensionsCtrl;
  late final TextEditingController _minCaptureSizeCtrl;
  late final TextEditingController _excludedHostsCtrl;

  // Save to (per-category folders)
  late final Map<String, TextEditingController> _catCtrls;

  // Appearance
  late String _theme;
  late String _language;

  // Browser
  late bool _browserCaptureEnabled;
  List<DetectedBrowser>? _detectedBrowsers;
  final Set<String> _expandedBrowsers = <String>{};
  bool _repairingHost = false;
  String? _browserNotice;

  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex.clamp(0, 6);
    final s = ref.read(downloadsProvider).settings;

    _downloadsRootCtrl = TextEditingController(text: s.downloadsRoot);
    _startWithWindows = s.startWithWindows;
    if (Platform.isLinux) {
      unawaited(() async {
        final v = await loadUseCustomTitleBarPref();
        if (mounted) setState(() => _useCustomTitleBar = v);
      }());
    }
    _minimizeToTray = s.minimizeToTray;
    _askBeforeStart = s.askBeforeStart;
    _keepDaemonRunning = s.keepDaemonRunning;
    _showProgressWindow = s.showProgressWindow;
    _showCompletionDialog = s.showCompletionDialog;
    _maxProgressWindows = s.maxProgressWindows.clamp(1, 10);
    _keepProgressStandby = s.keepProgressStandby;
    _timelineTraceEnabled = TimelineTrace.enabled;
    _showDiagnostics = _timelineTraceEnabled;

    _maxConnsDefault = s.maxConnsDefault.clamp(1, 16);
    _globalSpeedCtrl = TextEditingController(
      text: s.globalSpeedLimit > 0 ? '${s.globalSpeedLimit ~/ 1024}' : '0',
    );
    _perDownloadSpeedCtrl = TextEditingController(
      text: s.perDownloadLimit > 0 ? '${s.perDownloadLimit ~/ 1024}' : '0',
    );

    final rawProxy = s.proxy.trim();
    if (rawProxy == 'none' || rawProxy == 'system') {
      _proxyMode = rawProxy;
      _proxyHostCtrl = TextEditingController();
    } else {
      _proxyMode = 'custom';
      _proxyHostCtrl = TextEditingController(text: rawProxy);
    }
    _userAgentCtrl = TextEditingController(text: s.userAgent);
    _torrentEnabled = s.torrentEnabled;
    _torrentPortCtrl = TextEditingController(text: '${s.torrentListenPort}');
    _torrentUploadCtrl = TextEditingController(
      text: s.torrentUploadLimit > 0 ? '${s.torrentUploadLimit ~/ 1024}' : '0',
    );
    _seedAfterFinish = s.seedAfterFinish;
    _seedRatioCtrl = TextEditingController(text: '${s.seedRatioLimit}');
    _seedMinutesCtrl = TextEditingController(text: '${s.seedMinutesLimit}');

    _extensionsCtrl =
        TextEditingController(text: s.captureExtensions.join(', '));
    _minCaptureSizeCtrl = TextEditingController(text: '${s.minCaptureSizeKB}');
    _excludedHostsCtrl =
        TextEditingController(text: s.captureExcludedHosts.join('\n'));

    _catCtrls = <String, TextEditingController>{
      for (final cat in kDownloadCategories)
        cat: TextEditingController(text: s.categoryDirs[cat] ?? ''),
    };

    _theme = s.theme;
    _language = normalizeLanguageCode(s.language);
    _browserCaptureEnabled = s.browserCaptureEnabled;
    unawaited(_loadBrowsers());
  }

  Future<void> _loadBrowsers() async {
    final found = await detectInstalledBrowsers();
    if (mounted) {
      setState(() => _detectedBrowsers = found);
    }
    unawaited(ref.read(downloadsProvider.notifier).refreshBrowserStatus());
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    _downloadsRootCtrl.dispose();
    _globalSpeedCtrl.dispose();
    _perDownloadSpeedCtrl.dispose();
    _proxyHostCtrl.dispose();
    _userAgentCtrl.dispose();
    _torrentPortCtrl.dispose();
    _torrentUploadCtrl.dispose();
    _seedRatioCtrl.dispose();
    _seedMinutesCtrl.dispose();
    _extensionsCtrl.dispose();
    _minCaptureSizeCtrl.dispose();
    _excludedHostsCtrl.dispose();
    for (final ctrl in _catCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  Future<void> _pickFolder(TextEditingController ctrl) async {
    final l10n = AppLocalizations.of(context)!;
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.dialogSelectFolder,
      initialDirectory: ctrl.text.trim().isEmpty ? null : ctrl.text.trim(),
    );
    if (dir != null && dir.isNotEmpty && mounted) {
      setState(() => ctrl.text = dir);
    }
  }

  static const String kWindowsRunKeyPath =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';
  static const String kWindowsRunValueName = 'NovaDrop';

  Future<void> _syncWindowsStartupRegistry(bool enable) async {
    if (!Platform.isWindows) return;
    try {
      if (enable) {
        final exe = Platform.resolvedExecutable;
        await Process.run('reg', <String>[
          'add',
          kWindowsRunKeyPath,
          '/v',
          kWindowsRunValueName,
          '/t',
          'REG_SZ',
          '/d',
          '"$exe" --minimized',
          '/f',
        ]);
      } else {
        await Process.run('reg', <String>[
          'delete',
          kWindowsRunKeyPath,
          '/v',
          kWindowsRunValueName,
          '/f',
        ]);
      }
    } catch (_) {
      // Non-fatal if restricted by policy.
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final globalKB = int.tryParse(_globalSpeedCtrl.text.trim()) ?? 0;
      final perDlKB = int.tryParse(_perDownloadSpeedCtrl.text.trim()) ?? 0;
      final minCapKB = int.tryParse(_minCaptureSizeCtrl.text.trim()) ?? 512;
      final torrentPort = int.tryParse(_torrentPortCtrl.text.trim()) ?? 0;
      final torrentUpKB = int.tryParse(_torrentUploadCtrl.text.trim()) ?? 0;
      final seedRatio = double.tryParse(_seedRatioCtrl.text.trim()) ?? 1.0;
      final seedMins = int.tryParse(_seedMinutesCtrl.text.trim()) ?? 0;

      final exts = _extensionsCtrl.text
          .split(RegExp(r'[\s,;]+'))
          .map((e) => e.trim().replaceFirst(RegExp(r'^\.'), '').toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList(growable: false);

      final excluded = _excludedHostsCtrl.text
          .split(RegExp(r'[\r\n,;]+'))
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList(growable: false);

      final catDirs = <String, String>{};
      for (final entry in _catCtrls.entries) {
        final v = entry.value.text.trim();
        if (v.isNotEmpty) {
          catDirs[entry.key] = v;
        }
      }

      final proxyValue = _proxyMode == 'custom'
          ? (_proxyHostCtrl.text.trim().isEmpty
              ? 'system'
              : _proxyHostCtrl.text.trim())
          : _proxyMode;

      await ref.read(downloadsProvider.notifier).updateSettings(
        <String, dynamic>{
          'downloadsRoot': _downloadsRootCtrl.text.trim(),
          'browserCaptureEnabled': _browserCaptureEnabled,
          'startWithWindows': _startWithWindows,
          'minimizeToTray': _minimizeToTray,
          'askBeforeStart': _askBeforeStart,
          'keepDaemonRunning': _keepDaemonRunning,
          'showProgressWindow': _showProgressWindow,
          'showCompletionDialog': _showCompletionDialog,
          'maxProgressWindows': _maxProgressWindows,
          'keepProgressStandby': _keepProgressStandby,
          'maxConnsDefault': _maxConnsDefault,
          'globalSpeedLimit': globalKB > 0 ? globalKB * 1024 : 0,
          'perDownloadLimit': perDlKB > 0 ? perDlKB * 1024 : 0,
          'proxy': proxyValue,
          'userAgent': _userAgentCtrl.text.trim(),
          'captureExtensions': exts,
          'minCaptureSizeKB': minCapKB < 0 ? 0 : minCapKB,
          'captureExcludedHosts': excluded,
          'categoryDirs': catDirs,
          'theme': _theme,
          'language': _language,
          'torrentEnabled': _torrentEnabled,
          'torrentListenPort': torrentPort.clamp(0, 65535),
          'torrentUploadLimit': torrentUpKB > 0 ? torrentUpKB * 1024 : 0,
          'seedAfterFinish': _seedAfterFinish,
          'seedRatioLimit': seedRatio < 0 ? 0.0 : seedRatio,
          'seedMinutesLimit': seedMins < 0 ? 0 : seedMins,
        },
      );

      if (Platform.isWindows) {
        await _syncWindowsStartupRegistry(_startWithWindows);
      } else if (Platform.isLinux) {
        await syncLinuxAutostart(_startWithWindows);
        await saveUseCustomTitleBarPref(_useCustomTitleBar);
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  InputDecoration _fieldDecoration({
    required String label,
    String? hint,
    bool multiline = false,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      alignLabelWithHint: multiline,
      floatingLabelBehavior: FloatingLabelBehavior.always,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s12,
        vertical: 11,
      ),
    );
  }

  TextStyle _inputTextStyle(NovaColors nova) => NovaType.style(
        size: NovaType.tableBody,
        color: nova.textPrimary,
      );

  Widget _dropdownIcon(NovaColors nova) => Icon(
        Symbols.keyboard_arrow_down_rounded,
        size: NovaDimens.iconTable,
        color: nova.textSecondary,
      );

  Widget _scrollableTab(List<Widget> children) {
    return Scrollbar(
      controller: _scrollCtrl,
      thumbVisibility: true,
      child: ListView(
        controller: _scrollCtrl,
        padding: const EdgeInsets.all(NovaSpace.s24),
        children: children,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final tabs = <(IconData, String)>[
      (Symbols.tune_rounded, l10n.tabGeneral),
      (Symbols.lan_rounded, l10n.tabConnection),
      (Symbols.description_rounded, l10n.tabFileTypes),
      (Symbols.folder_open_rounded, l10n.tabSaveTo),
      (Symbols.palette_rounded, l10n.tabAppearance),
      (Symbols.extension_rounded, l10n.tabBrowser),
      (Symbols.smart_display_rounded, l10n.tabVideo),
    ];

    return NovaDialogShell(
      width: 680,
      height: 560,
      title: l10n.dialogOptionsTitle,
      bodyPadding: EdgeInsets.zero,
      errorText: _error,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Vertical NavigationRail-style left tab list
          Container(
            width: 168,
            color: scheme.surfaceContainerLow,
            padding: const EdgeInsets.all(NovaSpace.s12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < tabs.length; i++)
                  _OptionsRailItem(
                    icon: tabs[i].$1,
                    label: tabs[i].$2,
                    selected: _selectedTab == i,
                    onTap: () {
                      setState(() => _selectedTab = i);
                      if (_scrollCtrl.hasClients) {
                        _scrollCtrl.jumpTo(0);
                      }
                    },
                  ),
              ],
            ),
          ),
          Container(width: 1, color: scheme.outlineVariant),
          // Right scrollable card groups
          Expanded(
            child: AnimatedSwitcher(
              duration: NovaMotion.standard,
              switchInCurve: NovaMotion.curve,
              switchOutCurve: NovaMotion.curve,
              child: KeyedSubtree(
                key: ValueKey<int>(_selectedTab),
                child: switch (_selectedTab) {
                  0 => _buildGeneralTab(l10n, nova),
                  1 => _buildConnectionTab(l10n, nova),
                  2 => _buildFileTypesTab(l10n, nova),
                  3 => _buildSaveToTab(l10n, nova),
                  4 => _buildAppearanceTab(l10n, nova, scheme),
                  5 => _buildBrowserTab(l10n, nova),
                  _ => _buildVideoTab(l10n),
                },
              ),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.btnCancel),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(l10n.btnSave),
        ),
      ],
    );
  }

  Widget _buildGeneralTab(AppLocalizations l10n, NovaColors nova) {
    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardStorageTitle,
        subtitle: l10n.optCardStorageSubtitle,
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _downloadsRootCtrl,
                textDirection: TextDirection.ltr,
                style: _inputTextStyle(nova),
                decoration: _fieldDecoration(
                  label: l10n.labelDefaultDownloadsFolder,
                ),
              ),
            ),
            const SizedBox(width: NovaSpace.s8),
            OutlinedButton(
              onPressed: () => _pickFolder(_downloadsRootCtrl),
              child: Text(l10n.btnBrowse),
            ),
          ],
        ),
      ),
      const SizedBox(height: NovaSpace.s16),
      NovaSectionCard(
        title: l10n.optCardBehaviorTitle,
        subtitle: l10n.optCardBehaviorSubtitle,
        child: Column(
          children: <Widget>[
            _OptionCheckRow(
              value: _startWithWindows,
              label: Platform.isLinux
                  ? l10n.optStartAtLogin
                  : l10n.optStartWithWindows,
              onChanged: (v) => setState(() => _startWithWindows = v),
            ),
            if (Platform.isLinux) ...<Widget>[
              const Divider(height: 1),
              _OptionCheckRow(
                value: _useCustomTitleBar,
                label: l10n.optUseCustomTitleBar,
                onChanged: (v) => setState(() => _useCustomTitleBar = v),
              ),
            ],
            const Divider(height: 1),
            _OptionCheckRow(
              value: _minimizeToTray,
              label: l10n.optMinimizeToTray,
              onChanged: (v) => setState(() => _minimizeToTray = v),
            ),
            const Divider(height: 1),
            _OptionCheckRow(
              value: _askBeforeStart,
              label: l10n.optAskBeforeStart,
              onChanged: (v) => setState(() => _askBeforeStart = v),
            ),
            const Divider(height: 1),
            _OptionCheckRow(
              value: _keepDaemonRunning,
              label: l10n.optKeepDaemonRunning,
              onChanged: (v) => setState(() => _keepDaemonRunning = v),
            ),
            const Divider(height: 1),
            _OptionCheckRow(
              value: _showProgressWindow,
              label: l10n.optShowProgressWindow,
              onChanged: (v) => setState(() => _showProgressWindow = v),
            ),
            const Divider(height: 1),
            _OptionCheckRow(
              value: _showCompletionDialog,
              label: l10n.optShowCompletionDialog,
              onChanged: (v) => setState(() => _showCompletionDialog = v),
            ),
            const Divider(height: 1),
            _OptionCheckRow(
              value: _keepProgressStandby,
              label: l10n.optKeepProgressStandby,
              onChanged: (v) => setState(() => _keepProgressStandby = v),
            ),
            const SizedBox(height: NovaSpace.s12),
            DropdownButtonFormField<int>(
              initialValue: _maxProgressWindows,
              isExpanded: true,
              icon: _dropdownIcon(nova),
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optMaxProgressWindows,
              ),
              items: List<DropdownMenuItem<int>>.generate(
                10,
                (i) => DropdownMenuItem<int>(
                  value: i + 1,
                  child: Text('${i + 1}'),
                ),
              ),
              onChanged: (v) {
                if (v != null) setState(() => _maxProgressWindows = v);
              },
            ),
            if (_showDiagnostics) ...<Widget>[
              const SizedBox(height: NovaSpace.s8),
              const Divider(height: 1),
              _OptionCheckRow(
                value: _timelineTraceEnabled,
                label: 'Diagnostic timeline trace (timeline.log)',
                onChanged: (v) {
                  setState(() => _timelineTraceEnabled = v);
                  TimelineTrace.setEnabled(v);
                },
              ),
            ] else
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onDoubleTap: () => setState(() => _showDiagnostics = true),
                child: const SizedBox(height: 8, width: double.infinity),
              ),
          ],
        ),
      ),
    ]);
  }

  Widget _buildConnectionTab(AppLocalizations l10n, NovaColors nova) {
    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardSpeedTitle,
        subtitle: l10n.optCardSpeedSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DropdownButtonFormField<int>(
              initialValue: _maxConnsDefault,
              isExpanded: true,
              icon: _dropdownIcon(nova),
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optDefaultMaxConns.replaceAll(':', ''),
              ),
              items: List<DropdownMenuItem<int>>.generate(
                16,
                (i) => DropdownMenuItem<int>(
                  value: i + 1,
                  child: Text('${i + 1}'),
                ),
              ),
              onChanged: (v) {
                if (v != null) setState(() => _maxConnsDefault = v);
              },
            ),
            const SizedBox(height: NovaSpace.s12),
            TextField(
              controller: _globalSpeedCtrl,
              keyboardType: TextInputType.number,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optGlobalSpeedLimit,
              ),
            ),
            const SizedBox(height: NovaSpace.s12),
            TextField(
              controller: _perDownloadSpeedCtrl,
              keyboardType: TextInputType.number,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optPerDownloadLimit,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: NovaSpace.s16),
      NovaSectionCard(
        title: l10n.optCardNetworkTitle,
        subtitle: l10n.optCardNetworkSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DropdownButtonFormField<String>(
              initialValue: _proxyMode,
              isExpanded: true,
              icon: _dropdownIcon(nova),
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(label: l10n.labelProxy),
              items: <DropdownMenuItem<String>>[
                DropdownMenuItem(value: 'none', child: Text(l10n.proxyNone)),
                DropdownMenuItem(
                  value: 'system',
                  child: Text(l10n.proxySystem),
                ),
                DropdownMenuItem(
                  value: 'custom',
                  child: Text(l10n.proxyCustom),
                ),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _proxyMode = v);
              },
            ),
            if (_proxyMode == 'custom') ...<Widget>[
              const SizedBox(height: NovaSpace.s12),
              TextField(
                controller: _proxyHostCtrl,
                textDirection: TextDirection.ltr,
                style: _inputTextStyle(nova),
                decoration: _fieldDecoration(
                  label: l10n.labelProxyAddress,
                  hint: '127.0.0.1:8080',
                ),
              ),
            ],
            const SizedBox(height: NovaSpace.s12),
            TextField(
              controller: _userAgentCtrl,
              textDirection: TextDirection.ltr,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.labelDefaultUserAgent,
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: NovaSpace.s16),
      NovaSectionCard(
        title: l10n.sectionBitTorrent,
        subtitle: l10n.optCardTorrentSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _OptionCheckRow(
              value: _torrentEnabled,
              label: l10n.optTorrentEnabled,
              onChanged: (v) => setState(() => _torrentEnabled = v),
            ),
            if (Platform.isLinux) ...<Widget>[
              const SizedBox(height: NovaSpace.s8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final ok = await registerLinuxMimeHandlers();
                    if (!mounted) return;
                    setState(() {
                      _assocError = !ok;
                      _assocNotice = ok
                          ? l10n.optAssociateSuccess
                          : l10n.optAssociateFailed;
                    });
                  },
                  icon: const Icon(Symbols.link_rounded, size: 16),
                  label: Text(l10n.optAssociateMagnetTorrent),
                ),
              ),
              if (_assocNotice != null) ...<Widget>[
                const SizedBox(height: NovaSpace.s4),
                Text(
                  _assocNotice!,
                  style: NovaType.style(
                    size: NovaType.caption,
                    color: _assocError ? nova.statusError : nova.statusDone,
                  ),
                ),
              ],
            ],
            const SizedBox(height: NovaSpace.s12),
            TextField(
              controller: _torrentPortCtrl,
              keyboardType: TextInputType.number,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optTorrentListenPort,
              ),
            ),
            const SizedBox(height: NovaSpace.s12),
            TextField(
              controller: _torrentUploadCtrl,
              keyboardType: TextInputType.number,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optTorrentUploadLimit,
              ),
            ),
            const SizedBox(height: NovaSpace.s12),
            _OptionCheckRow(
              value: _seedAfterFinish,
              label: l10n.optSeedAfterFinish,
              onChanged: (v) => setState(() => _seedAfterFinish = v),
            ),
            if (_seedAfterFinish) ...<Widget>[
              const SizedBox(height: NovaSpace.s12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _seedRatioCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(nova),
                      decoration: _fieldDecoration(
                        label: l10n.optStopAtRatio,
                      ),
                    ),
                  ),
                  const SizedBox(width: NovaSpace.s12),
                  Expanded(
                    child: TextField(
                      controller: _seedMinutesCtrl,
                      keyboardType: TextInputType.number,
                      style: _inputTextStyle(nova),
                      decoration: _fieldDecoration(
                        label: l10n.optStopAfterMinutes,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ]);
  }

  Widget _buildFileTypesTab(AppLocalizations l10n, NovaColors nova) {
    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardCaptureTitle,
        subtitle: l10n.optCardCaptureSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _extensionsCtrl,
              minLines: 1,
              maxLines: 2,
              textDirection: TextDirection.ltr,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optCapturedExtensions,
                hint: 'zip, rar, 7z, pdf, mp4, exe',
                multiline: true,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            TextField(
              controller: _minCaptureSizeCtrl,
              keyboardType: TextInputType.number,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optMinCaptureSize,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            TextField(
              controller: _excludedHostsCtrl,
              minLines: 4,
              maxLines: 5,
              textDirection: TextDirection.ltr,
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(
                label: l10n.optExcludedHosts,
                hint: 'localhost\nintranet.example.com',
                multiline: true,
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _buildSaveToTab(AppLocalizations l10n, NovaColors nova) {
    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardSaveToTitle,
        subtitle: l10n.optCardSaveToSubtitle,
        child: Column(
          children: <Widget>[
            for (var i = 0; i < kDownloadCategories.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: NovaSpace.s12),
              Row(
                children: <Widget>[
                  CategoryIconTile(
                    category: kDownloadCategories[i],
                    icon: iconForCategory(kDownloadCategories[i]),
                    size: 32,
                    iconSize: 16,
                  ),
                  const SizedBox(width: NovaSpace.s12),
                  Expanded(
                    child: TextField(
                      controller: _catCtrls[kDownloadCategories[i]],
                      textDirection: TextDirection.ltr,
                      style: _inputTextStyle(nova),
                      decoration: _fieldDecoration(
                        label: formatCategoryLabel(
                          kDownloadCategories[i],
                          l10n,
                        ),
                        hint: l10n.hintDefaultCategoryFolder(
                          formatCategoryLabel(kDownloadCategories[i], l10n),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: NovaSpace.s8),
                  OutlinedButton(
                    onPressed: () =>
                        _pickFolder(_catCtrls[kDownloadCategories[i]]!),
                    child: Text(l10n.btnBrowse),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ]);
  }

  Widget _buildAppearanceTab(
    AppLocalizations l10n,
    NovaColors nova,
    ColorScheme scheme,
  ) {
    final themeChoices = <(String, String, IconData)>[
      ('system', l10n.themeFollowSystem, Symbols.desktop_windows_rounded),
      ('light', l10n.themeLight, Symbols.light_mode_rounded),
      ('dark', l10n.themeDark, Symbols.dark_mode_rounded),
    ];

    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.menuTheme,
        subtitle: l10n.optCardAppearanceSubtitle,
        child: Row(
          children: <Widget>[
            for (var i = 0; i < themeChoices.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: NovaSpace.s8),
              Expanded(
                child: _ThemeChoiceTile(
                  icon: themeChoices[i].$3,
                  label: themeChoices[i].$2,
                  selected: _theme == themeChoices[i].$1,
                  onTap: () => setState(() => _theme = themeChoices[i].$1),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: NovaSpace.s16),
      NovaSectionCard(
        title: l10n.menuLanguage,
        subtitle: l10n.dialogLanguagePickerSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            DropdownButtonFormField<String>(
              initialValue: _language,
              isExpanded: true,
              icon: _dropdownIcon(nova),
              style: _inputTextStyle(nova),
              decoration: _fieldDecoration(label: l10n.menuLanguage),
              items: kSupportedLanguages
                  .map(
                    (lang) => DropdownMenuItem<String>(
                      value: lang.code,
                      child: Text(
                        lang.displayLabel,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(growable: false),
              onChanged: (v) {
                if (v == null) return;
                setState(() => _language = v);
                ref
                    .read(downloadsProvider.notifier)
                    .updateSettings(<String, dynamic>{'language': v});
              },
            ),
            const SizedBox(height: NovaSpace.s12),
            Text(
              l10n.langMachineNote,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textMuted,
              ),
            ),
          ],
        ),
      ),
    ]);
  }

  Widget _buildBrowserTab(AppLocalizations l10n, NovaColors nova) {
    final state = ref.watch(downloadsProvider);
    final presenceByBrowser = <String, ExtensionPresence>{
      for (final p in state.extensionStatuses) p.browser: p,
    };
    final hostStatus = state.hostStatus;
    final showHostWarning = hostStatus != null && !hostStatus.ok;
    final browsers = _detectedBrowsers;
    final extDir = resolveExtensionDirectory();

    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardBrowserCaptureTitle,
        subtitle: l10n.optCardBrowserCaptureSubtitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.optBrowserCaptureEnabled,
                    style: NovaType.style(
                      size: NovaType.tableBody,
                      weight: NovaType.medium,
                      color: nova.textPrimary,
                    ),
                  ),
                ),
                Switch(
                  value: _browserCaptureEnabled,
                  onChanged: (v) {
                    setState(() => _browserCaptureEnabled = v);
                    unawaited(
                      ref.read(downloadsProvider.notifier).updateSettings(
                        <String, dynamic>{'browserCaptureEnabled': v},
                      ),
                    );
                  },
                ),
              ],
            ),
            const SizedBox(height: NovaSpace.s8),
            const Divider(height: 1),
            const SizedBox(height: NovaSpace.s8),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.optBrowserRulesLink,
                    style: NovaType.style(
                      size: NovaType.caption,
                      color: nova.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: NovaSpace.s8),
                TextButton(
                  onPressed: () {
                    setState(() => _selectedTab = 2);
                    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
                  },
                  child: Text(l10n.btnOpenFileTypes),
                ),
              ],
            ),
          ],
        ),
      ),
      if (showHostWarning) ...<Widget>[
        const SizedBox(height: NovaSpace.s16),
        HostMissingWarningRow(
          repairing: _repairingHost,
          onRepair: () async {
            setState(() {
              _repairingHost = true;
              _error = null;
              _browserNotice = null;
            });
            try {
              final repaired = await ref
                  .read(downloadsProvider.notifier)
                  .repairHostRegistration();
              if (!mounted) return;
              setState(() {
                _repairingHost = false;
                if (repaired != null && repaired.ok) {
                  _browserNotice = l10n.browserHostRepaired;
                }
              });
            } catch (e) {
              if (!mounted) return;
              setState(() {
                _repairingHost = false;
                _error = e.toString();
              });
            }
          },
        ),
      ],
      if (_browserNotice != null) ...<Widget>[
        const SizedBox(height: NovaSpace.s12),
        Text(
          _browserNotice!,
          style: NovaType.style(
            size: NovaType.caption,
            weight: NovaType.medium,
            color: nova.statusDone,
          ),
        ),
      ],
      const SizedBox(height: NovaSpace.s16),
      Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.optCardBrowsersTitle,
                  style: NovaType.style(
                    size: NovaType.body,
                    weight: NovaType.semiBold,
                    color: nova.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.optCardBrowsersSubtitle,
                  style: NovaType.style(
                    size: NovaType.caption,
                    color: nova.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: NovaSpace.s8),
          OutlinedButton(
            onPressed: () {
              unawaited(
                showNovaDialog<BrowserSetupAction>(
                  context: context,
                  builder: (_) => const BrowserSetupDialog(
                    showDismissActions: false,
                  ),
                ),
              );
            },
            child: Text(l10n.btnOpenSetupGuide),
          ),
        ],
      ),
      const SizedBox(height: NovaSpace.s12),
      if (browsers == null)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: NovaSpace.s16),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        )
      else if (browsers.isEmpty)
        NovaSectionCard(
          child: Text(
            l10n.browserNoneDetected,
            style: NovaType.style(
              size: NovaType.tableBody,
              color: nova.textSecondary,
            ),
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
            expanded: _expandedBrowsers.contains(browsers[i].id),
            extensionDir: extDir,
            testDownloadUrl: kBrowserTestDownloadUrl,
            onToggleExpanded: () {
              setState(() {
                if (!_expandedBrowsers.remove(browsers[i].id)) {
                  _expandedBrowsers.add(browsers[i].id);
                }
              });
            },
            onOpenStore: () =>
                unawaited(launchBrowserUrl(browsers[i], browsers[i].storeUrl)),
            onOpenExtensionsPage: () => unawaited(
              launchBrowserUrl(browsers[i], browsers[i].extensionsPageUrl),
            ),
            onCopyExtensionPath: () async {
              await Clipboard.setData(ClipboardData(text: extDir));
              if (mounted) {
                setState(() => _browserNotice = l10n.snackExtensionPathCopied);
              }
            },
            onOpenExtensionFolder: () =>
                unawaited(openFolderInExplorer(extDir)),
            onTestDownload: kBrowserTestDownloadUrl.isEmpty
                ? null
                : () => unawaited(
                      launchBrowserUrl(browsers[i], kBrowserTestDownloadUrl),
                    ),
          ),
        ],
    ]);
  }

  Widget _buildVideoTab(AppLocalizations l10n) {
    return _scrollableTab(<Widget>[
      NovaSectionCard(
        title: l10n.optCardVideoToolsTitle,
        subtitle: l10n.optCardVideoToolsSubtitle,
        child: const VideoToolsPanel(managementMode: true),
      ),
    ]);
  }
}

class _ThemeChoiceTile extends StatelessWidget {
  const _ThemeChoiceTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    return InkWell(
      onTap: onTap,
      borderRadius: NovaRadius.cardBorder,
      child: AnimatedContainer(
        duration: NovaMotion.fast,
        curve: NovaMotion.curve,
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s12,
          vertical: NovaSpace.s12,
        ),
        decoration: BoxDecoration(
          color: selected ? scheme.secondaryContainer : scheme.surface,
          borderRadius: NovaRadius.cardBorder,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: NovaDimens.iconToolbar,
              color: selected ? scheme.primary : nova.textSecondary,
              fill: selected ? 1.0 : 0.0,
            ),
            const SizedBox(height: NovaSpace.s8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                weight: selected ? NovaType.semiBold : NovaType.medium,
                color:
                    selected ? scheme.onSecondaryContainer : nova.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionsRailItem extends StatefulWidget {
  const _OptionsRailItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_OptionsRailItem> createState() => _OptionsRailItemState();
}

class _OptionsRailItemState extends State<_OptionsRailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final bg = widget.selected
        ? scheme.secondaryContainer
        : (_hovered ? nova.rowHover : Colors.transparent);
    final fg = widget.selected
        ? scheme.onSecondaryContainer
        : nova.textPrimary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: NovaMotion.fast,
          curve: NovaMotion.curve,
          height: NovaDimens.sidebarItemHeight,
          margin: const EdgeInsets.only(bottom: NovaSpace.s4),
          padding: const EdgeInsetsDirectional.symmetric(
            horizontal: NovaSpace.s12,
          ),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: NovaRadius.smallBorder,
          ),
          child: Row(
            children: <Widget>[
              Icon(
                widget.icon,
                size: NovaDimens.iconTable,
                color: widget.selected ? scheme.primary : nova.textSecondary,
                fill: widget.selected ? 1.0 : 0.0,
              ),
              const SizedBox(width: NovaSpace.s12),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    weight: widget.selected
                        ? NovaType.semiBold
                        : NovaType.regular,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionCheckRow extends StatelessWidget {
  const _OptionCheckRow({
    required this.value,
    required this.label,
    required this.onChanged,
  });

  final bool value;
  final String label;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    return InkWell(
      borderRadius: NovaRadius.smallBorder,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: <Widget>[
            Checkbox(
              value: value,
              onChanged: (v) => onChanged(v ?? false),
            ),
            const SizedBox(width: NovaSpace.s8),
            Expanded(
              child: Text(
                label,
                style: NovaType.style(
                  size: NovaType.tableBody,
                  color: nova.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
