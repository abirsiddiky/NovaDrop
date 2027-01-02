/// Add Torrent dialog: paste a magnet link or browse/drop a .torrent file,
/// inspect its file tree with checkboxes and sizes, and start downloading.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/api_client.dart';
import '../../core/daemon_service.dart';
import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Optional metadata fetch hook for widget tests.
typedef TorrentProbeCallback = Future<TorrentMetadata> Function({
  String? magnet,
  String? torrentFileBase64,
});

/// Optional torrent start hook for widget tests.
typedef TorrentStartCallback = Future<void> Function(
  String id,
  List<int> fileIndexes,
  String savePath,
);

/// Optional settings update hook for widget tests.
typedef TorrentSettingsCallback = Future<void> Function(
  Map<String, dynamic> patch,
);

/// Dialog for adding magnet links or `.torrent` files and selecting files.
class AddTorrentDialog extends ConsumerStatefulWidget {
  const AddTorrentDialog({
    super.key,
    this.initialMagnet,
    this.initialTorrentBytes,
    this.onProbe,
    this.onStart,
    this.onUpdateSettings,
  });

  final String? initialMagnet;
  final Uint8List? initialTorrentBytes;
  final TorrentProbeCallback? onProbe;
  final TorrentStartCallback? onStart;
  final TorrentSettingsCallback? onUpdateSettings;

  @override
  ConsumerState<AddTorrentDialog> createState() => _AddTorrentDialogState();
}

class _AddTorrentDialogState extends ConsumerState<AddTorrentDialog> {
  final _magnetCtrl = TextEditingController();
  final _saveCtrl = TextEditingController();

