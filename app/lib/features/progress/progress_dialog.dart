/// Per-download progress dialog featuring a percent ring + thick rounded
/// progress bar, rounded multi-segment map, two-column details grid,
/// "Open when done" toggle, and live per-download speed cap.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Displays live transfer telemetry and per-connection segment ranges for one
/// download.
class DownloadProgressDialog extends ConsumerStatefulWidget {
  const DownloadProgressDialog({
    super.key,
    required this.downloadId,
  });

  final String downloadId;

  @override
  ConsumerState<DownloadProgressDialog> createState() =>
      _DownloadProgressDialogState();
}

class _DownloadProgressDialogState
    extends ConsumerState<DownloadProgressDialog> {
  late final TextEditingController _limitCtrl;
  bool _initializedLimit = false;

  @override
  void initState() {
    super.initState();
    _limitCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    super.dispose();
  }

  Future<void> _applyLimit() async {
    final kb = int.tryParse(_limitCtrl.text.trim()) ?? 0;
    final bps = kb > 0 ? kb * 1024 : 0;
    await ref
        .read(downloadsProvider.notifier)
        .setDownloadSpeedLimit(widget.downloadId, bps);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final item = ref.watch(downloadByIdProvider(widget.downloadId));
    final segments = ref.watch(segmentsByIdProvider(widget.downloadId));
    final openWhenDone = ref.watch(
      downloadsProvider
          .select((s) => s.openWhenDoneIds.contains(widget.downloadId)),
    );
    final nova = context.novaColors;

    if (item == null) {
      return NovaDialogShell(
        width: 440,
        title: l10n.dialogProgressTitle,
        body: Text(
          l10n.progressDownloadMissing,
          style: NovaType.style(size: NovaType.body, color: nova.textSecondary),
        ),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.btnClose),
          ),
        ],
      );
    }

    if (!_initializedLimit) {
      _initializedLimit = true;
      _limitCtrl.text =
          item.speedLimit > 0 ? '${item.speedLimit ~/ 1024}' : '0';
    }

    final pctStr = (item.progressFraction * 100).toStringAsFixed(1);
    final pctInt = (item.progressFraction * 100).round();
    final activeConns = item.activeConns > 0
        ? item.activeConns
        : segments.where((s) => s.state == 'running').length;

    final Color accentColor = switch (item.status) {
      'completed' => nova.statusDone,
      'paused' => nova.statusWarning,
      'error' => nova.statusError,
      _ => nova.statusActive,
    };

    return NovaDialogShell(
      title: l10n.dialogProgressTitle,
      leading: CategoryIconTile(
        category: item.category,
        icon: iconForCategory(item.category),
      ),
      body: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Hero percent ring + thick rounded progress bar card
          NovaSectionCard(
            child: Row(
              children: <Widget>[
                PercentRing(
                  fraction: item.progressFraction,
                  label: '$pctInt%',
                  color: accentColor,
                ),
                const SizedBox(width: NovaSpace.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NovaType.style(
                          size: NovaType.body,
                          weight: NovaType.semiBold,
                          color: nova.textPrimary,
                        ),
                      ),
                      const SizedBox(height: NovaSpace.s4),
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          item.finalUrl.isNotEmpty ? item.finalUrl : item.url,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NovaType.style(
                            size: NovaType.caption,
                            color: nova.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: NovaSpace.s12),
                      ClipRRect(
                        borderRadius: NovaRadius.smallBorder,
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: item.progressFraction),
                          duration: NovaMotion.progress,
                          curve: NovaMotion.curve,
                          builder: (context, value, _) {
                            return LinearProgressIndicator(
                              value: item.totalSize < 0 && item.isDownloading
                                  ? null
                                  : value,
                              minHeight: 10,
                              backgroundColor: nova.segmentTrack,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(accentColor),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: NovaSpace.s16),
          // Rounded multi-segment map card
          NovaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      l10n.labelConnectionSegments,
                      style: NovaType.style(
                        size: NovaType.tableBody,
                        weight: NovaType.semiBold,
                        color: nova.textPrimary,
                      ),
                    ),
                    Text(
                      segments.isEmpty
                          ? l10n.segmentsSingleStream
                          : l10n.segmentsSliceCount(segments.length),
                      style: NovaType.style(
                        size: NovaType.caption,
                        color: nova.textMuted,
                        tabularFigures: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: NovaSpace.s12),
                Semantics(
                  label: l10n.segmentsBarSemantics(segments.length, pctStr),
                  child: SegmentsBar(
                    totalSize: item.totalSize,
                    downloaded: item.downloaded,
                    segments: segments,
                    completed: item.isCompleted,
                  ),
                ),
                if (segments.isNotEmpty) ...<Widget>[
                  const SizedBox(height: NovaSpace.s12),
                  SegmentsGrid(segments: segments),
                ],
              ],
            ),
          ),
          const SizedBox(height: NovaSpace.s16),
          // Two-column details grid with muted labels
          NovaSectionCard(
            child: Column(
              children: <Widget>[
                DetailsGridRow(
                  leftLabel: l10n.metricStatus,
                  leftValue: item.isDownloading && item.diskStalled
                      ? l10n.statusDiskSlowWaiting
                      : formatStatusLabel(item.status, l10n),
                  rightLabel: l10n.metricConnections,
                  rightValue: '$activeConns / ${item.maxConns}',
                ),
                const SizedBox(height: NovaSpace.s12),
                DetailsGridRow(
                  leftLabel: l10n.metricDownloaded,
                  leftValue:
                      '${formatBytes(item.downloaded, unknownLabel: l10n.sizeUnknown)} / '
                      '${formatBytes(item.totalSize, unknownLabel: l10n.sizeUnknown)}',
                  rightLabel: l10n.metricTransferRate,
                  rightValue: item.isDownloading && item.diskStalled
                      ? l10n.statusDiskSlowWaiting
                      : formatSpeed(item.speedBps),
                ),
                const SizedBox(height: NovaSpace.s12),
                DetailsGridRow(
                  leftLabel: l10n.metricTimeLeft,
                  leftValue: formatEta(item.etaSeconds),
                  rightLabel: l10n.metricSegments,
                  rightValue: '${segments.isEmpty ? 1 : segments.length}',
                ),
              ],
            ),
          ),
          const SizedBox(height: NovaSpace.s16),
          // Open when done + per-download speed limit row
          Row(
            children: <Widget>[
              InkWell(
                borderRadius: NovaRadius.smallBorder,
                onTap: () => ref
                    .read(downloadsProvider.notifier)
                    .setOpenWhenDone(widget.downloadId, !openWhenDone),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: NovaSpace.s4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Checkbox(
                        value: openWhenDone,
                        onChanged: (v) => ref
                            .read(downloadsProvider.notifier)
                            .setOpenWhenDone(widget.downloadId, v ?? false),
                      ),
                      const SizedBox(width: NovaSpace.s8),
                      Text(
                        l10n.labelOpenWhenDone,
                        style: NovaType.style(
                          size: NovaType.tableBody,
                          color: nova.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Spacer(),
              Text(
                l10n.labelSpeedLimitKBs,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.textMuted,
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              SizedBox(
                width: 84,
                child: Semantics(
                  label: l10n.semanticsPerDownloadSpeedLimit,
                  textField: true,
                  child: TextField(
                    controller: _limitCtrl,
                    keyboardType: TextInputType.number,
                    onSubmitted: (_) => _applyLimit(),
                    decoration: const InputDecoration(hintText: '0'),
                  ),
                ),
              ),
              const SizedBox(width: NovaSpace.s8),
              OutlinedButton(
                onPressed: _applyLimit,
                child: Text(l10n.btnApply),
              ),
            ],
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.btnHide),
        ),
        if (!item.isCompleted)
          OutlinedButton(
            onPressed: () async {
              await ref
                  .read(downloadsProvider.notifier)
                  .cancelId(widget.downloadId);
              if (context.mounted) Navigator.of(context).pop();
            },
            child: Text(l10n.btnCancel),
          ),
        if (!item.isCompleted)
          FilledButton.icon(
            onPressed: () {
              final notifier = ref.read(downloadsProvider.notifier);
              if (item.isDownloading) {
                notifier.pauseIds(<String>[item.id]);
              } else {
                notifier.resumeIds(<String>[item.id]);
              }
            },
            icon: Icon(
              item.isDownloading
                  ? Symbols.pause_rounded
                  : Symbols.play_arrow_rounded,
              size: NovaDimens.iconTable,
            ),
            label: Text(
              item.isDownloading ? l10n.actionPause : l10n.actionResume,
            ),
          ),
      ],
    );
  }
}

class PercentRing extends StatelessWidget {
  const PercentRing({
    super.key,
    required this.fraction,
    required this.label,
    required this.color,
  });

  final double fraction;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    return SizedBox(
      width: 68,
      height: 68,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: fraction.clamp(0.0, 1.0)),
        duration: NovaMotion.progress,
        curve: NovaMotion.curve,
        builder: (context, value, _) {
          return CustomPaint(
            painter: _RingPainter(
              fraction: value,
              color: color,
              trackColor: nova.segmentTrack,
            ),
            child: Center(
              child: Text(
                label,
                style: NovaType.style(
                  size: NovaType.dialogTitle,
                  weight: NovaType.semiBold,
                  color: nova.textPrimary,
                  tabularFigures: true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - stroke) / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (fraction > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        2 * math.pi * fraction,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RingPainter oldDelegate) {
    return oldDelegate.fraction != fraction ||
        oldDelegate.color != color ||
        oldDelegate.trackColor != trackColor;
  }
}

class DetailsGridRow extends StatelessWidget {
  const DetailsGridRow({
    super.key,
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
  });

  final String leftLabel;
  final String leftValue;
  final String rightLabel;
  final String rightValue;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(child: _DetailCell(label: leftLabel, value: leftValue)),
        const SizedBox(width: NovaSpace.s16),
        Expanded(child: _DetailCell(label: rightLabel, value: rightValue)),
      ],
    );
  }
}

class _DetailCell extends StatelessWidget {
  const _DetailCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: NovaType.style(
            size: NovaType.caption,
            color: nova.textMuted,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NovaType.style(
            size: NovaType.tableBody,
            weight: NovaType.medium,
            color: nova.textPrimary,
            tabularFigures: true,
          ),
        ),
      ],
    );
  }
}

