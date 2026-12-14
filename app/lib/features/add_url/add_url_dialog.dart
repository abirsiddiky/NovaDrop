/// Add URL dialog with clipboard auto-fill, 500 ms debounced probing, probed
/// file summary card, two-column Folder + Category row, collapsible Login &
/// headers card, and duplicate handling.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Optional probe hook used primarily for deterministic widget tests.
typedef ProbeCallback = Future<ProbeResult> Function(
  String url,
  Map<String, String> headers,
);

/// Optional submit hook used primarily for deterministic widget tests.
typedef AddDownloadCallback = Future<AddDownloadResult> Function({
  required String url,
  required Map<String, String> headers,
  required String fileName,
  required String savePath,
  required String category,
  required bool startNow,
  required String description,
  required bool allowDuplicate,
});

/// Modal dialog for adding a new HTTP(S) download URL.
class AddUrlDialog extends ConsumerStatefulWidget {
  const AddUrlDialog({
    super.key,
    this.initialUrl,
    this.initialProbeResult,
    this.autoReadClipboard = true,
    this.onProbe,
    this.onSubmit,
  });

  final String? initialUrl;
  final ProbeResult? initialProbeResult;
  final bool autoReadClipboard;
  final ProbeCallback? onProbe;
  final AddDownloadCallback? onSubmit;

  @override
  ConsumerState<AddUrlDialog> createState() => _AddUrlDialogState();
}

class _AddUrlDialogState extends ConsumerState<AddUrlDialog> {
  final _formKey = GlobalKey<FormState>();
  final _urlCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _saveCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _refererCtrl = TextEditingController();
  final _cookieCtrl = TextEditingController();
  final _extraHeadersCtrl = TextEditingController();