  TorrentMetadata? _meta;
  final Set<int> _selectedIndexes = <int>{};
  bool _loading = false;
  bool _starting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(downloadsProvider).settings;
    if (settings.downloadsRoot.isNotEmpty) {
      _saveCtrl.text =
          '${settings.downloadsRoot}${Platform.pathSeparator}General';
    }
    if (widget.initialMagnet != null && widget.initialMagnet!.isNotEmpty) {
      _magnetCtrl.text = widget.initialMagnet!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_fetchMagnet());
      });
    } else if (widget.initialTorrentBytes != null &&
        widget.initialTorrentBytes!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            _loadMetadata(
              torrentFileBase64: base64Encode(widget.initialTorrentBytes!),
            ),
          );
        }
      });
    }
  }

  Future<void> _fetchMagnet() async {
    final l10n = AppLocalizations.of(context)!;
    final magnet = _magnetCtrl.text.trim();
    if (!magnet.toLowerCase().startsWith('magnet:')) {
      setState(() => _error = l10n.errValidMagnetOrTorrent);
      return;
    }
    await _loadMetadata(magnet: magnet);
  }

  Future<void> _pickTorrentFile() async {
    final l10n = AppLocalizations.of(context)!;
    final res = await FilePicker.platform.pickFiles(
      dialogTitle: l10n.dialogSelectTorrentFile,
      type: FileType.custom,
      allowedExtensions: const <String>['torrent'],
      withData: true,
    );
    if (res == null || res.files.isEmpty) return;
    final picked = res.files.first;
    final bytes = picked.bytes ??
        (picked.path != null ? await File(picked.path!).readAsBytes() : null);
    if (bytes == null) return;
    await _loadMetadata(torrentFileBase64: base64Encode(bytes));
  }

  Future<bool> _ensureFirstTorrentUseAcknowledged() async {
    final confirmed = await showNovaDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final l10n = AppLocalizations.of(ctx)!;
        final nova = ctx.novaColors;
        return NovaDialogShell(
          width: 460,
          title: l10n.dialogTorrentAllowTitle,
          showCloseButton: false,
          body: Text(
            Platform.isLinux
                ? l10n.dialogTorrentAllowBodyLinux
                : l10n.dialogTorrentAllowBody,
            style: NovaType.style(
              size: NovaType.body,
              color: nova.textSecondary,
              height: 1.45,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l10n.btnCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l10n.btnContinue),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return false;

    const patch = <String, dynamic>{'torrentFirstUseAcknowledged': true};
    if (widget.onUpdateSettings != null) {
      await widget.onUpdateSettings!(patch);
    } else {
      await ref.read(downloadsProvider.notifier).updateSettings(patch);
    }
    return true;
  }

  Future<void> _loadMetadata({
    String? magnet,
    String? torrentFileBase64,
  }) async {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.read(downloadsProvider).settings;
    if (!settings.torrentEnabled) {
      setState(() => _error = l10n.errTorrentsDisabled);
      return;
    }
    if (!settings.torrentFirstUseAcknowledged) {
      final ok = await _ensureFirstTorrentUseAcknowledged();
      if (!ok || !mounted) return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      TorrentMetadata meta;
      if (widget.onProbe != null) {
        meta = await widget.onProbe!(
          magnet: magnet,
          torrentFileBase64: torrentFileBase64,
        );
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) throw Exception(l10n.errDaemonNotConnected);
        try {
          meta = await api.addTorrent(
            magnet: magnet,
            torrentFileBase64: torrentFileBase64,
          );
        } on ApiException catch (e) {
          if (e.errorCode == 'torrent_first_use' && mounted) {
            setState(() => _loading = false);
            final ok = await _ensureFirstTorrentUseAcknowledged();
            if (!ok || !mounted) return;
            setState(() => _loading = true);
            meta = await api.addTorrent(
              magnet: magnet,
              torrentFileBase64: torrentFileBase64,
            );
          } else {
            rethrow;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _loading = false;
        _meta = meta;
        _selectedIndexes
          ..clear()
          ..addAll(meta.files.map((f) => f.index));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _pickFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.dialogSelectDestFolder,
      initialDirectory:
          _saveCtrl.text.trim().isEmpty ? null : _saveCtrl.text.trim(),
    );
    if (dir != null && dir.isNotEmpty && mounted) {
      setState(() => _saveCtrl.text = dir);
    }
  }

  Future<void> _startTorrent() async {
    final l10n = AppLocalizations.of(context)!;
    final meta = _meta;
    if (meta == null) return;
    if (_selectedIndexes.isEmpty) {
      setState(() => _error = l10n.errSelectAtLeastOneFile);
      return;
    }

    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final chosen = _selectedIndexes.toList()..sort();
      if (widget.onStart != null) {
        await widget.onStart!(meta.id, chosen, _saveCtrl.text.trim());
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) throw Exception(l10n.errDaemonNotConnected);
        await api.startTorrent(
          meta.id,
          chosen,
          savePath: _saveCtrl.text.trim(),
          showProgress: true,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _magnetCtrl.dispose();
    _saveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final selectedBytes = _meta == null
        ? 0
        : _meta!.files
            .where((f) => _selectedIndexes.contains(f.index))
            .fold<int>(0, (acc, f) => acc + f.size);

    return NovaDialogShell(
      title: l10n.dialogAddTorrentTitle,
      leading: const CategoryIconTile(
        category: 'General',
        icon: Symbols.hub_rounded,
      ),
      errorText: _error,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  label: l10n.labelMagnetUri,
                  textField: true,
                  child: TextField(
                    controller: _magnetCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: l10n.labelMagnetLink,
                      hintText: 'magnet:?xt=urn:btih:...',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: NovaSpace.s12,
                        vertical: 14,
                      ),
                    ),
                    onSubmitted: (_) => _fetchMagnet(),
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton(
                onPressed: _loading ? null : _fetchMagnet,
                child: Text(_loading ? l10n.btnLoading : l10n.btnLoad),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton(
                onPressed: _loading ? null : _pickTorrentFile,
                child: Text(l10n.btnTorrentFile),
              ),
            ],
          ),
          if (_meta != null) ...<Widget>[
            const SizedBox(height: NovaSpace.s16),
            NovaSectionCard(
              padding: const EdgeInsets.all(NovaSpace.s12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          _meta!.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NovaType.style(
                            size: NovaType.body,
                            weight: NovaType.semiBold,
                            color: nova.textPrimary,
                          ),
                        ),
                      ),
                      Text(
                        l10n.torrentSelectedSize(
                          formatBytes(
                            selectedBytes,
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
                  const SizedBox(height: NovaSpace.s8),
                  Row(
                    children: <Widget>[
                      TextButton(
                        onPressed: () => setState(() {
                          _selectedIndexes
                            ..clear()
                            ..addAll(_meta!.files.map((f) => f.index));
                        }),
                        child: Text(l10n.btnSelectAll),
                      ),
                      TextButton(
                        onPressed: () => setState(_selectedIndexes.clear),
                        child: Text(l10n.btnClear),
                      ),
                    ],
                  ),
                  const SizedBox(height: NovaSpace.s8),
                  Container(
                    height: 180,
                    decoration: BoxDecoration(
                      color: scheme.surface,
                      borderRadius: NovaRadius.smallBorder,
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: ListView.builder(
                      itemCount: _meta!.files.length,
                      itemExtent: 34,
                      itemBuilder: (ctx, i) {
                        final f = _meta!.files[i];
                        final checked = _selectedIndexes.contains(f.index);
                        return InkWell(
                          onTap: () {
                            setState(() {
                              if (checked) {
                                _selectedIndexes.remove(f.index);
                              } else {
                                _selectedIndexes.add(f.index);
                              }
                            });
                          },
                          child: Padding(
                            padding: const EdgeInsetsDirectional.symmetric(
                              horizontal: NovaSpace.s8,
                            ),
                            child: Row(
                              children: <Widget>[
                                Checkbox(
                                  value: checked,
                                  onChanged: (v) {
                                    setState(() {
                                      if (v == true) {
                                        _selectedIndexes.add(f.index);
                                      } else {
                                        _selectedIndexes.remove(f.index);
                                      }
                                    });
                                  },
                                ),
                                const SizedBox(width: NovaSpace.s8),
                                Expanded(
                                  child: Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      f.path,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: NovaType.style(
                                        size: NovaType.tableBody,
                                        color: nova.textPrimary,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: NovaSpace.s8),
                                Text(
                                  formatBytes(
                                    f.size,
                                    unknownLabel: l10n.sizeUnknown,
                                  ),
                                  style: NovaType.style(
                                    size: NovaType.caption,
                                    color: nova.textMuted,
                                    tabularFigures: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: NovaSpace.s16),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _saveCtrl,
                  textDirection: TextDirection.ltr,
                  decoration: InputDecoration(
                    labelText: l10n.labelSaveFolder,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: NovaSpace.s12,
                      vertical: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton.icon(
                onPressed: _pickFolder,
                icon: const Icon(
                  Symbols.folder_open_rounded,
                  size: NovaDimens.iconTable,
                ),
                label: Text(l10n.btnBrowse),
              ),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _starting ? null : () => Navigator.of(context).pop(false),
          child: Text(l10n.btnCancel),
        ),
        FilledButton(
          onPressed: _starting || _meta == null ? null : _startTorrent,
          child: Text(_starting ? l10n.btnStarting : l10n.btnStartTorrent),
        ),
      ],
    );
  }
}
