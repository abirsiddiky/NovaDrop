/// Virtualized, sortable, resizable-column desktop download table with
/// right-click column chooser, 44 px rows, colored category icon tiles,
/// animated 6 px progress bars, relative timestamps, and empty state.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import 'downloads_provider.dart';

/// Callbacks triggered from download rows, empty state, and context menus.
class DownloadRowActions {
  const DownloadRowActions({
    required this.onOpen,
    required this.onOpenFolder,
    required this.onResume,
    required this.onStop,
    required this.onRedownload,
    required this.onDelete,
    required this.onMoveToQueue,
    required this.onCopyAddress,
    required this.onProperties,
    required this.onOpenProgress,
    this.onAddUrl,
    this.onPasteFromClipboard,
  });

  final void Function(DownloadItem item) onOpen;
  final void Function(DownloadItem item) onOpenFolder;
  final void Function(List<String> ids) onResume;
  final void Function(List<String> ids) onStop;
  final void Function(DownloadItem item) onRedownload;
  final void Function(List<String> ids) onDelete;
  final void Function(List<String> ids, String queueId) onMoveToQueue;
  final void Function(DownloadItem item) onCopyAddress;
  final void Function(DownloadItem item) onProperties;
  final void Function(DownloadItem item) onOpenProgress;
  final VoidCallback? onAddUrl;
  final VoidCallback? onPasteFromClipboard;
}

/// Identifiers for toggleable table columns.
enum DownloadTableColumn {
  fileName,
  size,
  status,
  timeLeft,
  transferRate,
  lastTry,
  description,
}

/// High-performance virtualized table designed for 5,000+ rows.
class DownloadTable extends ConsumerStatefulWidget {
  const DownloadTable({
    super.key,
    required this.actions,
  });

  final DownloadRowActions actions;

  @override
  ConsumerState<DownloadTable> createState() => _DownloadTableState();
}

class _DownloadTableState extends ConsumerState<DownloadTable> {
  final ScrollController _verticalController = ScrollController();
  final ScrollController _horizontalController = ScrollController();

  // Resizable column widths chosen so all headers (including sort arrows) and
  // 3-digit MiB values render without truncation at 1180 x 720 (940 px).
  final Map<DownloadTableColumn, double> _widths = <DownloadTableColumn, double>{
    DownloadTableColumn.fileName: 226,
    DownloadTableColumn.size: 102,
    DownloadTableColumn.status: 144,
    DownloadTableColumn.timeLeft: 92,
    DownloadTableColumn.transferRate: 114,
    DownloadTableColumn.lastTry: 106,
    DownloadTableColumn.description: 140,
  };

  static const Map<DownloadTableColumn, double> _minWidths = <DownloadTableColumn, double>{
    DownloadTableColumn.fileName: 180,
    DownloadTableColumn.size: 92,
    DownloadTableColumn.status: 128,
    DownloadTableColumn.timeLeft: 80,
    DownloadTableColumn.transferRate: 104,
    DownloadTableColumn.lastTry: 78,
    DownloadTableColumn.description: 100,
  };

  final Set<DownloadTableColumn> _visibleColumns = <DownloadTableColumn>{
    ...DownloadTableColumn.values,
  };

  @override
  void dispose() {
    _verticalController.dispose();
    _horizontalController.dispose();
    super.dispose();
  }

