/// Always-on-top browser capture confirmation dialog ("Download File Info")
/// built on the unified NovaDialogShell.
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/daemon_service.dart';
import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/timeline_trace.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Optional submission callback for deterministic widget testing.
typedef CaptureSubmitCallback = Future<void> Function({
  required String url,
  required Map<String, String> headers,
  required String fileName,
  required String savePath,
  required String category,
  required String description,
  required bool startNow,
});

/// Optional settings update callback for deterministic widget testing.
typedef CaptureSettingsCallback = Future<void> Function(
  Map<String, dynamic> patch,
);

/// Compact confirmation dialog shown when a browser download is captured.
class CaptureConfirmDialog extends ConsumerStatefulWidget {
  const CaptureConfirmDialog({
    super.key,
    required this.request,
    this.onSubmit,
    this.onUpdateSettings,
    this.captureUpdates,
    this.probeTimeout = const Duration(seconds: 15),
  });

  final CaptureRequest request;
  final CaptureSubmitCallback? onSubmit;
  final CaptureSettingsCallback? onUpdateSettings;

  /// Optional stream of [CaptureUpdate] events for deterministic widget tests.
  final Stream<CaptureUpdate>? captureUpdates;

  /// Timeout waiting for `capture_update` before showing warning chip.
  final Duration probeTimeout;

  @override
  ConsumerState<CaptureConfirmDialog> createState() =>
      _CaptureConfirmDialogState();
}

String _deriveInitialCaptureFileName(CaptureRequest req) {
  final raw = req.fileName.trim();
  if (raw.isNotEmpty && raw.toLowerCase() != 'download.bin') {
    return raw;
  }
  for (final candidateUrl in <String>[req.finalUrl, req.url]) {
    final trimmed = candidateUrl.trim();
    if (trimmed.isEmpty) continue;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.path.isEmpty || uri.path.endsWith('/')) continue;
    final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segs.isNotEmpty) {
      try {
        final decoded = Uri.decodeComponent(segs.last).trim();
        if (decoded.isNotEmpty && decoded.toLowerCase() != 'download.bin') {
          return decoded;
        }
      } catch (_) {
        if (segs.last.trim().isNotEmpty) return segs.last.trim();
      }
    }
  }
  return 'download';
}

