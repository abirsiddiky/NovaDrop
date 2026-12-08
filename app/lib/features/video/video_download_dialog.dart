/// Video download dialog showing thumbnail, title, selectable quality formats
/// with approximate sizes, save folder picker, and external tool installer.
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
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';
import 'video_tools_panel.dart';

/// Optional analyze hook for deterministic widget testing.
typedef VideoAnalyzeCallback = Future<VideoAnalyzeResult> Function(String url);

/// Optional download hook for deterministic widget testing.
typedef VideoStartCallback = Future<void> Function({
  required String pageUrl,
  required String formatId,
  required String savePath,
  required String title,
});

/// Dialog opened on WebSocket `video_detected` events, `--video <requestId>`
/// startup launch, or from Tasks -> Download video.
class VideoDownloadDialog extends ConsumerStatefulWidget {
  const VideoDownloadDialog({
    super.key,
    this.initialResult,
    this.detected,
    this.toolsStatusOverride,
    this.onAnalyze,
    this.onStart,
  });

  final VideoAnalyzeResult? initialResult;
  final VideoDetectedEvent? detected;
  final ToolStatus? toolsStatusOverride;
  final VideoAnalyzeCallback? onAnalyze;
  final VideoStartCallback? onStart;

  @override
  ConsumerState<VideoDownloadDialog> createState() =>
      _VideoDownloadDialogState();
}

class _VideoDownloadDialogState extends ConsumerState<VideoDownloadDialog> {
  final _urlCtrl = TextEditingController();
  final _saveCtrl = TextEditingController();

  VideoAnalyzeResult? _result;
  String? _selectedFormatId;
  bool _analyzing = false;
  bool _starting = false;
  bool _autoAnalyzePending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(downloadsProvider).settings;
    final videoDir = settings.categoryDirs['Video'];
    if (videoDir != null && videoDir.isNotEmpty) {
      _saveCtrl.text = videoDir;
    } else if (settings.downloadsRoot.isNotEmpty) {
      _saveCtrl.text = '${settings.downloadsRoot}${Platform.pathSeparator}Video';
    }

    if (widget.initialResult != null) {
      _applyResult(widget.initialResult!);
    } else if (widget.detected != null) {
      final det = widget.detected!;
      if (det.preAnalyzed != null) {
        _applyResult(det.preAnalyzed!);
      } else if (det.pageUrl.isNotEmpty) {
        _urlCtrl.text = det.pageUrl;
        _autoAnalyzePending = true;
      }
    }