  void _resizeColumn(DownloadTableColumn col, double delta) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final signedDelta = isRtl ? -delta : delta;
    setState(() {
      final minW = _minWidths[col] ?? 80;
      _widths[col] = ((_widths[col] ?? 100) + signedDelta).clamp(minW, 720);
    });
  }

  Future<void> _showColumnChooser(Offset globalPos) async {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final toggleable = <(DownloadTableColumn, String)>[
      (DownloadTableColumn.size, l10n.colSize),
      (DownloadTableColumn.status, l10n.colStatus),
      (DownloadTableColumn.timeLeft, l10n.colTimeLeft),
      (DownloadTableColumn.transferRate, l10n.colTransferRate),
      (DownloadTableColumn.lastTry, l10n.colLastTry),
      (DownloadTableColumn.description, l10n.colDescription),
    ];

    final picked = await showMenu<DownloadTableColumn>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: <PopupMenuEntry<DownloadTableColumn>>[
        PopupMenuItem<DownloadTableColumn>(
          enabled: false,
          height: 30,
          child: Text(
            l10n.menuColumnsHeader,
            style: NovaType.style(
              size: NovaType.caption,
              weight: NovaType.semiBold,
              color: nova.textMuted,
            ),
          ),
        ),
        const PopupMenuDivider(height: 1),
        for (final entry in toggleable)
          CheckedPopupMenuItem<DownloadTableColumn>(
            value: entry.$1,
            checked: _visibleColumns.contains(entry.$1),
            child: Text(entry.$2),
          ),
      ],
    );

    if (picked == null || !mounted) return;
    setState(() {
      if (_visibleColumns.contains(picked)) {
        _visibleColumns.remove(picked);
      } else {
        _visibleColumns.add(picked);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final ids = ref.watch(visibleDownloadIdsProvider);
    final sortCol = ref.watch(downloadsProvider.select((s) => s.sortColumn));
    final sortAsc = ref.watch(downloadsProvider.select((s) => s.sortAscending));
    final scheme = Theme.of(context).colorScheme;

    final activeCols = DownloadTableColumn.values
        .where(_visibleColumns.contains)
        .toList(growable: false);

    return Container(
      color: scheme.surface,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final baseWidth = activeCols.fold<double>(
            NovaSpace.s16,
            (sum, c) => sum + (_widths[c] ?? 100),
          );
          final overflows = baseWidth > constraints.maxWidth;
          final effectiveWidth =
              overflows ? baseWidth : constraints.maxWidth;

          // Distribute any surplus width cleanly to File name & Description
          // so the table always fills the viewport without trailing dead space.
          final extra =
              overflows ? 0.0 : (constraints.maxWidth - baseWidth).clamp(0.0, 4000.0);
          final hasDesc = _visibleColumns.contains(DownloadTableColumn.description);
          final resolvedWidths = <DownloadTableColumn, double>{
            for (final c in activeCols)
              c: (_widths[c] ?? 100) +
                  (c == DownloadTableColumn.fileName
                      ? (hasDesc ? extra * 0.65 : extra)
                      : (c == DownloadTableColumn.description ? extra * 0.35 : 0.0)),
          };

          final tableBody = SizedBox(
            width: effectiveWidth,
            height: constraints.maxHeight,
            child: Column(
              children: <Widget>[
                _HeaderRow(
                  columns: activeCols,
                  widths: resolvedWidths,
                  sortCol: sortCol,
                  sortAsc: sortAsc,
                  onSort: (col) =>
                      ref.read(downloadsProvider.notifier).setSort(col),
                  onResize: _resizeColumn,
                  onSecondaryTap: _showColumnChooser,
                ),
                const Divider(height: 1),
                Expanded(
                  child: ids.isEmpty
                      ? _EmptyDownloadsState(
                          onAddUrl: widget.actions.onAddUrl,
                          onPasteFromClipboard:
                              widget.actions.onPasteFromClipboard,
                        )
                      : Scrollbar(
                          controller: _verticalController,
                          thumbVisibility: false,
                          child: ListView.builder(
                            controller: _verticalController,
                            itemCount: ids.length,
                            itemExtent: NovaDimens.tableRowHeight,
                            itemBuilder: (context, index) {
                              final id = ids[index];
                              return DownloadTableRow(
                                key: ValueKey<String>(id),
                                downloadId: id,
                                visibleOrder: ids,
                                columns: activeCols,
                                widths: resolvedWidths,
                                actions: widget.actions,
                              );
                            },
                          ),
                        ),
                ),
              ],
            ),
          );

          // Thin overlay horizontal scrollbar only when columns overflow.
          if (!overflows) {
            return tableBody;
          }
          return Scrollbar(
            controller: _horizontalController,
            thumbVisibility: false,
            notificationPredicate: (n) => n.metrics.axis == Axis.horizontal,
            child: SingleChildScrollView(
              controller: _horizontalController,
              scrollDirection: Axis.horizontal,
              child: tableBody,
            ),
          );
        },
      ),
    );
  }
}