/// Compact 2-column grid showing up to 8 slices at a glance (scrollable with a
/// visible scrollbar when > 8 slices).
class SegmentsGrid extends StatefulWidget {
  const SegmentsGrid({super.key, required this.segments});

  final List<SegmentInfo> segments;

  @override
  State<SegmentsGrid> createState() => _SegmentsGridState();
}

class _SegmentsGridState extends State<SegmentsGrid> {
  final ScrollController _ctrl = ScrollController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final segs = widget.segments;
    final rowCount = (segs.length + 1) ~/ 2;

    Widget buildTile(int index) {
      final seg = segs[index];
      final segPct = seg.length > 0
          ? (seg.downloaded / seg.length * 100).clamp(0, 100)
          : 0.0;
      final dotColor = seg.state == 'done'
          ? nova.statusDone
          : (seg.state == 'running' ? nova.statusActive : nova.textMuted);

      return Row(
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
          ),
          const SizedBox(width: NovaSpace.s4),
          SizedBox(
            width: 22,
            child: Text(
              '#${index + 1}',
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textMuted,
                tabularFigures: true,
              ),
            ),
          ),
          Expanded(
            child: Text(
              formatBytes(seg.downloaded, unknownLabel: l10n.sizeUnknown),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textSecondary,
                tabularFigures: true,
              ),
            ),
          ),
          Text(
            '${segPct.toStringAsFixed(0)}%',
            style: NovaType.style(
              size: NovaType.caption,
              weight: NovaType.medium,
              color: dotColor,
              tabularFigures: true,
            ),
          ),
        ],
      );
    }

    final listView = ListView.builder(
      controller: _ctrl,
      shrinkWrap: true,
      itemCount: rowCount,
      itemExtent: 24,
      itemBuilder: (context, row) {
        final leftIdx = row * 2;
        final rightIdx = leftIdx + 1;
        return Row(
          children: <Widget>[
            Expanded(child: buildTile(leftIdx)),
            const SizedBox(width: NovaSpace.s16),
            Expanded(
              child: rightIdx < segs.length
                  ? buildTile(rightIdx)
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );

    if (rowCount <= 4) {
      return listView;
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 96),
      child: Scrollbar(
        controller: _ctrl,
        thumbVisibility: true,
        child: listView,
      ),
    );
  }
}

/// Horizontal multi-segment progress map painting each connection's byte range
/// inside its own distinct rounded mini-track pill.
class SegmentsBar extends StatelessWidget {
  const SegmentsBar({
    super.key,
    required this.totalSize,
    required this.downloaded,
    required this.segments,
    required this.completed,
  });

  final int totalSize;
  final int downloaded;
  final List<SegmentInfo> segments;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    final textDirection = Directionality.of(context);
    return SizedBox(
      height: 22,
      child: CustomPaint(
        painter: _SegmentsBarPainter(
          totalSize: totalSize,
          downloaded: downloaded,
          segments: segments,
          completed: completed,
          textDirection: textDirection,
          activeColor: nova.statusActive,
          doneColor: nova.statusDone,
          failedColor: nova.statusError,
          trackColor: nova.segmentTrack,
        ),
      ),
    );
  }
}

