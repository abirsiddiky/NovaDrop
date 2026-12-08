/// Scheduler and queue management dialog wired to `/api/v1/queues`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/daemon_service.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../downloads/downloads_provider.dart';

/// Modal dialog for configuring download queues, schedule times, days,
/// concurrency limits, and on-finish actions.
class SchedulerDialog extends ConsumerStatefulWidget {
  const SchedulerDialog({super.key});

  @override
  ConsumerState<SchedulerDialog> createState() => _SchedulerDialogState();
}

class _SchedulerDialogState extends ConsumerState<SchedulerDialog> {
  String? _selectedId;
  final _nameCtrl = TextEditingController();
  final _startCtrl = TextEditingController();
  final _stopCtrl = TextEditingController();

  bool _enabled = true;
  int _maxConcurrent = 3;
  int _daysMask = 127;
  String _onFinish = 'none';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final queues = ref.read(downloadsProvider).queues;
    if (queues.isNotEmpty) {
      _loadQueue(queues.first);
    }
  }

  void _loadQueue(QueueItem q) {
    _selectedId = q.id;
    _nameCtrl.text = q.name;
    _startCtrl.text = q.startTime;
    _stopCtrl.text = q.stopTime;
    _enabled = q.enabled;
    _maxConcurrent = q.maxConcurrent.clamp(1, 16);
    _daysMask = q.daysMask;
    _onFinish = q.onFinish;
    _error = null;
  }

  Future<void> _createQueue() async {
    final l10n = AppLocalizations.of(context)!;
    final api = ref.read(daemonServiceProvider).api;
    if (api == null) return;
    final queues = ref.read(downloadsProvider).queues;
    final name = l10n.queueDefaultName(queues.length + 1);
    try {
      final created = await api.createQueue(
        QueueItem(
          id: '',
          name: name,
          maxConcurrent: 2,
          enabled: true,
          startTime: '',
          stopTime: '',
          daysMask: 127,
          onFinish: 'none',
        ),
      );
      await ref.read(downloadsProvider.notifier).refreshQueues();
      if (mounted) {
        setState(() => _loadQueue(created));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _deleteSelected() async {
    final id = _selectedId;
    if (id == null || id == 'main') return;
    final api = ref.read(daemonServiceProvider).api;
    if (api == null) return;
    try {
      await api.deleteQueue(id);
      await ref.read(downloadsProvider.notifier).refreshQueues();
      final nextQueues = ref.read(downloadsProvider).queues;
      if (mounted) {
        setState(() {
          if (nextQueues.isNotEmpty) {
            _loadQueue(nextQueues.first);
          } else {
            _selectedId = null;
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _saveSelected() async {
    final l10n = AppLocalizations.of(context)!;
    final id = _selectedId;
    if (id == null) return;
    final api = ref.read(daemonServiceProvider).api;
    if (api == null) return;

    final start = _startCtrl.text.trim();
    final stop = _stopCtrl.text.trim();
    final hhmm = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');
    if (start.isNotEmpty && !hhmm.hasMatch(start)) {
      setState(() => _error = l10n.errStartTimeFormat);
      return;
    }
    if (stop.isNotEmpty && !hhmm.hasMatch(stop)) {
      setState(() => _error = l10n.errStopTimeFormat);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await api.updateQueue(
        QueueItem(
          id: id,
          name: _nameCtrl.text.trim().isEmpty
              ? l10n.queueMainDefault
              : _nameCtrl.text.trim(),
          maxConcurrent: _maxConcurrent,
          enabled: _enabled,
          startTime: start,
          stopTime: stop,
          daysMask: _daysMask,
          onFinish: _onFinish,
        ),
      );
      await ref.read(downloadsProvider.notifier).refreshQueues();
      if (mounted) {
        setState(() {
          _saving = false;
          _loadQueue(updated);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _startCtrl.dispose();
    _stopCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final scheme = Theme.of(context).colorScheme;
    final nova = context.novaColors;
    final queues = ref.watch(downloadsProvider.select((s) => s.queues));

    if (_selectedId == null && queues.isNotEmpty) {
      _loadQueue(queues.first);
    }

    final weekdayLabels = <String>[
      l10n.weekdaySun,
      l10n.weekdayMon,
      l10n.weekdayTue,
      l10n.weekdayWed,
      l10n.weekdayThu,
      l10n.weekdayFri,
      l10n.weekdaySat,
    ];

    return NovaDialogShell(
      width: 660,
      height: 500,
      title: l10n.dialogSchedulerTitle,
      bodyPadding: EdgeInsets.zero,
      errorText: _error,
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Queue list rail
          Container(
            width: 184,
            color: scheme.surfaceContainerLow,
            child: Column(
              children: <Widget>[
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(NovaSpace.s12),
                    itemCount: queues.length,
                    itemBuilder: (ctx, i) {
                      final q = queues[i];
                      final selected = q.id == _selectedId;
                      return InkWell(
                        onTap: () => setState(() => _loadQueue(q)),
                        borderRadius: NovaRadius.smallBorder,
                        child: Container(
                          height: NovaDimens.sidebarItemHeight,
                          margin: const EdgeInsets.only(bottom: NovaSpace.s4),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: NovaSpace.s12,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? scheme.secondaryContainer
                                : Colors.transparent,
                            borderRadius: NovaRadius.smallBorder,
                          ),
                          alignment: AlignmentDirectional.centerStart,
                          child: Row(
                            children: <Widget>[
                              Icon(
                                q.startTime.isNotEmpty
                                    ? Symbols.schedule_rounded
                                    : Symbols.queue_rounded,
                                size: NovaDimens.iconTable,
                                color: selected
                                    ? scheme.primary
                                    : nova.textSecondary,
                              ),
                              const SizedBox(width: NovaSpace.s8),
                              Expanded(
                                child: Text(
                                  q.id == 'main' && q.name == 'Main'
                                      ? l10n.queueMainDefault
                                      : q.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: NovaType.style(
                                    size: NovaType.tableBody,
                                    weight: selected
                                        ? NovaType.semiBold
                                        : NovaType.regular,
                                    color: selected
                                        ? scheme.onSecondaryContainer
                                        : nova.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.all(NovaSpace.s8),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _createQueue,
                          child: Text(l10n.btnNew),
                        ),
                      ),
                      const SizedBox(width: NovaSpace.s8),
                      IconButton(
                        tooltip: l10n.tooltipDeleteQueue,
                        iconSize: NovaDimens.iconTable,
                        onPressed: _selectedId != null && _selectedId != 'main'
                            ? _deleteSelected
                            : null,
                        icon: const Icon(Symbols.delete_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(width: 1, color: scheme.outlineVariant),
          // Queue schedule editor
          Expanded(
            child: _selectedId == null
                ? Center(
                    child: Text(
                      l10n.labelNoQueues,
                      style: NovaType.style(
                        size: NovaType.body,
                        color: nova.textMuted,
                      ),
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.all(NovaSpace.s24),
                    children: <Widget>[
                      NovaSectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: TextField(
                                    controller: _nameCtrl,
                                    enabled: _selectedId != 'main',
                                    decoration: InputDecoration(
                                      labelText: l10n.labelQueueName,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: NovaSpace.s12,
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: NovaSpace.s12),
                                Row(
                                  children: <Widget>[
                                    Switch(
                                      value: _enabled,
                                      onChanged: (v) =>
                                          setState(() => _enabled = v),
                                    ),
                                    const SizedBox(width: NovaSpace.s4),
                                    Text(
                                      l10n.labelEnabled,
                                      style: NovaType.style(
                                        size: NovaType.tableBody,
                                        color: nova.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: NovaSpace.s16),
                            Row(
                              children: <Widget>[
                                Expanded(
                                  child: TextField(
                                    controller: _startCtrl,
                                    textDirection: TextDirection.ltr,
                                    decoration: InputDecoration(
                                      labelText: l10n.labelStartTime,
                                      hintText: '01:00',
                                      floatingLabelBehavior:
                                          FloatingLabelBehavior.always,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: NovaSpace.s12,
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: NovaSpace.s12),
                                Expanded(
                                  child: TextField(
                                    controller: _stopCtrl,
                                    textDirection: TextDirection.ltr,
                                    decoration: InputDecoration(
                                      labelText: l10n.labelStopTime,
                                      hintText: '07:00',
                                      floatingLabelBehavior:
                                          FloatingLabelBehavior.always,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: NovaSpace.s12,
                                        vertical: 14,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: NovaSpace.s16),
                            Text(
                              l10n.labelActiveDays,
                              style: NovaType.style(
                                size: NovaType.caption,
                                weight: NovaType.medium,
                                color: nova.textSecondary,
                              ),
                            ),
                            const SizedBox(height: NovaSpace.s8),
                            Wrap(
                              spacing: NovaSpace.s8,
                              runSpacing: NovaSpace.s8,
                              children: List<Widget>.generate(7, (dayIdx) {
                                final bit = 1 << dayIdx;
                                final active = (_daysMask & bit) != 0;
                                return FilterChip(
                                  label: Text(weekdayLabels[dayIdx]),
                                  selected: active,
                                  onSelected: (v) {
                                    setState(() {
                                      if (v) {
                                        _daysMask |= bit;
                                      } else {
                                        _daysMask &= ~bit;
                                      }
                                    });
                                  },
                                );
                              }),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: NovaSpace.s16),
                      NovaSectionCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            DropdownButtonFormField<int>(
                              initialValue: _maxConcurrent,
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
                                labelText: l10n.labelMaxConcurrent,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: NovaSpace.s12,
                                  vertical: 12,
                                ),
                              ),
                              items: List<DropdownMenuItem<int>>.generate(
                                16,
                                (i) => DropdownMenuItem<int>(
                                  value: i + 1,
                                  child: Text('${i + 1}'),
                                ),
                              ),
                              onChanged: (v) {
                                if (v != null) {
                                  setState(() => _maxConcurrent = v);
                                }
                              },
                            ),
                            const SizedBox(height: NovaSpace.s16),
                            DropdownButtonFormField<String>(
                              initialValue: _onFinish,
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
                                labelText: l10n.labelWhenQueueFinishes,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: NovaSpace.s12,
                                  vertical: 12,
                                ),
                              ),
                              items: <DropdownMenuItem<String>>[
                                DropdownMenuItem(
                                  value: 'none',
                                  child: Text(
                                    l10n.finishActionNone,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'exit_app',
                                  child: Text(
                                    l10n.finishActionExitApp,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'sleep',
                                  child: Text(
                                    l10n.finishActionSleep,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'hibernate',
                                  child: Text(
                                    l10n.finishActionHibernate,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                DropdownMenuItem(
                                  value: 'shutdown',
                                  child: Text(
                                    l10n.finishActionShutdown,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _onFinish = v);
                              },
                            ),
                            const SizedBox(height: NovaSpace.s16),
                            Row(
                              children: <Widget>[
                                OutlinedButton.icon(
                                  onPressed: () => ref
                                      .read(downloadsProvider.notifier)
                                      .startQueue(_selectedId!),
                                  icon: const Icon(
                                    Symbols.play_arrow_rounded,
                                    size: NovaDimens.iconTable,
                                  ),
                                  label: Text(l10n.btnStartQueueNow),
                                ),
                                const SizedBox(width: NovaSpace.s8),
                                OutlinedButton.icon(
                                  onPressed: () => ref
                                      .read(downloadsProvider.notifier)
                                      .stopQueue(_selectedId!),
                                  icon: const Icon(
                                    Symbols.stop_rounded,
                                    size: NovaDimens.iconTable,
                                  ),
                                  label: Text(l10n.btnStopQueue),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.btnClose),
        ),
        FilledButton(
          onPressed: _saving || _selectedId == null ? null : _saveSelected,
          child: Text(l10n.btnSave),
        ),
      ],
    );
  }
}