    if (widget.toolsStatusOverride == null && widget.onAnalyze == null) {
      unawaited(_refreshToolsAndMaybeAnalyze());
    } else if (_autoAnalyzePending) {
      final st = widget.toolsStatusOverride;
      if (st == null || st.isReady) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _autoAnalyzePending) {
            _autoAnalyzePending = false;
            unawaited(_analyze());
          }
        });
      }
    }
  }

  Future<void> _refreshToolsAndMaybeAnalyze() async {
    final st = await ref.read(downloadsProvider.notifier).refreshToolsStatus();
    if (!mounted) return;
    if (_autoAnalyzePending && st != null && st.isReady && !st.job.isRunning) {
      _autoAnalyzePending = false;
      unawaited(_analyze());
    }
  }

  void _applyResult(VideoAnalyzeResult res) {
    _result = res;
    if (res.pageUrl.isNotEmpty) {
      _urlCtrl.text = res.pageUrl;
    }
    _selectedFormatId =
        res.formats.isNotEmpty ? res.formats.first.id : 'bestvideo+bestaudio/best';
  }

  Future<void> _analyze() async {
    final l10n = AppLocalizations.of(context)!;
    final url = _urlCtrl.text.trim();
    if (!looksLikeUrl(url)) {
      setState(() => _error = l10n.errValidVideoUrl);
      return;
    }

    setState(() {
      _analyzing = true;
      _error = null;
    });

    try {
      final VideoAnalyzeResult res;
      if (widget.onAnalyze != null) {
        res = await widget.onAnalyze!(url);
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) throw Exception(l10n.errDaemonNotConnected);
        res = await api.analyzeVideo(
          url,
          requestId: widget.detected?.requestId,
        );
      }
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _applyResult(res);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analyzing = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _pickFolder() async {
    final l10n = AppLocalizations.of(context)!;
    final dir = await FilePicker.platform.getDirectoryPath(
      dialogTitle: l10n.dialogSelectVideoFolder,
      initialDirectory:
          _saveCtrl.text.trim().isEmpty ? null : _saveCtrl.text.trim(),
    );
    if (dir != null && dir.isNotEmpty && mounted) {
      setState(() => _saveCtrl.text = dir);
    }
  }

  Future<void> _startDownload() async {
    final l10n = AppLocalizations.of(context)!;
    final pageUrl = _urlCtrl.text.trim();
    final formatId = _selectedFormatId ?? 'bestvideo+bestaudio/best';
    if (pageUrl.isEmpty) return;

    setState(() {
      _starting = true;
      _error = null;
    });

    try {
      if (widget.onStart != null) {
        await widget.onStart!(
          pageUrl: pageUrl,
          formatId: formatId,
          savePath: _saveCtrl.text.trim(),
          title: _result?.title ?? '',
        );
      } else {
        final api = ref.read(daemonServiceProvider).api;
        if (api == null) throw Exception(l10n.errDaemonNotConnected);
        await api.downloadVideo(
          pageUrl: pageUrl,
          formatId: formatId,
          requestId: widget.detected?.requestId,
          savePath: _saveCtrl.text.trim(),
          title: _result?.title ?? '',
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
    _urlCtrl.dispose();
    _saveCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    // If the dialog was opened from a browser click while tools were missing,
    // automatically start analyzing as soon as tools finish installing.
    if (widget.toolsStatusOverride == null) {
      ref.listen<ToolStatus?>(
        downloadsProvider.select((s) => s.toolsStatus),
        (prev, next) {
          if (_autoAnalyzePending &&
              next != null &&
              next.isReady &&
              !next.job.isRunning &&
              !_analyzing &&
              _result == null) {
            _autoAnalyzePending = false;
            unawaited(_analyze());
          }
        },
      );
    }

    final liveStatus = widget.toolsStatusOverride ??
        ref.watch(downloadsProvider.select((s) => s.toolsStatus));
    final toolsBlocked =
        liveStatus != null && (!liveStatus.isReady || liveStatus.job.isRunning);
    final canAnalyze = !_analyzing && !toolsBlocked;

    return NovaDialogShell(
      title: l10n.dialogVideoTitle,
      leading: const CategoryIconTile(
        category: 'Video',
        icon: Symbols.smart_display_rounded,
      ),
      errorText: _error,
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (liveStatus != null) ...<Widget>[
            VideoToolsPanel(
              statusOverride: widget.toolsStatusOverride,
            ),
            const SizedBox(height: NovaSpace.s16),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  label: l10n.labelVideoPageUrl,
                  textField: true,
                  child: TextField(
                    controller: _urlCtrl,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: l10n.labelVideoPageUrl,
                      hintText: 'https://www.youtube.com/watch?v=...',
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: NovaSpace.s12,
                        vertical: 14,
                      ),
                    ),
                    onSubmitted: (_) {
                      if (canAnalyze) _analyze();
                    },
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              Tooltip(
                message: toolsBlocked ? l10n.videoToolsAnalyzeDisabledHint : '',
                child: OutlinedButton(
                  onPressed: canAnalyze ? _analyze : null,
                  child: Text(_analyzing ? l10n.btnAnalyzing : l10n.btnAnalyze),
                ),
              ),
            ],
          ),
          if (_analyzing) ...<Widget>[
            const SizedBox(height: NovaSpace.s12),
            Row(
              children: <Widget>[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: NovaSpace.s8),
                Text(
                  l10n.videoReadingInfo,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    color: nova.textSecondary,
                  ),
                ),
              ],
            ),
          ],
          if (toolsBlocked) ...<Widget>[
            const SizedBox(height: NovaSpace.s8),
            Text(
              l10n.videoToolsAnalyzeDisabledHint,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textMuted,
              ),
            ),
          ],
          if (_result != null) ...<Widget>[
            const SizedBox(height: NovaSpace.s16),
            NovaSectionCard(
              padding: const EdgeInsets.all(NovaSpace.s12),
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: NovaRadius.smallBorder,
                    child: SizedBox(
                      width: 112,
                      height: 64,
                      child: _result!.thumbnail.isNotEmpty
                          ? Image.network(
                              _result!.thumbnail,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                color: nova.segmentTrack,
                                alignment: AlignmentDirectional.center,
                                child: Icon(
                                  Symbols.video_file_rounded,
                                  color: nova.textMuted,
                                ),
                              ),
                            )
                          : Container(
                              color: nova.segmentTrack,
                              alignment: AlignmentDirectional.center,
                              child: Icon(
                                Symbols.video_file_rounded,
                                color: nova.textMuted,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: NovaSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          _result!.title.isEmpty
                              ? l10n.videoUntitled
                              : _result!.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NovaType.style(
                            size: NovaType.body,
                            weight: NovaType.semiBold,
                            color: nova.textPrimary,
                          ),
                        ),
                        const SizedBox(height: NovaSpace.s4),
                        Text(
                          l10n.videoFormatsFound(_result!.formats.length),
                          style: NovaType.style(
                            size: NovaType.caption,
                            color: nova.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            DropdownButtonFormField<String>(
              initialValue: _selectedFormatId,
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
                labelText: l10n.labelFormatQuality,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: NovaSpace.s12,
                  vertical: 12,
                ),
              ),
              items: _result!.formats.map((f) {
                final sizeStr = f.sizeApprox > 0
                    ? ' — ~${formatBytes(f.sizeApprox, unknownLabel: l10n.sizeUnknown)}'
                    : '';
                return DropdownMenuItem<String>(
                  value: f.id,
                  child: Text(
                    '${f.label}$sizeStr',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                );
              }).toList(growable: false),
              onChanged: (v) {
                if (v != null) setState(() => _selectedFormatId = v);
              },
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
          onPressed: _starting || _result == null ? null : _startDownload,
          child: Text(_starting ? l10n.btnStarting : l10n.btnStart),
        ),
      ],
    );
  }
}