class _SegmentsBarPainter extends CustomPainter {
  _SegmentsBarPainter({
    required this.totalSize,
    required this.downloaded,
    required this.segments,
    required this.completed,
    required this.textDirection,
    required this.activeColor,
    required this.doneColor,
    required this.failedColor,
    required this.trackColor,
  });

  final int totalSize;
  final int downloaded;
  final List<SegmentInfo> segments;
  final bool completed;
  final TextDirection textDirection;
  final Color activeColor;
  final Color doneColor;
  final Color failedColor;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final isRtl = textDirection == TextDirection.rtl;
    if (isRtl) {
      canvas.save();
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }

    const r = Radius.circular(NovaRadius.small);

    if (completed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, r),
        Paint()..color = doneColor,
      );
      if (isRtl) canvas.restore();
      return;
    }

    if (totalSize <= 0 || segments.isEmpty) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, r),
        Paint()..color = trackColor,
      );
      if (totalSize > 0 && downloaded > 0) {
        final w = (downloaded / totalSize).clamp(0.0, 1.0) * size.width;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, size.height), r),
          Paint()..color = activeColor,
        );
      }
      if (isRtl) canvas.restore();
      return;
    }

    const gap = 4.0;
    final trackPaint = Paint()..color = trackColor;

    for (var i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg.end < seg.start) continue;
      final startX = (seg.start / totalSize).clamp(0.0, 1.0) * size.width;
      final endX = ((seg.end + 1) / totalSize).clamp(0.0, 1.0) * size.width;
      final left = i == 0 ? 0.0 : startX + gap / 2;
      final right = i == segments.length - 1 ? size.width : endX - gap / 2;
      final segWidth = (right - left).clamp(0.0, size.width);
      if (segWidth <= 1) continue;

      final sliceRect = Rect.fromLTWH(left, 0, segWidth, size.height);
      final sliceRRect = RRect.fromRectAndRadius(sliceRect, const Radius.circular(5));
      canvas.drawRRect(sliceRRect, trackPaint);

      final segLen = seg.length;
      final filledFrac =
          segLen > 0 ? (seg.downloaded / segLen).clamp(0.0, 1.0) : 0.0;
      final fillWidth = segWidth * filledFrac;

      final fillColor = switch (seg.state) {
        'done' => doneColor,
        'failed' => failedColor,
        _ => activeColor,
      };

      if (fillWidth > 1) {
        canvas.save();
        canvas.clipRRect(sliceRRect);
        canvas.drawRect(
          Rect.fromLTWH(left, 0, fillWidth, size.height),
          Paint()..color = fillColor,
        );
        canvas.restore();
      }
    }

    if (isRtl) canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SegmentsBarPainter oldDelegate) {
    return oldDelegate.totalSize != totalSize ||
        oldDelegate.downloaded != downloaded ||
        oldDelegate.completed != completed ||
        oldDelegate.textDirection != textDirection ||
        oldDelegate.segments != segments;
  }
}