  Timer? _probeDebounce;
  bool _probing = false;
  bool _submitting = false;
  bool _showHeaders = false;
  bool _userEditedPath = false;
  String _category = 'General';
  ProbeResult? _probeResult;
  String? _probeError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    if (widget.initialProbeResult != null) {
      _probeResult = widget.initialProbeResult;
      if (widget.initialProbeResult!.fileName.isNotEmpty) {
        _nameCtrl.text = widget.initialProbeResult!.fileName;
      }
      if (kDownloadCategories.contains(widget.initialProbeResult!.category)) {
        _category = widget.initialProbeResult!.category;
      }
    }
    _syncDefaultSavePath();
    if (widget.initialUrl != null && widget.initialUrl!.trim().isNotEmpty) {
      _urlCtrl.text = widget.initialUrl!.trim();
      if (widget.initialProbeResult == null) {
        _scheduleProbe();
      }
    } else if (widget.autoReadClipboard) {
      unawaited(_prefillFromClipboard());
    }
  }

  Future<void> _prefillFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final text = data?.text?.trim() ?? '';
      if (mounted && _urlCtrl.text.isEmpty && looksLikeUrl(text)) {
        _urlCtrl.text = text;
        _scheduleProbe();
      }
    } catch (_) {}
  }

  void _syncDefaultSavePath() {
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

  void _scheduleProbe() {
    _probeDebounce?.cancel();
    final url = _urlCtrl.text.trim();
    if (!looksLikeUrl(url)) {
      setState(() {
        _probeResult = null;
        _probeError = null;
        _probing = false;
      });
      return;
    }
    _probeDebounce = Timer(const Duration(milliseconds: 500), _runProbe);
  }

  Map<String, String> _collectHeaders() {
    final headers = <String, String>{};
    if (_userCtrl.text.isNotEmpty || _passCtrl.text.isNotEmpty) {
      final encoded =
          base64Encode(utf8.encode('${_userCtrl.text}:${_passCtrl.text}'));
      headers['Authorization'] = 'Basic $encoded';
    }
    if (_refererCtrl.text.trim().isNotEmpty) {
      headers['Referer'] = _refererCtrl.text.trim();
    }
    if (_cookieCtrl.text.trim().isNotEmpty) {
      headers['Cookie'] = _cookieCtrl.text.trim();
    }
    for (final line in _extraHeadersCtrl.text.split('\n')) {
      final idx = line.indexOf(':');
      if (idx <= 0) continue;
      final k = line.substring(0, idx).trim();
      final v = line.substring(idx + 1).trim();
      if (k.isNotEmpty) headers[k] = v;
    }
    return headers;
  }

  Future<void> _runProbe() async {
    final url = _urlCtrl.text.trim();
    if (!looksLikeUrl(url) || !mounted) return;
    final l10n = AppLocalizations.of(context)!;

    setState(() {
      _probing = true;
      _probeError = null;
    });

    try {
      final headers = _collectHeaders();
      final ProbeResult res;
      if (widget.onProbe != null) {
        res = await widget.onProbe!(url, headers);
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) {
          throw Exception(l10n.errDaemonNotConnected);
        }
        res = await api.probe(url, headers: headers);
      }
      if (!mounted || _urlCtrl.text.trim() != url) return;
      setState(() {
        _probing = false;
        _probeResult = res;
        if (res.fileName.isNotEmpty) {
          _nameCtrl.text = res.fileName;
        }
        if (kDownloadCategories.contains(res.category)) {
          _category = res.category;
          _syncDefaultSavePath();
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _probing = false;
        _probeResult = null;
        _probeError = e.toString();
      });
    }
  }

  Future<void> _pickFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.dialogSelectDownloadFolder,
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

  Future<void> _submit({
    required bool startNow,
    bool allowDuplicate = false,
  }) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    _probeDebounce?.cancel();
    final l10n = AppLocalizations.of(context)!;
    if (startNow) {
      TimelineTrace.log('main_ui', '', 'start_clicked', <String, Object?>{
        'source': 'add_url_dialog',
      });
    }

    setState(() {
      _submitting = true;
      _submitError = null;
    });

    try {
      final headers = _collectHeaders();
      final AddDownloadResult res;
      if (widget.onSubmit != null) {
        res = await widget.onSubmit!(
          url: _urlCtrl.text.trim(),
          headers: headers,
          fileName: _nameCtrl.text.trim(),
          savePath: _saveCtrl.text.trim(),
          category: _category,
          startNow: startNow,
          description: _descCtrl.text.trim(),
          allowDuplicate: allowDuplicate,
        );
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) {
          throw Exception(l10n.errDaemonNotConnected);
        }
        res = await api.addDownload(
          url: _urlCtrl.text.trim(),
          headers: headers,
          fileName: _nameCtrl.text.trim(),
          savePath: _saveCtrl.text.trim(),
          category: _category,
          startNow: startNow,
          description: _descCtrl.text.trim(),
          allowDuplicate: allowDuplicate,
          showProgress: startNow,
        );
      }

      if (!mounted) return;

      if (res.duplicate) {
        setState(() => _submitting = false);
        final action = await _showDuplicateWarning(res);
        if (!mounted) return;
        if (action == _DuplicateChoice.resumeExisting) {
          await ref
              .read(downloadsProvider.notifier)
              .resumeIds(<String>[res.existingId]);
          if (mounted) Navigator.of(context).pop(res.download);
        } else if (action == _DuplicateChoice.addAnyway) {
          await _submit(startNow: startNow, allowDuplicate: true);
        }
        return;
      }

      Navigator.of(context).pop(res.download);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = e.toString();
      });
    }
  }

  Future<_DuplicateChoice?> _showDuplicateWarning(AddDownloadResult dup) {
    return showNovaDialog<_DuplicateChoice>(
      context: context,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        final nova = ctx.novaColors;
        return NovaDialogShell(
          width: 460,
          title: l10n.dialogDuplicateTitle,
          body: Text(
            l10n.dialogDuplicateBody(dup.download.fileName),
            style: NovaType.style(
              size: NovaType.body,
              color: nova.textSecondary,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(_DuplicateChoice.cancel),
              child: Text(l10n.btnCancel),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(ctx).pop(_DuplicateChoice.addAnyway),
              child: Text(l10n.btnAddAnyway),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(ctx).pop(_DuplicateChoice.resumeExisting),
              child: Text(l10n.btnResumeExisting),
            ),
          ],
        );
      },
    );
  }

  @override
  void dispose() {
    _probeDebounce?.cancel();
    _urlCtrl.dispose();
    _nameCtrl.dispose();
    _saveCtrl.dispose();
    _descCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _refererCtrl.dispose();
    _cookieCtrl.dispose();
    _extraHeadersCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    return NovaDialogShell(
      title: l10n.dialogAddUrlTitle,
      errorText: _submitError,
      body: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Prominent URL input on top
            Semantics(
              label: l10n.labelDownloadUrl,
              textField: true,
              child: TextFormField(
                controller: _urlCtrl,
                autofocus: true,
                textDirection: TextDirection.ltr,
                style: NovaType.style(
                  size: NovaType.body,
                  color: nova.textPrimary,
                ),
                decoration: InputDecoration(
                  labelText: l10n.labelAddressUrl,
                  hintText: 'https://example.com/file.zip',
                  prefixIcon: Icon(
                    Symbols.link_rounded,
                    size: NovaDimens.iconToolbar,
                    color: nova.textSecondary,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: NovaSpace.s12,
                    vertical: 14,
                  ),
                ),
                onChanged: (_) => _scheduleProbe(),
                validator: (value) {
                  final v = value?.trim() ?? '';
                  if (v.isEmpty) return l10n.errEnterUrl;
                  if (!looksLikeUrl(v)) {
                    return l10n.errEnterValidHttpUrl;
                  }
                  return null;
                },
              ),
            ),
            if (_probing || _probeResult != null || _probeError != null) ...<Widget>[
              const SizedBox(height: NovaSpace.s12),
              _ProbedResultCard(
                probing: _probing,
                result: _probeResult,
                category: _category,
                error: _probeError,
              ),
            ],
            const SizedBox(height: NovaSpace.s16),
            // File name
            Semantics(
              label: l10n.labelFileName,
              textField: true,
              child: TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: l10n.labelFileName,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: NovaSpace.s12,
                    vertical: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            // Two-column Folder + Category row (inline browse button keeps path spacious)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 7,
                  child: Semantics(
                    label: l10n.labelSaveToFolder,
                    textField: true,
                    child: TextFormField(
                      controller: _saveCtrl,
                      textDirection: TextDirection.ltr,
                      style: NovaType.style(
                        size: NovaType.tableBody,
                        color: nova.textPrimary,
                      ),
                      decoration: InputDecoration(
                        labelText: l10n.labelSaveTo,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: NovaSpace.s12,
                          vertical: 12,
                        ),
                        suffixIcon: Tooltip(
                          message: l10n.btnBrowse,
                          child: IconButton(
                            onPressed: _pickFolder,
                            icon: Icon(
                              Symbols.folder_open_rounded,
                              size: NovaDimens.iconTable,
                              color: nova.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      onChanged: (_) => _userEditedPath = true,
                    ),
                  ),
                ),
                const SizedBox(width: NovaSpace.s12),
                Expanded(
                  flex: 3,
                  child: Semantics(
                    label: l10n.labelCategory,
                    child: DropdownButtonFormField<String>(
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
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: NovaSpace.s12,
                          vertical: 12,
                        ),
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
                          _category = v;
                          _syncDefaultSavePath();
                        });
                      },
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: NovaSpace.s16),
            Semantics(
              label: l10n.labelDescription,
              textField: true,
              child: TextFormField(
                controller: _descCtrl,
                decoration: InputDecoration(
                  labelText: l10n.labelDescriptionOptional,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: NovaSpace.s12,
                    vertical: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            // Collapsible Login & headers card
            NovaSectionCard(
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  InkWell(
                    onTap: () => setState(() => _showHeaders = !_showHeaders),
                    borderRadius: NovaRadius.cardBorder,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: NovaSpace.s16,
                        vertical: NovaSpace.s12,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Symbols.key_rounded,
                            size: NovaDimens.iconTable,
                            color: nova.textSecondary,
                          ),
                          const SizedBox(width: NovaSpace.s8),
                          Expanded(
                            child: Text(
                              l10n.btnLoginAndHeaders,
                              style: NovaType.style(
                                size: NovaType.tableBody,
                                weight: NovaType.medium,
                                color: nova.textPrimary,
                              ),
                            ),
                          ),
                          Icon(
                            _showHeaders
                                ? Symbols.expand_less_rounded
                                : Symbols.expand_more_rounded,
                            size: NovaDimens.iconToolbar,
                            color: nova.textSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedCrossFade(
                    duration: NovaMotion.standard,
                    sizeCurve: NovaMotion.curve,
                    crossFadeState: _showHeaders
                        ? CrossFadeState.showSecond
                        : CrossFadeState.showFirst,
                    firstChild: const SizedBox.shrink(),
                    secondChild: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        NovaSpace.s16,
                        0,
                        NovaSpace.s16,
                        NovaSpace.s16,
                      ),
                      child: Column(
                        children: <Widget>[
                          const Divider(height: 1),
                          const SizedBox(height: NovaSpace.s12),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: TextFormField(
                                  controller: _userCtrl,
                                  decoration: InputDecoration(
                                    labelText: l10n.labelUsername,
                                  ),
                                ),
                              ),
                              const SizedBox(width: NovaSpace.s12),
                              Expanded(
                                child: TextFormField(
                                  controller: _passCtrl,
                                  obscureText: true,
                                  decoration: InputDecoration(
                                    labelText: l10n.labelPassword,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: NovaSpace.s12),
                          TextFormField(
                            controller: _refererCtrl,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: l10n.labelReferer,
                            ),
                          ),
                          const SizedBox(height: NovaSpace.s12),
                          TextFormField(
                            controller: _cookieCtrl,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: l10n.labelCookie,
                            ),
                          ),
                          const SizedBox(height: NovaSpace.s12),
                          TextFormField(
                            controller: _extraHeadersCtrl,
                            maxLines: 2,
                            textDirection: TextDirection.ltr,
                            decoration: InputDecoration(
                              labelText: l10n.labelExtraHeaders,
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
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.btnCancel),
        ),
        OutlinedButton(
          onPressed: _submitting ? null : () => _submit(startNow: false),
          child: Text(l10n.btnDownloadLater),
        ),
        FilledButton(
          onPressed: _submitting ? null : () => _submit(startNow: true),
          child: Text(l10n.btnStartNow),
        ),
      ],
    );
  }
}

enum _DuplicateChoice { resumeExisting, addAnyway, cancel }

class _ProbedResultCard extends StatelessWidget {
  const _ProbedResultCard({
    required this.probing,
    required this.result,
    required this.category,
    required this.error,
  });

  final bool probing;
  final ProbeResult? result;
  final String category;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    if (probing) {
      return NovaSectionCard(
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s16,
          vertical: NovaSpace.s12,
        ),
        child: Row(
          children: <Widget>[
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: NovaSpace.s12),
            Text(
              l10n.probeInProgress,
              style: NovaType.style(
                size: NovaType.tableBody,
                color: nova.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    if (error != null) {
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s12,
          vertical: NovaSpace.s8,
        ),
        decoration: BoxDecoration(
          color: nova.statusError.withValues(alpha: 0.10),
          borderRadius: NovaRadius.cardBorder,
          border: Border.all(color: nova.statusError.withValues(alpha: 0.35)),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              Symbols.error_rounded,
              size: NovaDimens.iconTable,
              color: nova.statusError,
            ),
            const SizedBox(width: NovaSpace.s8),
            Expanded(
              child: Text(
                l10n.probeFailed(error!),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.statusError,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (result == null) return const SizedBox.shrink();

    final resumeColor =
        result!.acceptRanges ? nova.statusDone : nova.statusWarning;

    return NovaSectionCard(
      padding: const EdgeInsets.all(NovaSpace.s12),
      child: Row(
        children: <Widget>[
          CategoryIconTile(
            category: category,
            icon: iconForCategory(category),
            size: 36,
            iconSize: 20,
          ),
          const SizedBox(width: NovaSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  result!.fileName.isNotEmpty
                      ? result!.fileName
                      : extractUrlHost(result!.finalUrl),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    weight: NovaType.semiBold,
                    color: nova.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  l10n.probeSize(
                    formatBytes(
                      result!.totalSize,
                      unknownLabel: l10n.sizeUnknown,
                    ),
                  ),
                  style: NovaType.style(
                    size: NovaType.caption,
                    color: nova.textSecondary,
                    tabularFigures: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: NovaSpace.s8),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: NovaSpace.s8,
              vertical: NovaSpace.s4,
            ),
            decoration: BoxDecoration(
              color: resumeColor.withValues(alpha: 0.14),
              borderRadius: NovaRadius.smallBorder,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  result!.acceptRanges
                      ? Symbols.check_circle_rounded
                      : Symbols.info_rounded,
                  size: 14,
                  color: resumeColor,
                ),
                const SizedBox(width: NovaSpace.s4),
                Text(
                  l10n.probeResumeSupported(result!.acceptRanges ? 'yes' : 'no'),
                  style: NovaType.style(
                    size: NovaType.caption,
                    weight: NovaType.medium,
                    color: resumeColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