class _EmptyDownloadsState extends StatelessWidget {
  const _EmptyDownloadsState({
    this.onAddUrl,
    this.onPasteFromClipboard,
  });

  final VoidCallback? onAddUrl;
  final VoidCallback? onPasteFromClipboard;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(NovaSpace.s32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Opacity(
              opacity: 0.28,
              child: Image.asset(
                kNovaLogoMarkAsset,
                width: 56,
                height: 56,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.medium,
              ),
            ),
            const SizedBox(height: NovaSpace.s16),
            Text(
              l10n.emptyDownloadsTitle,
              style: NovaType.style(
                size: NovaType.pageTitle,
                weight: NovaType.semiBold,
                color: nova.textPrimary,
              ),
            ),
            const SizedBox(height: NovaSpace.s8),
            Text(
              l10n.emptyDownloadsSubtitle,
              textAlign: TextAlign.center,
              style: NovaType.style(
                size: NovaType.body,
                color: nova.textMuted,
              ),
            ),
            if (onAddUrl != null || onPasteFromClipboard != null) ...<Widget>[
              const SizedBox(height: NovaSpace.s24),
              Wrap(
                spacing: NovaSpace.s12,
                runSpacing: NovaSpace.s8,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  if (onAddUrl != null)
                    FilledButton.icon(
                      onPressed: onAddUrl,
                      icon: const Icon(
                        Symbols.add_link_rounded,
                        size: NovaDimens.iconTable,
                      ),
                      label: Text(l10n.actionAddUrl),
                    ),
                  if (onPasteFromClipboard != null)
                    OutlinedButton.icon(
                      onPressed: onPasteFromClipboard,
                      icon: const Icon(
                        Symbols.content_paste_rounded,
                        size: NovaDimens.iconTable,
                      ),
                      label: Text(l10n.btnPasteFromClipboard),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _HeaderRow extends StatelessWidget {
  const _HeaderRow({
    required this.columns,
    required this.widths,
    required this.sortCol,
    required this.sortAsc,
    required this.onSort,
    required this.onResize,
    required this.onSecondaryTap,
  });

  final List<DownloadTableColumn> columns;
  final Map<DownloadTableColumn, double> widths;
  final DownloadSortColumn sortCol;
  final bool sortAsc;
  final void Function(DownloadSortColumn col) onSort;
  final void Function(DownloadTableColumn col, double delta) onResize;
  final void Function(Offset globalPos) onSecondaryTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    (String, DownloadSortColumn, AlignmentGeometry) metaFor(DownloadTableColumn id) {
      switch (id) {
        case DownloadTableColumn.fileName:
          return (
            l10n.colFileName,
            DownloadSortColumn.fileName,
            AlignmentDirectional.centerStart,
          );
        case DownloadTableColumn.size:
          return (
            l10n.colSize,
            DownloadSortColumn.size,
            AlignmentDirectional.centerEnd,
          );
        case DownloadTableColumn.status:
          return (
            l10n.colStatus,
            DownloadSortColumn.status,
            AlignmentDirectional.centerStart,
          );
        case DownloadTableColumn.timeLeft:
          return (
            l10n.colTimeLeft,
            DownloadSortColumn.timeLeft,
            AlignmentDirectional.centerEnd,
          );
        case DownloadTableColumn.transferRate:
          return (
            l10n.colTransferRate,
            DownloadSortColumn.transferRate,
            AlignmentDirectional.centerEnd,
          );
        case DownloadTableColumn.lastTry:
          return (
            l10n.colLastTry,
            DownloadSortColumn.lastTry,
            AlignmentDirectional.centerStart,
          );
        case DownloadTableColumn.description:
          return (
            l10n.colDescription,
            DownloadSortColumn.description,
            AlignmentDirectional.centerStart,
          );
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (d) => onSecondaryTap(d.globalPosition),
      child: Container(
        height: NovaDimens.tableHeaderHeight,
        color: scheme.surfaceContainerLow,
        padding: const EdgeInsetsDirectional.symmetric(horizontal: NovaSpace.s8),
        child: Row(
          children: <Widget>[
            for (var idx = 0; idx < columns.length; idx++)
              Builder(
                builder: (context) {
                  final colId = columns[idx];
                  final isLast = idx == columns.length - 1;
                  final (label, sortKey, align) = metaFor(colId);
                  final isSorted = sortCol == sortKey;
                  return SizedBox(
                    width: widths[colId] ?? 100,
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: InkWell(
                            onTap: () => onSort(sortKey),
                            borderRadius: NovaRadius.smallBorder,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.symmetric(
                                horizontal: NovaSpace.s8,
                                vertical: NovaSpace.s4,
                              ),
                              child: Align(
                                alignment: align,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: NovaType.style(
                                          size: NovaType.caption,
                                          weight: isSorted
                                              ? NovaType.semiBold
                                              : NovaType.medium,
                                          color: isSorted
                                              ? nova.textPrimary
                                              : nova.textSecondary,
                                        ),
                                      ),
                                    ),
                                    if (isSorted) ...<Widget>[
                                      const SizedBox(width: NovaSpace.s4),
                                      Icon(
                                        sortAsc
                                            ? Symbols.arrow_upward_rounded
                                            : Symbols.arrow_downward_rounded,
                                        size: 14,
                                        color: scheme.primary,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (!isLast)
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeColumn,
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onHorizontalDragUpdate: (details) =>
                                  onResize(colId, details.delta.dx),
                              child: Container(
                                width: 8,
                                height: 18,
                                alignment: AlignmentDirectional.center,
                                child: Container(
                                  width: 1,
                                  color: nova.textMuted.withValues(alpha: 0.28),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// Single virtualized 44 px download row subscribing strictly to its own item ID.
class DownloadTableRow extends ConsumerStatefulWidget {
  const DownloadTableRow({
    super.key,
    required this.downloadId,
    required this.visibleOrder,
    required this.columns,
    required this.widths,
    required this.actions,
  });

  final String downloadId;
  final List<String> visibleOrder;
  final List<DownloadTableColumn> columns;
  final Map<DownloadTableColumn, double> widths;
  final DownloadRowActions actions;

  @override
  ConsumerState<DownloadTableRow> createState() => _DownloadTableRowState();
}

class _DownloadTableRowState extends ConsumerState<DownloadTableRow> {
  bool _hovered = false;

  void _handleTap() {
    final notifier = ref.read(downloadsProvider.notifier);
    final keys = HardwareKeyboard.instance.logicalKeysPressed;
    final ctrl = keys.contains(LogicalKeyboardKey.controlLeft) ||
        keys.contains(LogicalKeyboardKey.controlRight);
    final shift = keys.contains(LogicalKeyboardKey.shiftLeft) ||
        keys.contains(LogicalKeyboardKey.shiftRight);

    if (shift) {
      notifier.selectRange(widget.downloadId, widget.visibleOrder);
    } else if (ctrl) {
      notifier.toggleSelect(widget.downloadId);
    } else {
      notifier.selectSingle(widget.downloadId);
    }
  }

  Future<void> _showContextMenu(
    BuildContext context,
    Offset globalPos,
    DownloadItem item,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final notifier = ref.read(downloadsProvider.notifier);
    var selected = ref.read(downloadsProvider).selectedIds;
    if (!selected.contains(item.id)) {
      notifier.selectSingle(item.id);
      selected = <String>{item.id};
    }
    final targetIds = selected.toList(growable: false);
    final queues = ref.read(downloadsProvider).queues;

    final choice = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        globalPos.dx,
        globalPos.dy,
        globalPos.dx + 1,
        globalPos.dy + 1,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'open',
          enabled: item.isCompleted,
          child: Text(l10n.actionOpen),
        ),
        PopupMenuItem<String>(
          value: 'open_folder',
          child: Text(l10n.actionOpenFolder),
        ),
        PopupMenuItem<String>(
          value: 'show_progress',
          child: Text(l10n.actionShowProgressWindow),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(value: 'resume', child: Text(l10n.actionResume)),
        PopupMenuItem<String>(value: 'stop', child: Text(l10n.actionStop)),
        PopupMenuItem<String>(
          value: 'redownload',
          child: Text(l10n.actionRedownload),
        ),
        const PopupMenuDivider(),
        for (final q in queues)
          PopupMenuItem<String>(
            value: 'queue:${q.id}',
            child: Text(l10n.actionMoveToQueueNamed(q.name)),
          ),
        if (queues.isNotEmpty) const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'copy_address',
          child: Text(l10n.actionCopyAddress),
        ),
        PopupMenuItem<String>(
          value: 'properties',
          child: Text(l10n.actionProperties),
        ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(value: 'delete', child: Text(l10n.actionDelete)),
      ],
    );

    if (choice == null) return;
    if (choice.startsWith('queue:')) {
      widget.actions.onMoveToQueue(targetIds, choice.substring(6));
      return;
    }
    switch (choice) {
      case 'open':
        widget.actions.onOpen(item);
      case 'open_folder':
        widget.actions.onOpenFolder(item);
      case 'show_progress':
        widget.actions.onOpenProgress(item);
      case 'resume':
        widget.actions.onResume(targetIds);
      case 'stop':
        widget.actions.onStop(targetIds);
      case 'redownload':
        widget.actions.onRedownload(item);
      case 'copy_address':
        widget.actions.onCopyAddress(item);
      case 'properties':
        widget.actions.onProperties(item);
      case 'delete':
        widget.actions.onDelete(targetIds);
    }
  }

  Widget _buildCell(DownloadTableColumn colId, DownloadItem item) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final width = widget.widths[colId] ?? 100;

    switch (colId) {
      case DownloadTableColumn.fileName:
        final host = extractUrlHost(
          item.finalUrl.isNotEmpty ? item.finalUrl : item.url,
        );
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Row(
              children: <Widget>[
                CategoryIconTile(
                  category: item.category,
                  icon: item.isTorrent
                      ? Symbols.hub_rounded
                      : iconForCategory(item.category),
                ),
                const SizedBox(width: NovaSpace.s12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        item.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NovaType.style(
                          size: NovaType.tableBody,
                          weight: NovaType.medium,
                          color: nova.textPrimary,
                          height: 1.2,
                        ),
                      ),
                      if (host.isNotEmpty)
                        Text(
                          host,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NovaType.style(
                            size: NovaType.caption,
                            color: nova.textMuted,
                            height: 1.2,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

      case DownloadTableColumn.size:
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Text(
              formatBytes(item.totalSize, unknownLabel: l10n.sizeUnknown),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.tableBody,
                color: nova.textSecondary,
                tabularFigures: true,
              ),
            ),
          ),
        );

      case DownloadTableColumn.status:
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: _StatusProgressCell(item: item),
          ),
        );

      case DownloadTableColumn.timeLeft:
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Text(
              item.isDownloading ? formatEta(item.etaSeconds) : '—',
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                color: nova.textSecondary,
                tabularFigures: true,
              ),
            ),
          ),
        );

      case DownloadTableColumn.transferRate:
        final rateText = item.isDownloading
            ? (item.diskStalled
                ? l10n.statusDiskSlowWaiting
                : formatSpeed(item.speedBps))
            : '—';
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Text(
              rateText,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                weight:
                    item.isDownloading ? NovaType.semiBold : NovaType.regular,
                color: item.isDownloading
                    ? (item.diskStalled
                        ? nova.statusWarning
                        : nova.statusActive)
                    : nova.textMuted,
                tabularFigures: true,
              ),
            ),
          ),
        );

      case DownloadTableColumn.lastTry:
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Tooltip(
              message: formatTimestamp(item.lastTryAt),
              child: Text(
                formatRelativeTime(item.lastTryAt, l10n),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.textMuted,
                  tabularFigures: true,
                ),
              ),
            ),
          ),
        );

      case DownloadTableColumn.description:
        final desc = item.isError && item.errorMessage.isNotEmpty
            ? item.errorMessage
            : (item.description.isNotEmpty
                ? item.description
                : item.errorMessage);
        return SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            child: Text(
              desc.isEmpty ? '—' : desc,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                color: item.isError ? nova.statusError : nova.textMuted,
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final item = ref.watch(downloadByIdProvider(widget.downloadId));
    if (item == null) return const SizedBox.shrink();
    final selected = ref.watch(isSelectedRowProvider(widget.downloadId));
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final pct = (item.progressFraction * 100).round();
    final statusText = formatStatusLabel(item.status, l10n);
    final bg = selected
        ? nova.rowSelected
        : (_hovered ? nova.rowHover : Colors.transparent);

    return Semantics(
      selected: selected,
      label: '${item.fileName}, $statusText, $pct%',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _handleTap,
          onDoubleTap: () {
            if (item.isCompleted) {
              widget.actions.onOpen(item);
            } else {
              widget.actions.onOpenProgress(item);
            }
          },
          onSecondaryTapUp: (details) =>
              _showContextMenu(context, details.globalPosition, item),
          child: AnimatedContainer(
            duration: NovaMotion.fast,
            curve: NovaMotion.curve,
            height: NovaDimens.tableRowHeight,
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: NovaSpace.s8,
            ),
            decoration: BoxDecoration(
              color: bg,
              border: Border(
                bottom: BorderSide(color: scheme.outlineVariant),
              ),
            ),
            child: Row(
              children: <Widget>[
                for (final colId in widget.columns) _buildCell(colId, item),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusProgressCell extends StatelessWidget {
  const _StatusProgressCell({required this.item});

  final DownloadItem item;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final pct = (item.progressFraction * 100).round();
    final statusWord = item.isDownloading && item.diskStalled
        ? l10n.statusDiskSlowWaiting
        : formatStatusLabel(item.status, l10n);

    final Color barColor = switch (item.status) {
      'completed' => nova.statusDone,
      'downloading' =>
        item.diskStalled ? nova.statusWarning : nova.statusActive,
      'paused' || 'pausing' || 'cancelling' => nova.statusWarning,
      'error' => nova.statusError,
      _ => nova.textMuted,
    };

    final Color labelColor = switch (item.status) {
      'completed' => nova.statusDone,
      'error' => nova.statusError,
      'paused' || 'pausing' || 'cancelling' => nova.statusWarning,
      'downloading' =>
        item.diskStalled ? nova.statusWarning : nova.statusActive,
      _ => nova.textMuted,
    };

    final String statusLabel = item.isCompleted
        ? l10n.statusDoneShort
        : (item.isError
            ? l10n.statusErrorShort
            : (item.isQueued || item.isCancelled ? statusWord : '$pct%'));

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                statusWord,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NovaType.style(
                  size: NovaType.caption,
                  weight: NovaType.medium,
                  color: labelColor,
                  height: 1.15,
                ),
              ),
            ),
            if (!item.isCompleted &&
                !item.isError &&
                !item.isQueued &&
                !item.isCancelled)
              Text(
                statusLabel,
                style: NovaType.style(
                  size: NovaType.caption,
                  weight: NovaType.medium,
                  color: nova.textSecondary,
                  tabularFigures: true,
                  height: 1.15,
                ),
              ),
          ],
        ),
        const SizedBox(height: NovaSpace.s4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: item.totalSize < 0 && item.isDownloading
              ? LinearProgressIndicator(
                  minHeight: 6,
                  backgroundColor: nova.segmentTrack,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                )
              : TweenAnimationBuilder<double>(
                  tween: Tween<double>(end: item.progressFraction),
                  duration: NovaMotion.progress,
                  curve: NovaMotion.curve,
                  builder: (context, value, _) {
                    return LinearProgressIndicator(
                      value: value,
                      minHeight: 6,
                      backgroundColor: nova.segmentTrack,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
