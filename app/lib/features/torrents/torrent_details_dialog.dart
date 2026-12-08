/// Live BitTorrent details inspector with Files, Peers, and Trackers tabs.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/daemon_service.dart';
import '../../core/formatters.dart';
import '../../core/models.dart';
import '../../core/theme.dart';
import '../../core/widgets/nova_dialog.dart';
import '../../l10n/app_localizations.dart';

/// Displays live Files, Peers, and Trackers telemetry for an active torrent.
class TorrentDetailsDialog extends ConsumerStatefulWidget {
  const TorrentDetailsDialog({
    super.key,
    required this.torrentId,
    required this.title,
  });

  final String torrentId;
  final String title;

  @override
  ConsumerState<TorrentDetailsDialog> createState() =>
      _TorrentDetailsDialogState();
}

class _TorrentDetailsDialogState extends ConsumerState<TorrentDetailsDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  Timer? _pollTimer;
  TorrentDetails? _details;
  String? _error;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
    unawaited(_fetch());
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) => _fetch());
  }

  Future<void> _fetch() async {
    final api = ref.read(daemonServiceProvider).api;
    if (api == null) return;
    try {
      final d = await api.getTorrentDetails(widget.torrentId);
      if (mounted) {
        setState(() {
          _details = d;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final nova = context.novaColors;
    final d = _details;

    return NovaDialogShell(
      width: 620,
      height: 480,
      title: widget.title,
      leading: const CategoryIconTile(
        category: 'General',
        icon: Symbols.hub_rounded,
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (d != null) ...<Widget>[
            NovaSectionCard(
              padding: const EdgeInsets.all(NovaSpace.s12),
              child: Wrap(
                spacing: NovaSpace.s16,
                runSpacing: NovaSpace.s4,
                children: <Widget>[
                  Text(l10n.torrentPeersSummary(d.peers, d.seeds)),
                  Text(l10n.torrentDownSpeed(formatSpeed(d.downloadBps))),
                  Text(l10n.torrentUpSpeed(formatSpeed(d.uploadBps))),
                  Text(l10n.torrentRatio(d.ratio.toStringAsFixed(2))),
                ],
              ),
            ),
            const SizedBox(height: NovaSpace.s12),
          ],
          TabBar(
            controller: _tabs,
            tabs: <Tab>[
              Tab(text: l10n.tabFiles),
              Tab(text: l10n.tabPeers),
              Tab(text: l10n.tabTrackers),
            ],
          ),
          const Divider(height: 1),
          const SizedBox(height: NovaSpace.s12),
          Expanded(
            child: d == null
                ? Center(
                    child: _error != null
                        ? Text(
                            _error!,
                            style: NovaType.style(
                              size: NovaType.tableBody,
                              color: nova.statusError,
                            ),
                          )
                        : const CircularProgressIndicator(strokeWidth: 2),
                  )
                : TabBarView(
                    controller: _tabs,
                    children: <Widget>[
                      _buildFilesTab(d, nova, l10n),
                      _buildPeersTab(d, nova, l10n),
                      _buildTrackersTab(d, nova, l10n),
                    ],
                  ),
          ),
        ],
      ),
      actions: <Widget>[
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.btnClose),
        ),
      ],
    );
  }

  Widget _buildFilesTab(
    TorrentDetails d,
    NovaColors nova,
    AppLocalizations l10n,
  ) {
    if (d.files.isEmpty) {
      return Center(
        child: Text(l10n.torrentNoFiles, style: TextStyle(color: nova.textMuted)),
      );
    }
    return ListView.builder(
      itemCount: d.files.length,
      itemExtent: 36,
      itemBuilder: (_, i) {
        final f = d.files[i];
        final frac =
            f.size > 0 ? (f.bytesCompleted / f.size).clamp(0.0, 1.0) : 1.0;
        return Row(
          children: <Widget>[
            Expanded(
              flex: 4,
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  f.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    color: f.selected ? nova.textPrimary : nova.textMuted,
                  ),
                ),
              ),
            ),
            const SizedBox(width: NovaSpace.s8),
            SizedBox(
              width: 80,
              child: Text(
                formatBytes(f.size, unknownLabel: l10n.sizeUnknown),
                textAlign: TextAlign.end,
                style: NovaType.style(
                  size: NovaType.caption,
                  color: nova.textSecondary,
                  tabularFigures: true,
                ),
              ),
            ),
            const SizedBox(width: NovaSpace.s12),
            SizedBox(
              width: 90,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: f.selected ? frac : 0,
                  minHeight: 6,
                  backgroundColor: nova.segmentTrack,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPeersTab(
    TorrentDetails d,
    NovaColors nova,
    AppLocalizations l10n,
  ) {
    if (d.peerList.isEmpty) {
      return Center(
        child: Text(
          l10n.torrentNoPeers,
          style: TextStyle(color: nova.textMuted),
        ),
      );
    }
    return ListView.builder(
      itemCount: d.peerList.length,
      itemExtent: 30,
      itemBuilder: (_, i) {
        final p = d.peerList[i];
        return Row(
          children: <Widget>[
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  p.address,
                  style: NovaType.style(
                    size: NovaType.tableBody,
                    tabularFigures: true,
                  ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                p.clientName.isEmpty ? l10n.torrentUnknownClient : p.clientName,
                style: NovaType.style(
                  size: NovaType.tableBody,
                  color: nova.textSecondary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildTrackersTab(
    TorrentDetails d,
    NovaColors nova,
    AppLocalizations l10n,
  ) {
    if (d.trackers.isEmpty) {
      return Center(
        child: Text(
          l10n.torrentNoTrackers,
          style: TextStyle(color: nova.textMuted),
        ),
      );
    }
    return ListView.builder(
      itemCount: d.trackers.length,
      itemExtent: 30,
      itemBuilder: (_, i) => Directionality(
        textDirection: TextDirection.ltr,
        child: Text(
          d.trackers[i].url,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NovaType.style(size: NovaType.tableBody),
        ),
      ),
    );
  }
}