class _CaptureConfirmDialogState extends ConsumerState<CaptureConfirmDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _saveCtrl;
  late final TextEditingController _descCtrl;

  StreamSubscription<CaptureUpdate>? _updateSub;
  Timer? _probeTimer;

  late String _category;
  late int _displaySize;
  late String _displayUrl;
  bool _probing = false;
  bool _probeWarning = false;
  bool _userEditedName = false;
  bool _userEditedCategory = false;
  bool _userEditedPath = false;
  bool _dontAskForSite = false;
  bool _alwaysStartImmediately = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initialName = _deriveInitialCaptureFileName(widget.request);
    _category = widget.request.category.isNotEmpty &&
            kDownloadCategories.contains(widget.request.category)
        ? widget.request.category
        : categoryForFileName(initialName);
    _displaySize = widget.request.size;
    _displayUrl = widget.request.finalUrl.isNotEmpty
        ? widget.request.finalUrl
        : widget.request.url;
    _nameCtrl = TextEditingController(text: initialName);
    _saveCtrl = TextEditingController();
    _descCtrl = TextEditingController();
    _syncDefaultPath();

    final captureId = widget.request.captureId;
    if (captureId.isNotEmpty) {
      final cached = widget.captureUpdates == null
          ? ref.read(downloadsProvider.notifier).latestCaptureUpdate(captureId)
          : null;
      if (cached != null) {
        _applyCaptureUpdate(cached, triggerSetState: false);
      } else {
        _probing = true;
        final stream = widget.captureUpdates ??
            ref.read(downloadsProvider.notifier).captureUpdates;
        _updateSub = stream.listen((update) {
          if (update.captureId == captureId && mounted) {
            _applyCaptureUpdate(update, triggerSetState: true);
          }
        });
        _probeTimer = Timer(widget.probeTimeout, () {
          if (!mounted || !_probing) return;
          setState(() {
            _probing = false;
            _probeWarning = true;
          });
        });
      }
    }
  }

  void _applyCaptureUpdate(
    CaptureUpdate update, {
    required bool triggerSetState,
  }) {
    _probeTimer?.cancel();
    _probeTimer = null;

    void mutate() {
      _probing = false;
      _probeWarning = update.probeError.isNotEmpty;
      if (update.totalSize >= 0) {
        _displaySize = update.totalSize;
      }
      if (update.finalUrl.isNotEmpty) {
        _displayUrl = update.finalUrl;
      }
      if (!_userEditedName && update.fileName.isNotEmpty) {
        _nameCtrl.text = update.fileName;
      }
      if (!_userEditedCategory) {
        final nextCat = update.category.isNotEmpty &&
                kDownloadCategories.contains(update.category)
            ? update.category
            : categoryForFileName(_nameCtrl.text.trim());
        _category = nextCat;
        _syncDefaultPath();
      }
    }

    if (triggerSetState) {
      setState(mutate);
    } else {
      mutate();
    }
  }

  void _syncDefaultPath() {
    if (_userEditedPath) return;
    final settings = ref.read(downloadsProvider).settings;
    final custom = settings.categoryDirs[_category];
    if (custom != null && custom.isNotEmpty) {
      _saveCtrl.text = custom;
    } else if (settings.downloadsRoot.isNotEmpty) {
      _saveCtrl.text =
          '${settings.downloadsRoot}${Platform.pathSeparator}$_category';
    }
  }

  Future<void> _browseFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.dialogChooseDownloadFolder,
      initialDirectory:
          _saveCtrl.text.trim().isEmpty ? null : _saveCtrl.text.trim(),
    );
    if (dir != null && dir.isNotEmpty && mounted) {
      setState(() {
        _userEditedPath = true;
        _saveCtrl.text = dir;
      });
    }
  }

  Future<void> _persistPreferencesIfChecked() async {
    final patch = <String, dynamic>{};
    if (_alwaysStartImmediately) {
      patch['askBeforeStart'] = false;
    }
    if (_dontAskForSite) {
      final host = Uri.tryParse(widget.request.url)?.host.toLowerCase() ?? '';
      if (host.isNotEmpty) {
        final existing = List<String>.of(
          ref.read(downloadsProvider).settings.captureExcludedHosts,
        );
        if (!existing.contains(host)) {
          existing.add(host);
        }
        patch['captureExcludedHosts'] = existing;
      }
    }
    if (patch.isEmpty) return;

    if (widget.onUpdateSettings != null) {
      await widget.onUpdateSettings!(patch);
    } else {
      await ref.read(downloadsProvider.notifier).updateSettings(patch);
    }
  }

  Future<void> _handleAction({required bool startNow}) async {
    final l10n = AppLocalizations.of(context)!;
    if (startNow) {
      TimelineTrace.log('main_ui', widget.request.captureId, 'start_clicked', <String, Object?>{
        'source': 'capture_dialog',
      });
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      // Never block Start on saving optional capture-dialog checkboxes unless
      // an injected test hook expects deterministic ordering.
      if (widget.onUpdateSettings != null) {
        await _persistPreferencesIfChecked();
      } else {
        unawaited(_persistPreferencesIfChecked().catchError((_) {}));
      }

      final hdrs = Map<String, String>.of(widget.request.headers);
      if (widget.request.referer.isNotEmpty && !hdrs.containsKey('Referer')) {
        hdrs['Referer'] = widget.request.referer;
      }

      if (widget.onSubmit != null) {
        await widget.onSubmit!(
          url: widget.request.url,
          headers: hdrs,
          fileName: _nameCtrl.text.trim(),
          savePath: _saveCtrl.text.trim(),
          category: _category,
          description: _descCtrl.text.trim(),
          startNow: startNow,
        );
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) throw Exception(l10n.errDaemonNotConnected);
        await api.addDownload(
          url: widget.request.url,
          headers: hdrs,
          captureId: widget.request.captureId,
          fileName: _nameCtrl.text.trim(),
          savePath: _saveCtrl.text.trim(),
          category: _category,
          description: _descCtrl.text.trim(),
          startNow: startNow,
          showProgress: startNow,
        );
      }

      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _updateSub?.cancel();
    _nameCtrl.dispose();
    _saveCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final host = Uri.tryParse(widget.request.url)?.host ?? '';

    return NovaDialogShell(
      title: l10n.dialogCaptureTitle,
      leading: CategoryIconTile(
        category: _category,
        icon: iconForCategory(_category),
      ),
      headerTrailing: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s8,
          vertical: NovaSpace.s4,
        ),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: NovaRadius.smallBorder,
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Text(
          formatBytes(_displaySize, unknownLabel: l10n.sizeUnknown),
          style: NovaType.style(
            size: NovaType.caption,
            weight: NovaType.medium,
            color: nova.textPrimary,
            tabularFigures: true,
          ),
        ),
      ),
      errorText: _error,
      bodyPadding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s24,
        vertical: NovaSpace.s16,
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          NovaSectionCard(
            padding: const EdgeInsets.symmetric(
              horizontal: NovaSpace.s12,
              vertical: NovaSpace.s8,
            ),
            child: Row(
              children: <Widget>[
                Icon(
                  Symbols.link_rounded,
                  size: NovaDimens.iconTable,
                  color: nova.textMuted,
                ),
                const SizedBox(width: NovaSpace.s8),
                Expanded(
                  child: Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(
                      _displayUrl,
                      maxLines: 1,
                      style: NovaType.style(
                        size: NovaType.caption,
                        color: nova.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_probing || _probeWarning) ...<Widget>[
            const SizedBox(height: NovaSpace.s8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _probing
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        ),
                        const SizedBox(width: NovaSpace.s8),
                        Text(
                          l10n.captureReadingFileInfo,
                          style: NovaType.style(
                            size: NovaType.caption,
                            color: nova.textSecondary,
                          ),
                        ),
                      ],
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: NovaSpace.s8,
                        vertical: NovaSpace.s4,
                      ),
                      decoration: BoxDecoration(
                        color: nova.statusWarning.withValues(alpha: 0.14),
                        borderRadius: NovaRadius.smallBorder,
                        border: Border.all(
                          color: nova.statusWarning.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Symbols.warning_amber_rounded,
                            size: 14,
                            color: nova.statusWarning,
                          ),
                          const SizedBox(width: NovaSpace.s4),
                          Text(
                            l10n.captureProbeFailedWarning,
                            style: NovaType.style(
                              size: NovaType.caption,
                              weight: NovaType.medium,
                              color: nova.statusWarning,
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
          const SizedBox(height: NovaSpace.s12),
          Row(
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Semantics(
                  label: l10n.labelFileName,
                  textField: true,
                  child: TextField(
                    controller: _nameCtrl,
                    onChanged: (_) => _userEditedName = true,
                    style: NovaType.style(
                      size: NovaType.tableBody,
                      color: nova.textPrimary,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.labelFileName,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s12),
              Expanded(
                flex: 2,
                child: Semantics(
                  label: l10n.labelCategory,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey<String>('capture_cat_$_category'),
                    initialValue: _category,
                    isExpanded: true,
                    icon: Icon(
                      Symbols.keyboard_arrow_down_rounded,
                      size: NovaDimens.iconTable,
                      color: nova.textSecondary,
                    ),
                    style: NovaType.style(
                      size: NovaType.tableBody,
                      color: nova.textPrimary,
                    ),
                    decoration: InputDecoration(
                      labelText: l10n.labelCategory,
                    ),
                    items: kDownloadCategories
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c,
                            child: Text(
                              formatCategoryLabel(c, l10n),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(growable: false),
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _userEditedCategory = true;
                        _category = v;
                        _syncDefaultPath();
                      });
                    },
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: NovaSpace.s12),
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  label: l10n.labelSavePath,
                  textField: true,
                  child: TextField(
                    controller: _saveCtrl,
                    textDirection: TextDirection.ltr,
                    onChanged: (_) => _userEditedPath = true,
                    decoration: InputDecoration(
                      labelText: l10n.labelSaveTo,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton.icon(
                onPressed: _browseFolder,
                icon: const Icon(
                  Symbols.folder_open_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(l10n.btnBrowse),
              ),
            ],
          ),
          const SizedBox(height: NovaSpace.s12),
          Semantics(
            label: l10n.labelDescription,
            textField: true,
            child: TextField(
              controller: _descCtrl,
              decoration: InputDecoration(
                labelText: l10n.labelDescription,
              ),
            ),
          ),
          const SizedBox(height: NovaSpace.s12),
          NovaSectionCard(
            padding: const EdgeInsets.symmetric(
              horizontal: NovaSpace.s12,
              vertical: NovaSpace.s4,
            ),
            child: Column(
              children: <Widget>[
                InkWell(
                  borderRadius: NovaRadius.smallBorder,
                  onTap: () =>
                      setState(() => _dontAskForSite = !_dontAskForSite),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
                    child: Row(
                      children: <Widget>[
                        Checkbox(
                          value: _dontAskForSite,
                          onChanged: (v) =>
                              setState(() => _dontAskForSite = v ?? false),
                        ),
                        const SizedBox(width: NovaSpace.s8),
                        Expanded(
                          child: Text(
                            host.isNotEmpty
                                ? l10n.captureDontAskSite(host)
                                : l10n.captureDontAskThisSite,
                            style: NovaType.style(
                              size: NovaType.tableBody,
                              color: nova.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: NovaRadius.smallBorder,
                  onTap: () => setState(
                    () => _alwaysStartImmediately = !_alwaysStartImmediately,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
                    child: Row(
                      children: <Widget>[
                        Checkbox(
                          value: _alwaysStartImmediately,
                          onChanged: (v) => setState(
                            () => _alwaysStartImmediately = v ?? false,
                          ),
                        ),
                        const SizedBox(width: NovaSpace.s8),
                        Expanded(
                          child: Text(
                            l10n.captureAlwaysStartImmediately,
                            style: NovaType.style(
                              size: NovaType.tableBody,
                              color: nova.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.btnCancel),
        ),
        OutlinedButton(
          onPressed: _submitting ? null : () => _handleAction(startNow: false),
          child: Text(l10n.btnDownloadLater),
        ),
        FilledButton(
          onPressed: _submitting ? null : () => _handleAction(startNow: true),
          child: Text(l10n.btnStartDownload),
        ),
      ],
    );
  }
}
