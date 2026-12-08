/// Collapsible desktop sidebar (240 px expanded / 56 px icon rail) with
/// uppercase section headers, 40 px items, start-edge brand indicator pill,
/// count badges, and an animated pulsing dot on actively running queues.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../l10n/app_localizations.dart';
import 'downloads_provider.dart';

/// Displays Categories, Status filters, and Queues with live counts and
/// collapse-to-rail toggle.
class CategorySidebar extends ConsumerWidget {
  const CategorySidebar({
    super.key,
    this.collapsed = false,
    this.onToggleCollapse,
  });

  final bool collapsed;
  final VoidCallback? onToggleCollapse;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final state = ref.watch(downloadsProvider);
    final notifier = ref.read(downloadsProvider.notifier);

    final allItems = state.byId.values;
    final totalCount = allItems.length;
    final unfinishedCount = allItems.where((d) => !d.isCompleted).length;
    final finishedCount = allItems.where((d) => d.isCompleted).length;

    final catCounts = <String, int>{};
    final queueCounts = <String, int>{};
    final activeQueues = <String>{};
    for (final d in allItems) {
      catCounts[d.category] = (catCounts[d.category] ?? 0) + 1;
      queueCounts[d.queueId] = (queueCounts[d.queueId] ?? 0) + 1;
      if (d.isDownloading) {
        activeQueues.add(d.queueId);
      }
    }

    return Container(
      color: scheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: ListView(
              padding: EdgeInsetsDirectional.symmetric(
                horizontal: collapsed ? NovaSpace.s4 : NovaSpace.s8,
                vertical: NovaSpace.s12,
              ),
              children: <Widget>[
                if (!collapsed)
                  _SectionHeader(
                    text: l10n.sectionCategories,
                    trailing: onToggleCollapse != null
                        ? _CollapseButton(
                            collapsed: false,
                            tooltip: l10n.tooltipCollapseSidebar,
                            onPressed: onToggleCollapse!,
                          )
                        : null,
                  )
                else if (onToggleCollapse != null) ...<Widget>[
                  Center(
                    child: _CollapseButton(
                      collapsed: true,
                      tooltip: l10n.tooltipExpandSidebar,
                      onPressed: onToggleCollapse!,
                    ),
                  ),
                  const SizedBox(height: NovaSpace.s8),
                ],
                _NavRow(
                  icon: Symbols.inbox_rounded,
                  label: l10n.categoryAll,
                  count: totalCount,
                  selected: state.filter == SidebarFilter.all,
                  collapsed: collapsed,
                  onTap: () => notifier.setFilter(SidebarFilter.all),
                ),
                for (final cat in kDownloadCategories)
                  _NavRow(
                    icon: iconForCategory(cat),
                    label: formatCategoryLabel(cat, l10n),
                    count: catCounts[cat] ?? 0,
                    selected: state.filter == SidebarFilter.category(cat),
                    collapsed: collapsed,
                    onTap: () =>
                        notifier.setFilter(SidebarFilter.category(cat)),
                  ),
                const Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: NovaSpace.s8,
                    horizontal: NovaSpace.s8,
                  ),
                  child: Divider(height: 1),
                ),
                if (!collapsed) _SectionHeader(text: l10n.sectionStatus),
                _NavRow(
                  icon: Symbols.downloading_rounded,
                  label: l10n.filterUnfinished,
                  count: unfinishedCount,
                  selected: state.filter == SidebarFilter.unfinished,
                  collapsed: collapsed,
                  onTap: () => notifier.setFilter(SidebarFilter.unfinished),
                ),
                _NavRow(
                  icon: Symbols.check_circle_rounded,
                  label: l10n.filterFinished,
                  count: finishedCount,
                  selected: state.filter == SidebarFilter.finished,
                  collapsed: collapsed,
                  onTap: () => notifier.setFilter(SidebarFilter.finished),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(
                    vertical: NovaSpace.s8,
                    horizontal: NovaSpace.s8,
                  ),
                  child: Divider(height: 1),
                ),
                if (!collapsed) _SectionHeader(text: l10n.sectionQueues),
                if (state.queues.isEmpty)
                  _NavRow(
                    icon: Symbols.queue_rounded,
                    label: l10n.queueMainDefault,
                    count: queueCounts['main'] ?? 0,
                    selected: state.filter == SidebarFilter.queue('main'),
                    collapsed: collapsed,
                    isRunning: activeQueues.contains('main'),
                    onTap: () =>
                        notifier.setFilter(SidebarFilter.queue('main')),
                  )
                else
                  for (final QueueItem q in state.queues)
                    _NavRow(
                      icon: q.startTime.isNotEmpty
                          ? Symbols.schedule_rounded
                          : Symbols.queue_rounded,
                      label: q.id == 'main' && q.name == 'Main'
                          ? l10n.queueMainDefault
                          : q.name,
                      count: queueCounts[q.id] ?? 0,
                      selected: state.filter == SidebarFilter.queue(q.id),
                      collapsed: collapsed,
                      isRunning: q.enabled && activeQueues.contains(q.id),
                      onTap: () =>
                          notifier.setFilter(SidebarFilter.queue(q.id)),
                    ),
              ],
            ),
          ),
          // Subtle bottom hint divider kept quiet
          if (!collapsed && nova.hairline.a > 0) const SizedBox(height: NovaSpace.s4),
        ],
      ),
    );
  }
}

