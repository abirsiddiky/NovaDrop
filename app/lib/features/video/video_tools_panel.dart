/// Reusable inline status, installer, and management panel for external video
/// helper tools (`yt-dlp` and `ffmpeg`).
///
/// Used both inline inside [VideoDownloadDialog] and inside the permanent
/// Options -> Video tab (`managementMode: true`).
library;

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Formats transfer progress for tool installation as e.g.
/// `"12.4 of 31.0 MB - 1.8 MB/s"`.
String formatToolProgressText(
  ToolInstallJob job,
  AppLocalizations l10n,
) {
  const double kb = 1024;
  const double mb = 1024 * 1024;

  String formatSpeedMb(int bps) {
    if (bps <= 0) return '0.0 MB/s';
    if (bps >= mb) {
      return '${(bps / mb).toStringAsFixed(1)} MB/s';
    }
    return '${(bps / kb).toStringAsFixed(0)} KB/s';
  }

  final speedStr = formatSpeedMb(job.speedBps);
  if (job.bytesTotal > 0) {
    if (job.bytesTotal >= mb) {
      final doneMb = (job.bytesDone / mb).toStringAsFixed(1);
      final totalMb = '${(job.bytesTotal / mb).toStringAsFixed(1)} MB';
      return l10n.videoToolsProgressLine(doneMb, totalMb, speedStr);
    }
    final doneKb = (job.bytesDone / kb).toStringAsFixed(0);
    final totalKb = '${(job.bytesTotal / kb).toStringAsFixed(0)} KB';
    return l10n.videoToolsProgressLine(doneKb, totalKb, speedStr);
  }

  if (job.bytesDone > 0) {
    final doneStr = job.bytesDone >= mb
        ? '${(job.bytesDone / mb).toStringAsFixed(1)} MB'
        : '${(job.bytesDone / kb).toStringAsFixed(0)} KB';
    return l10n.videoToolsProgressUnknownTotal(doneStr, speedStr);
  }
  return speedStr;
}

/// Callback for manually setting a tool path (useful for tests).
typedef SetToolPathCallback = Future<void> Function(String tool, String path);

/// Inline panel handling all external video tool states:
/// missing, installing (determinate progress + cancel), error (retry + manual
/// file picker), and ready (green pill + versions, plus update/remove in
/// [managementMode]).
class VideoToolsPanel extends ConsumerStatefulWidget {
  const VideoToolsPanel({
    super.key,
    this.managementMode = false,
    this.statusOverride,
    this.onInstall,
    this.onCancel,
    this.onPickManualFile,
    this.onSetManualPath,
    this.onUpdateYtDlp,
    this.onRemoveTools,
  });

  /// When true (Options -> Video tab), displays detailed per-tool rows,
  /// installed versions/paths, "Check for update", and "Remove tools".
  final bool managementMode;

  /// Optional status override for deterministic widget testing.
  final ToolStatus? statusOverride;

  final Future<void> Function()? onInstall;
  final Future<void> Function()? onCancel;
  final Future<String?> Function(String tool)? onPickManualFile;
  final SetToolPathCallback? onSetManualPath;
  final Future<String?> Function()? onUpdateYtDlp;
  final Future<void> Function()? onRemoveTools;

  @override
  ConsumerState<VideoToolsPanel> createState() => _VideoToolsPanelState();
}

class _VideoToolsPanelState extends ConsumerState<VideoToolsPanel> {
  Timer? _pollTimer;
  bool _actionBusy = false;
  bool _updatingYtDlp = false;
  String? _localError;
  String? _notice;