class _CollapseButton extends StatelessWidget {
  const _CollapseButton({
    required this.collapsed,
    required this.tooltip,
    required this.onPressed,
  });

  final bool collapsed;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onPressed,
        borderRadius: NovaRadius.smallBorder,
        child: Padding(
          padding: const EdgeInsets.all(NovaSpace.s4),
          child: Icon(
            collapsed
                ? Symbols.left_panel_open_rounded
                : Symbols.left_panel_close_rounded,
            size: NovaDimens.iconTable,
            color: nova.textMuted,
          ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.text,
    this.trailing,
  });

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final nova = context.novaColors;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        NovaSpace.s12,
        NovaSpace.s4,
        NovaSpace.s4,
        NovaSpace.s4,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              text.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NovaType.style(
                size: NovaType.caption,
                weight: NovaType.semiBold,
                color: nova.textMuted,
                letterSpacing: 0.5,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _NavRow extends StatefulWidget {
  const _NavRow({
    required this.icon,
    required this.label,
    required this.count,
    required this.selected,
    required this.collapsed,
    required this.onTap,
    this.isRunning = false,
  });

  final IconData icon;
  final String label;
  final int count;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final bool isRunning;

  @override
  State<_NavRow> createState() => _NavRowState();
}

class _NavRowState extends State<_NavRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;

    final bg = widget.selected
        ? scheme.secondaryContainer
        : (_hovered ? nova.rowHover : Colors.transparent);
    final iconColor = widget.selected
        ? scheme.primary
        : (_hovered ? nova.textPrimary : nova.textSecondary);
    final textColor = widget.selected
        ? scheme.onSecondaryContainer
        : nova.textPrimary;

    final content = AnimatedContainer(
      duration: NovaMotion.fast,
      curve: NovaMotion.curve,
      height: NovaDimens.sidebarItemHeight,
      margin: const EdgeInsets.symmetric(vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: NovaRadius.smallBorder,
      ),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: <Widget>[
          // 3 px brand-colored bar nested cleanly at start edge of selected pill
          AnimatedOpacity(
            duration: NovaMotion.fast,
            curve: NovaMotion.curve,
            opacity: widget.selected ? 1.0 : 0.0,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: 3),
                child: Container(
                  width: 3,
                  height: 20,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
          ),
          if (widget.collapsed)
            Center(
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  Icon(
                    widget.icon,
                    size: NovaDimens.iconToolbar,
                    color: iconColor,
                    fill: widget.selected ? 1.0 : 0.0,
                  ),
                  if (widget.isRunning)
                    const PositionedDirectional(
                      top: -2,
                      end: -3,
                      child: _PulsingDot(size: 7),
                    ),
                ],
              ),
            )
          else
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                NovaSpace.s12,
                0,
                NovaSpace.s8,
                0,
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    widget.icon,
                    size: NovaDimens.iconTable,
                    color: iconColor,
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
                        color: textColor,
                      ),
                    ),
                  ),
                  if (widget.isRunning) ...<Widget>[
                    const SizedBox(width: NovaSpace.s4),
                    const _PulsingDot(size: 7),
                  ],
                  if (widget.count > 0) ...<Widget>[
                    const SizedBox(width: NovaSpace.s8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: NovaSpace.s8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: widget.selected
                            ? scheme.primary.withValues(alpha: 0.14)
                            : scheme.surfaceContainerHighest.withValues(
                                alpha: 0.75,
                              ),
                        borderRadius: NovaRadius.smallBorder,
                      ),
                      child: Text(
                        '${widget.count}',
                        style: NovaType.style(
                          size: NovaType.caption,
                          weight: NovaType.medium,
                          color: widget.selected
                              ? scheme.primary
                              : nova.textSecondary,
                          tabularFigures: true,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );

    final row = Semantics(
      button: true,
      selected: widget.selected,
      label: l10n.sidebarRowSemantics(widget.label, widget.count),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: content,
        ),
      ),
    );

    if (widget.collapsed) {
      return Tooltip(
        message: widget.count > 0
            ? '${widget.label} (${widget.count})'
            : widget.label,
        child: row,
      );
    }
    return row;
  }
}

/// Subtle ease-in-out pulsing indicator dot for actively running queues.
class _PulsingDot extends StatefulWidget {
  const _PulsingDot({this.size = 7});

  final double size;

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.45, end: 1.0).animate(
      CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.novaColors.statusDone;
    return FadeTransition(
      opacity: _opacity,
      child: Container(
        width: widget.size,
        height: widget.size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}