  @override
  void initState() {
    super.initState();
    if (widget.statusOverride == null) {
      unawaited(ref.read(downloadsProvider.notifier).refreshToolsStatus());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _syncFallbackPoll(ToolStatus? status) {
    if (widget.statusOverride != null) return;
    final running = status?.job.isRunning == true;
    if (running && _pollTimer == null) {
      _pollTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (!mounted) return;
        unawaited(ref.read(downloadsProvider.notifier).refreshToolsStatus());
      });
    } else if (!running && _pollTimer != null) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _handleInstall() async {
    setState(() {
      _actionBusy = true;
      _localError = null;
      _notice = null;
    });
    try {
      if (widget.onInstall != null) {
        await widget.onInstall!();
      } else {
        await ref.read(downloadsProvider.notifier).startToolsInstall(
          tools: const <String>['yt-dlp', 'ffmpeg'],
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleCancel() async {
    setState(() {
      _actionBusy = true;
      _localError = null;
    });
    try {
      if (widget.onCancel != null) {
        await widget.onCancel!();
      } else {
        await ref.read(downloadsProvider.notifier).cancelToolsInstall();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleChooseManualFile(String tool) async {
    final l10n = AppLocalizations.of(context)!;
    String? pickedPath;
    if (widget.onPickManualFile != null) {
      pickedPath = await widget.onPickManualFile!(tool);
    } else {
      final result = await FilePicker.platform.pickFiles(
        dialogTitle: l10n.videoToolsSelectFileTitle(tool),
        type: Platform.isWindows ? FileType.custom : FileType.any,
        allowedExtensions: Platform.isWindows ? const <String>['exe'] : null,
      );
      pickedPath = result?.files.single.path;
    }
    if (pickedPath == null || pickedPath.trim().isEmpty || !mounted) return;

    setState(() {
      _actionBusy = true;
      _localError = null;
      _notice = null;
    });
    try {
      if (widget.onSetManualPath != null) {
        await widget.onSetManualPath!(tool, pickedPath);
      } else {
        await ref
            .read(downloadsProvider.notifier)
            .setToolPath(tool: tool, path: pickedPath);
      }
      if (mounted) {
        setState(() => _notice = l10n.videoToolsPathUpdated(tool));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Future<void> _handleUpdateYtDlp() async {
    final l10n = AppLocalizations.of(context)!;
    setState(() {
      _updatingYtDlp = true;
      _localError = null;
      _notice = null;
    });
    try {
      final String? output;
      if (widget.onUpdateYtDlp != null) {
        output = await widget.onUpdateYtDlp!();
      } else {
        output = await ref.read(downloadsProvider.notifier).updateYtDlp();
      }
      if (mounted) {
        final summary = (output ?? '').trim().split('\n').last.trim();
        setState(() {
          _notice = summary.isEmpty
              ? l10n.videoToolsStateReady
              : l10n.videoToolsUpdateResult(summary);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _updatingYtDlp = false);
      }
    }
  }

  Future<void> _handleRemoveTools() async {
    final confirmed = await showNovaDialog<bool>(
      context: context,
      builder: (ctx) {
        final dL10n = AppLocalizations.of(ctx)!;
        return NovaDialogShell(
          width: 420,
          title: dL10n.videoToolsRemoveConfirmTitle,
          body: Text(
            dL10n.videoToolsRemoveConfirmBody,
            style: NovaType.style(
              size: NovaType.body,
              color: ctx.novaColors.textSecondary,
              height: 1.45,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(dL10n.btnCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              child: Text(dL10n.btnRemoveTools),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _actionBusy = true;
      _localError = null;
      _notice = null;
    });
    try {
      if (widget.onRemoveTools != null) {
        await widget.onRemoveTools!();
      } else {
        await ref.read(downloadsProvider.notifier).removeTools();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _localError = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => _actionBusy = false);
      }
    }
  }

  Widget _buildManualPickerButton(
    AppLocalizations l10n,
    ToolStatus status,
  ) {
    final jobTool = status.job.tool;
    String? singleTarget;
    if (jobTool == 'yt-dlp' || jobTool == 'ffmpeg') {
      singleTarget = jobTool;
    } else if (!status.ytDlpInstalled && status.ffmpegInstalled) {
      singleTarget = 'yt-dlp';
    } else if (status.ytDlpInstalled && !status.ffmpegInstalled) {
      singleTarget = 'ffmpeg';
    }

    if (singleTarget != null) {
      final tool = singleTarget;
      return TextButton(
        onPressed: _actionBusy ? null : () => _handleChooseManualFile(tool),
        child: Text(l10n.btnChooseFileManually),
      );
    }

    return PopupMenuButton<String>(
      enabled: !_actionBusy,
      onSelected: _handleChooseManualFile,
      itemBuilder: (_) => const <PopupMenuEntry<String>>[
        PopupMenuItem<String>(value: 'yt-dlp', child: Text('yt-dlp')),
        PopupMenuItem<String>(value: 'ffmpeg', child: Text('ffmpeg')),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: NovaSpace.s12,
          vertical: NovaSpace.s8,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              l10n.btnChooseFileManually,
              style: NovaType.style(
                size: NovaType.tableBody,
                weight: NovaType.medium,
                color: Theme.of(context).colorScheme.primary,
              ),
            ),
            const SizedBox(width: NovaSpace.s4),
            Icon(
              Symbols.arrow_drop_down_rounded,
              size: 18,
              color: Theme.of(context).colorScheme.primary,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final status = widget.statusOverride ??
        ref.watch(downloadsProvider.select((s) => s.toolsStatus));
    _syncFallbackPoll(status);

    if (status == null) {
      if (!widget.managementMode) {
        return const SizedBox.shrink();
      }
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: NovaSpace.s12),
        child: LinearProgressIndicator(minHeight: 4),
      );
    }

    final job = status.job;
    final hasError = _localError != null || job.isError;
    final errorMessage = _localError ?? job.error;

    Widget banner;
    if (job.isRunning) {
      banner = _buildInstallingCard(l10n, scheme, nova, job);
    } else if (hasError) {
      banner = _buildErrorCard(l10n, scheme, nova, status, errorMessage);
    } else if (status.isReady) {
      banner = _buildReadyCard(l10n, nova, status);
    } else {
      banner = _buildMissingCard(l10n, scheme, nova, status);
    }

    if (!widget.managementMode) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          banner,
          if (_notice != null) ...<Widget>[
            const SizedBox(height: NovaSpace.s8),
            Text(
              _notice!,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.statusDone,
              ),
            ),
          ],
        ],
      );
    }

    // Management mode (Options -> Video tab)
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        banner,
        const SizedBox(height: NovaSpace.s16),
        _buildToolDetailRow(
          l10n: l10n,
          nova: nova,
          scheme: scheme,
          name: 'yt-dlp',
          info: status.ytDlp,
        ),
        const SizedBox(height: NovaSpace.s8),
        _buildToolDetailRow(
          l10n: l10n,
          nova: nova,
          scheme: scheme,
          name: 'ffmpeg',
          info: status.ffmpeg,
        ),
        if (_notice != null) ...<Widget>[
          const SizedBox(height: NovaSpace.s12),
          Text(
            _notice!,
            style: NovaType.style(
              size: NovaType.caption,
              color: nova.statusDone,
            ),
          ),
        ],
        if (status.ytDlpInstalled || status.ffmpegInstalled) ...<Widget>[
          const SizedBox(height: NovaSpace.s16),
          Wrap(
            spacing: NovaSpace.s8,
            runSpacing: NovaSpace.s8,
            children: <Widget>[
              if (status.ytDlpInstalled)
                OutlinedButton.icon(
                  onPressed: (_updatingYtDlp || job.isRunning)
                      ? null
                      : _handleUpdateYtDlp,
                  icon: const Icon(Symbols.update_rounded, size: 18),
                  label: Text(
                    _updatingYtDlp
                        ? l10n.btnUpdatingYtDlp
                        : l10n.btnCheckForUpdate,
                  ),
                ),
              OutlinedButton.icon(
                onPressed:
                    (_actionBusy || job.isRunning) ? null : _handleRemoveTools,
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: BorderSide(color: scheme.error.withValues(alpha: 0.5)),
                ),
                icon: const Icon(Symbols.delete_outline_rounded, size: 18),
                label: Text(l10n.btnRemoveTools),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildMissingCard(
    AppLocalizations l10n,
    ColorScheme scheme,
    NovaColors nova,
    ToolStatus status,
  ) {
    return Container(
      padding: const EdgeInsets.all(NovaSpace.s12),
      decoration: BoxDecoration(
        color: nova.statusWarning.withValues(alpha: 0.10),
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(
          color: nova.statusWarning.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Symbols.download_for_offline_rounded,
                size: NovaDimens.iconTable,
                color: nova.statusWarning,
              ),
              const SizedBox(width: NovaSpace.s8),
              Expanded(
                child: Text(
                  l10n.videoToolsHelperIntro,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    color: nova.textPrimary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: NovaSpace.s12),
          Wrap(
            spacing: NovaSpace.s8,
            runSpacing: NovaSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _actionBusy ? null : _handleInstall,
                icon: const Icon(Symbols.download_rounded, size: 18),
                label: Text(l10n.btnInstallNow),
              ),
              _buildManualPickerButton(l10n, status),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInstallingCard(
    AppLocalizations l10n,
    ColorScheme scheme,
    NovaColors nova,
    ToolInstallJob job,
  ) {
    final toolLabel = job.tool.isEmpty ? 'yt-dlp' : job.tool;
    final stageLabel = switch (job.state) {
      'extracting' => l10n.videoToolsStateExtracting(toolLabel),
      'verifying' => l10n.videoToolsStateVerifying(toolLabel),
      _ => l10n.videoToolsStateDownloading(toolLabel),
    };
    final showMetrics = job.state == 'downloading' &&
        (job.bytesDone > 0 || job.bytesTotal > 0 || job.speedBps > 0);

    return Container(
      padding: const EdgeInsets.all(NovaSpace.s12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Symbols.downloading_rounded,
                size: NovaDimens.iconTable,
                color: scheme.primary,
              ),
              const SizedBox(width: NovaSpace.s8),
              Expanded(
                child: Text(
                  stageLabel,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    weight: NovaType.semiBold,
                    color: nova.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: _actionBusy ? null : _handleCancel,
                child: Text(l10n.btnCancel),
              ),
            ],
          ),
          const SizedBox(height: NovaSpace.s8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: job.progressFraction,
              minHeight: 6,
            ),
          ),
          if (showMetrics) ...<Widget>[
            const SizedBox(height: NovaSpace.s8),
            Text(
              formatToolProgressText(job, l10n),
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textSecondary,
                tabularFigures: true,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildErrorCard(
    AppLocalizations l10n,
    ColorScheme scheme,
    NovaColors nova,
    ToolStatus status,
    String errorMessage,
  ) {
    return Container(
      padding: const EdgeInsets.all(NovaSpace.s12),
      decoration: BoxDecoration(
        color: scheme.errorContainer.withValues(alpha: 0.35),
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(color: scheme.error.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(
                Symbols.error_rounded,
                size: NovaDimens.iconTable,
                color: scheme.error,
              ),
              const SizedBox(width: NovaSpace.s8),
              Expanded(
                child: Text(
                  errorMessage.isEmpty ? l10n.statusError : errorMessage,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    color: nova.textPrimary,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: NovaSpace.s12),
          Wrap(
            spacing: NovaSpace.s8,
            runSpacing: NovaSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              FilledButton.icon(
                onPressed: _actionBusy ? null : _handleInstall,
                icon: const Icon(Symbols.refresh_rounded, size: 18),
                label: Text(l10n.btnRetry),
              ),
              _buildManualPickerButton(l10n, status),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReadyCard(
    AppLocalizations l10n,
    NovaColors nova,
    ToolStatus status,
  ) {
    final versions = <String>[
      if (status.ytDlp.version.isNotEmpty) 'yt-dlp ${status.ytDlp.version}',
      if (status.ffmpeg.version.isNotEmpty) 'ffmpeg ${status.ffmpeg.version}',
    ].join('  •  ');

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: NovaSpace.s12,
        vertical: NovaSpace.s8,
      ),
      decoration: BoxDecoration(
        color: nova.statusDone.withValues(alpha: 0.10),
        borderRadius: NovaRadius.cardBorder,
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
            fill: 1.0,
          ),
          const SizedBox(width: NovaSpace.s8),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: NovaSpace.s8,
              vertical: 2,
            ),
            decoration: BoxDecoration(
              color: nova.statusDone.withValues(alpha: 0.16),
              borderRadius: NovaRadius.smallBorder,
            ),
            child: Text(
              l10n.videoToolsStateReady,
              style: NovaType.style(
                size: NovaType.caption,
                weight: NovaType.semiBold,
                color: nova.statusDone,
              ),
            ),
          ),
          if (versions.isNotEmpty) ...<Widget>[
            const SizedBox(width: NovaSpace.s8),
            Expanded(
              child: Text(
                versions,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildToolDetailRow({
    required AppLocalizations l10n,
    required NovaColors nova,
    required ColorScheme scheme,
    required String name,
    required ToolBinaryInfo info,
  }) {
    return Container(
      padding: const EdgeInsets.all(NovaSpace.s12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: NovaRadius.cardBorder,
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            info.installed
                ? Symbols.check_circle_rounded
                : Symbols.cancel_rounded,
            size: NovaDimens.iconTable,
            color: info.installed ? nova.statusDone : nova.textMuted,
            fill: info.installed ? 1.0 : 0.0,
          ),
          const SizedBox(width: NovaSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      name,
                      style: NovaType.style(
                        size: NovaType.tableBody,
                        weight: NovaType.semiBold,
                        color: nova.textPrimary,
                      ),
                    ),
                    const SizedBox(width: NovaSpace.s8),
                    Expanded(
                      child: Text(
                        info.installed
                            ? (info.version.isEmpty
                                ? l10n.videoToolsStateReady
                                : info.version)
                            : l10n.videoToolsNotInstalled,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NovaType.style(
                          size: NovaType.caption,
                          color: info.installed
                              ? nova.statusDone
                              : nova.textMuted,
                        ),
                      ),
                    ),
                  ],
                ),
                if (info.path.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    info.path,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                    style: NovaType.style(
                      size: NovaType.caption,
                      color: nova.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: NovaSpace.s8),
          OutlinedButton(
            onPressed: _actionBusy ? null : () => _handleChooseManualFile(name),
            child: Text(l10n.btnBrowse),
          ),
        ],
      ),
    );
  }
}
