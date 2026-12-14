/// Normalized Riverpod store for downloads, queues, settings, sorting,
/// multi-selection, and live WebSocket event reduction.
library;

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api_client.dart';
import '../../core/daemon_service.dart';
import '../../core/events_service.dart';
import '../../core/models.dart';
import '../../core/progress_prefs.dart';
import '../../core/timeline_trace.dart';

/// Filter scopes selectable from the left category/queue sidebar.
enum SidebarFilterKind { all, category, unfinished, finished, queue }

/// Active sidebar selection.
class SidebarFilter {
  const SidebarFilter({required this.kind, this.value = ''});

  final SidebarFilterKind kind;
  final String value;

  static const SidebarFilter all = SidebarFilter(kind: SidebarFilterKind.all);
  static const SidebarFilter unfinished =
      SidebarFilter(kind: SidebarFilterKind.unfinished);
  static const SidebarFilter finished =
      SidebarFilter(kind: SidebarFilterKind.finished);

  factory SidebarFilter.category(String cat) =>
      SidebarFilter(kind: SidebarFilterKind.category, value: cat);

  factory SidebarFilter.queue(String queueId) =>
      SidebarFilter(kind: SidebarFilterKind.queue, value: queueId);

  @override
  bool operator ==(Object other) =>
      other is SidebarFilter && kind == other.kind && value == other.value;

  @override
  int get hashCode => Object.hash(kind, value);
}

/// Sortable columns in the main download table.
enum DownloadSortColumn {
  fileName,
  size,
  status,
  timeLeft,
  transferRate,
  lastTry,
  description,
}

/// Banner shown when a queue finish action (shutdown/sleep/hibernate) enters
/// its 60-second cancellable countdown.
class FinishActionBanner {
  const FinishActionBanner({
    required this.queueId,
    required this.action,
    required this.message,
  });

  final String queueId;
  final String action;
  final String message;
}

/// Normalized download manager state optimized for O(1) single-row updates.
class DownloadsState {
  const DownloadsState({
    this.byId = const <String, DownloadItem>{},
    this.segmentsById = const <String, List<SegmentInfo>>{},
    this.queues = const <QueueItem>[],
    this.settings = const AppSettings(),
    this.filter = SidebarFilter.all,
    this.sortColumn = DownloadSortColumn.lastTry,
    this.sortAscending = false,
    this.selectedIds = const <String>{},
    this.lastSelectedId,
    this.openWhenDoneIds = const <String>{},
    this.finishBanner,
    this.extensionStatuses = const <ExtensionPresence>[],
    this.hostStatus,
    this.extensionStatusLoaded = false,
    this.toolsStatus,
  });

  final Map<String, DownloadItem> byId;
  final Map<String, List<SegmentInfo>> segmentsById;
  final List<QueueItem> queues;
  final AppSettings settings;
  final SidebarFilter filter;
  final DownloadSortColumn sortColumn;
  final bool sortAscending;
  final Set<String> selectedIds;
  final String? lastSelectedId;
  final Set<String> openWhenDoneIds;
  final FinishActionBanner? finishBanner;
  final List<ExtensionPresence> extensionStatuses;
  final HostStatus? hostStatus;
  final bool extensionStatusLoaded;
  final ToolStatus? toolsStatus;

  DownloadsState copyWith({
    Map<String, DownloadItem>? byId,
    Map<String, List<SegmentInfo>>? segmentsById,
    List<QueueItem>? queues,
    AppSettings? settings,
    SidebarFilter? filter,
    DownloadSortColumn? sortColumn,
    bool? sortAscending,
    Set<String>? selectedIds,
    String? lastSelectedId,
    bool clearLastSelected = false,
    Set<String>? openWhenDoneIds,
    FinishActionBanner? finishBanner,
    bool clearFinishBanner = false,
    List<ExtensionPresence>? extensionStatuses,
    HostStatus? hostStatus,
    bool? extensionStatusLoaded,
    ToolStatus? toolsStatus,
  }) {
    return DownloadsState(
      byId: byId ?? this.byId,
      segmentsById: segmentsById ?? this.segmentsById,
      queues: queues ?? this.queues,
      settings: settings ?? this.settings,
      filter: filter ?? this.filter,
      sortColumn: sortColumn ?? this.sortColumn,
      sortAscending: sortAscending ?? this.sortAscending,
      selectedIds: selectedIds ?? this.selectedIds,
      lastSelectedId:
          clearLastSelected ? null : (lastSelectedId ?? this.lastSelectedId),
      openWhenDoneIds: openWhenDoneIds ?? this.openWhenDoneIds,
      finishBanner:
          clearFinishBanner ? null : (finishBanner ?? this.finishBanner),
      extensionStatuses: extensionStatuses ?? this.extensionStatuses,
      hostStatus: hostStatus ?? this.hostStatus,
      extensionStatusLoaded:
          extensionStatusLoaded ?? this.extensionStatusLoaded,
      toolsStatus: toolsStatus ?? this.toolsStatus,
    );
  }
}

/// Pure reducer applying a single [DaemonEvent] to [DownloadsState].
/// Only the affected download entry is replaced so unchanged rows keep identity.
DownloadsState reduceDaemonEvent(
  DownloadsState current,
  DaemonEvent event, {
  void Function(DownloadItem completed)? onAutoOpenCompleted,
}) {
  switch (event.type) {
    case 'progress':
      if (event.data is! Map<String, dynamic>) return current;
      final prog = ProgressEvent.fromJson(event.data as Map<String, dynamic>);
      final existing = current.byId[prog.id];
      if (existing == null) return current;

      final updated = existing.copyWith(
        status: prog.status.isNotEmpty ? prog.status : existing.status,
        totalSize: prog.totalSize >= 0 ? prog.totalSize : existing.totalSize,
        downloaded: prog.downloaded,
        speedBps: prog.speedBps,
        etaSeconds: prog.etaSeconds,
        activeConns: prog.activeConns,
        peers: prog.peers,
        seeds: prog.seeds,
        ratio: prog.ratio,
        uploadBps: prog.uploadBps,
        stage: prog.stage.isNotEmpty ? prog.stage : existing.stage,
        diskStalled: prog.diskStalled,
        errorMessage:
            prog.error.isNotEmpty ? prog.error : existing.errorMessage,
      );

      final nextById = Map<String, DownloadItem>.of(current.byId);
      nextById[prog.id] = updated;

      final nextSegs = Map<String, List<SegmentInfo>>.of(current.segmentsById);
      nextSegs[prog.id] = prog.segments;

      return current.copyWith(byId: nextById, segmentsById: nextSegs);

    case 'state':
    case 'added':
      if (event.data is! Map<String, dynamic>) return current;
      final item = DownloadItem.fromJson(event.data as Map<String, dynamic>);
      if (item.id.isEmpty) return current;

      final prev = current.byId[item.id];
      final merged = item.copyWith(
        stage: item.isDownloading
            ? (item.stage.isNotEmpty ? item.stage : (prev?.stage ?? ''))
            : '',
        diskStalled: item.isDownloading ? (prev?.diskStalled ?? false) : false,
      );
      final nextById = Map<String, DownloadItem>.of(current.byId);
      nextById[item.id] = merged;

      var nextOpenWhenDone = current.openWhenDoneIds;
      if (item.isCompleted &&
          prev != null &&
          !prev.isCompleted &&
          current.openWhenDoneIds.contains(item.id)) {
        nextOpenWhenDone = Set<String>.of(current.openWhenDoneIds)
          ..remove(item.id);
        onAutoOpenCompleted?.call(item);
      }

      return current.copyWith(
        byId: nextById,
        openWhenDoneIds: nextOpenWhenDone,
      );

    case 'removed':
      final id = event.data is Map<String, dynamic>
          ? ((event.data as Map<String, dynamic>)['id'] ?? '').toString()
          : '';
      if (id.isEmpty || !current.byId.containsKey(id)) return current;

      final nextById = Map<String, DownloadItem>.of(current.byId)..remove(id);
      final nextSegs = Map<String, List<SegmentInfo>>.of(current.segmentsById)
        ..remove(id);
      final nextSelected = Set<String>.of(current.selectedIds)..remove(id);
      final nextOpen = Set<String>.of(current.openWhenDoneIds)..remove(id);

      return current.copyWith(
        byId: nextById,
        segmentsById: nextSegs,
        selectedIds: nextSelected,
        openWhenDoneIds: nextOpen,
        clearLastSelected: current.lastSelectedId == id,
      );

    case 'extension_status':
      if (event.data is List) {
        final list = (event.data as List)
            .whereType<Map<String, dynamic>>()
            .map(ExtensionPresence.fromJson)
            .toList(growable: false);
        return current.copyWith(
          extensionStatuses: list,
          extensionStatusLoaded: true,
        );
      }
      return current;

    case 'tools_progress':
      if (event.data is Map<String, dynamic>) {
        return current.copyWith(
          toolsStatus: ToolStatus.fromJson(event.data as Map<String, dynamic>),
        );
      }
      return current;

    case 'log':
      if (event.data is Map<String, dynamic>) {
        final m = event.data as Map<String, dynamic>;
        if (m['cancelable'] == true) {
          return current.copyWith(
            finishBanner: FinishActionBanner(
              queueId: (m['queueId'] ?? 'main').toString(),
              action: (m['action'] ?? '').toString(),
              message: (m['message'] ?? '').toString(),
            ),
          );
        }
      }
      return current;

    default:
      return current;
  }
}

/// Manages downloads, queues, settings, and live daemon event ingestion.
class DownloadsNotifier extends StateNotifier<DownloadsState> {
  DownloadsNotifier(this._ref) : super(const DownloadsState()) {
    unawaited(_loadLocalPrefs());
    _ref.listen<DaemonState>(daemonServiceProvider, (prev, next) {
      if (next.api != null && next.api != prev?.api) {
        _bindDaemon(next);
      }
    }, fireImmediately: true);
  }

  final Ref _ref;
  StreamSubscription<DaemonEvent>? _eventSub;
  StreamSubscription<EventsConnectionState>? _wsConnSub;
  bool _wsConnectedOnce = false;
  final Set<String> _seenDownloadIds = <String>{};
  final _captureController = StreamController<CaptureRequest>.broadcast();
  final _captureUpdateController = StreamController<CaptureUpdate>.broadcast();
  final _recentCaptureUpdates = <String, CaptureUpdate>{};
  final _videoController = StreamController<VideoDetectedEvent>.broadcast();
  final _autoProgressController = StreamController<String>.broadcast(sync: true);
  final _uiCommandController =
      StreamController<({String target, String cmd})>.broadcast();
  final Map<String, DaemonEvent> _pendingProgressEvents =
      <String, DaemonEvent>{};
  Timer? _progressCoalesceTimer;
  Set<String> _openProgressWindowIds = <String>{};
  void Function(DownloadItem completed)? onAutoOpenCompleted;
  void Function(DownloadItem item)? onAutoProgress;

  /// Broadcast stream of incoming browser `capture_request` events.
  Stream<CaptureRequest> get captureRequests => _captureController.stream;

  /// Broadcast stream of asynchronous `capture_update` probe results.
  Stream<CaptureUpdate> get captureUpdates => _captureUpdateController.stream;

  /// Returns a cached [CaptureUpdate] if it already arrived for [captureId]
  /// before the dialog subscribed.
  CaptureUpdate? latestCaptureUpdate(String captureId) =>
      _recentCaptureUpdates[captureId];

  /// Broadcast stream of incoming browser `video_detected` events.
  Stream<VideoDetectedEvent> get videoDetected => _videoController.stream;

  /// Broadcast stream of download IDs that requested an automatic progress window.
  Stream<String> get autoProgressIds => _autoProgressController.stream;

  /// Broadcast stream of relayed `ui_command` events.
  Stream<({String target, String cmd})> get uiCommands =>
      _uiCommandController.stream;

  Future<void> _loadLocalPrefs() async {
    final prefs = await LocalUiPrefs.load();
    if (!mounted) return;
    state = state.copyWith(
      settings: state.settings.copyWith(
        showProgressWindow: prefs.showProgressWindow,
        showCompletionDialog: prefs.showCompletionDialog,
        maxProgressWindows: prefs.maxProgressWindows,
        keepProgressStandby: prefs.keepProgressStandby,
        theme: prefs.theme,
        language: prefs.language,
      ),
    );
  }

  ApiClient? get _api => _ref.read(daemonServiceProvider).api;

  void _bindDaemon(DaemonState daemon) {
    _eventSub?.cancel();
    _wsConnSub?.cancel();
    _wsConnectedOnce = false;
    final events = daemon.events;
    if (events != null) {
      _eventSub = events.events.listen(handleDaemonEvent);
      _wsConnSub = events.connectionState.listen((wsState) {
        if (wsState == EventsConnectionState.connected) {
          if (_wsConnectedOnce) {
            unawaited(_recoverMissedOnReconnect());
          }
          _wsConnectedOnce = true;
        }
      });
    }
    unawaited(refreshAll());
  }

  /// Fix F: on WebSocket reconnect, query active downloads so a missed `added`
  /// event during a transient drop cannot leave a download without its window.
  Future<void> _recoverMissedOnReconnect() async {
    final api = _api;
    if (api == null || !mounted) return;
    try {
      final active = await api.listDownloads(
        status: 'connecting,downloading,queued',
        recover: true,
      );
      if (!mounted || active.isEmpty) return;
      final nextById = Map<String, DownloadItem>.of(state.byId);
      final newlyMissed = <DownloadItem>[];
      for (final item in active) {
        final wasKnown = _seenDownloadIds.contains(item.id) ||
            state.byId.containsKey(item.id);
        _seenDownloadIds.add(item.id);
        nextById[item.id] = item;
        if (!wasKnown &&
            item.showProgress &&
            !item.isCompleted &&
            !item.isCancelled) {
          newlyMissed.add(item);
        }
      }
      for (final item in newlyMissed) {
        onAutoProgress?.call(item);
        _autoProgressController.add(item.id);
      }
      state = state.copyWith(byId: nextById);
    } catch (_) {}
  }

  /// Applies a WebSocket event directly to the normalized state.
  void handleDaemonEvent(DaemonEvent event) {
    if (TimelineTrace.enabled && event.type != 'progress') {
      final evId = event.data is Map<String, dynamic>
          ? ((event.data as Map<String, dynamic>)['id'] ??
                  (event.data as Map<String, dynamic>)['captureId'] ??
                  '')
              .toString()
          : '';
      TimelineTrace.log('main_ui', evId, 'ws_event_received', <String, Object?>{
        'type': event.type,
      });
    }
    if (event.type == 'capture_request' && event.data is Map<String, dynamic>) {
      _captureController.add(
        CaptureRequest.fromJson(event.data as Map<String, dynamic>),
      );
      return;
    }
    if (event.type == 'capture_update' && event.data is Map<String, dynamic>) {
      final update = CaptureUpdate.fromJson(event.data as Map<String, dynamic>);
      if (update.captureId.isNotEmpty) {
        if (_recentCaptureUpdates.length >= 64) {
          _recentCaptureUpdates.remove(_recentCaptureUpdates.keys.first);
        }
        _recentCaptureUpdates[update.captureId] = update;
      }
      _captureUpdateController.add(update);
      return;
    }
    if (event.type == 'video_detected' && event.data is Map<String, dynamic>) {
      _videoController.add(
        VideoDetectedEvent.fromJson(event.data as Map<String, dynamic>),
      );
      return;
    }
    if (event.type == 'ui_command') {
      var target = event.target;
      var cmd = event.cmd;
      if (event.data is Map<String, dynamic>) {
        final m = event.data as Map<String, dynamic>;
        if (target.isEmpty) target = (m['target'] ?? '').toString();
        if (cmd.isEmpty) cmd = (m['cmd'] ?? '').toString();
      }
      if (target.isNotEmpty && cmd.isNotEmpty) {
        _uiCommandController.add((target: target, cmd: cmd));
      }
      return;
    }
    if (event.type == 'progress' && event.data is Map<String, dynamic>) {
      final id = ((event.data as Map<String, dynamic>)['id'] ?? '').toString();
      if (id.isNotEmpty) {
        _pendingProgressEvents[id] = event;
        _progressCoalesceTimer ??= Timer(
          const Duration(milliseconds: 250),
          _flushPendingProgressEvents,
        );
      }
      return;
    }

    // Fix F: on a WebSocket event with showProgress:true, trigger the progress
    // window spawn / standby reveal FIRST before updating tables or caches.
    if ((event.type == 'added' || event.type == 'state') &&
        event.data is Map<String, dynamic>) {
      final m = event.data as Map<String, dynamic>;
      final evId = (m['id'] ?? '').toString();
      if (evId.isNotEmpty) {
        _seenDownloadIds.add(evId);
      }
      if (m['showProgress'] == true && evId.isNotEmpty) {
        final item = DownloadItem.fromJson(m);
        onAutoProgress?.call(item);
        _autoProgressController.add(evId);
      }
    }

    // Apply lifecycle events immediately (discarding any stale buffered progress for that id).
    if ((event.type == 'state' || event.type == 'added' || event.type == 'removed') &&
        event.data is Map<String, dynamic>) {
      final id = ((event.data as Map<String, dynamic>)['id'] ?? '').toString();
      if (id.isNotEmpty) {
        _pendingProgressEvents.remove(id);
      }
    }

    state = reduceDaemonEvent(
      state,
      event,
      onAutoOpenCompleted: onAutoOpenCompleted,
    );
    if (event.type == 'added' && event.data is Map<String, dynamic>) {
      final addedId = ((event.data as Map<String, dynamic>)['id'] ?? '').toString();
      if (addedId.isNotEmpty) {
        TimelineTrace.log('main_ui', addedId, 'main_table_row_added');
      }
    }
  }

  void _flushPendingProgressEvents() {
    _progressCoalesceTimer = null;
    if (!mounted || _pendingProgressEvents.isEmpty) return;
    final batch = Map<String, DaemonEvent>.of(_pendingProgressEvents);
    _pendingProgressEvents.clear();
    var next = state;
    for (final ev in batch.values) {
      next = reduceDaemonEvent(
        next,
        ev,
        onAutoOpenCompleted: onAutoOpenCompleted,
      );
    }
    state = next;
  }

  void setOpenProgressWindowIds(Set<String> ids) {
    _openProgressWindowIds = Set<String>.of(ids);
    _syncWatchedDownloads();
  }

  void _syncWatchedDownloads() {
    final api = _api;
    if (api == null) return;
    final watched = <String>{...state.selectedIds, ..._openProgressWindowIds};
    unawaited(api.setWatchedDownloads(watched.toList(growable: false)).catchError((_) {}));
  }

  /// Loads downloads, queues, and settings from the daemon REST API.
  Future<void> refreshAll() async {
    final api = _api;
    if (api == null) return;
    try {
      final results = await Future.wait<dynamic>(<Future<dynamic>>[
        api.listDownloads(),
        api.listQueues(),
        api.getSettings(),
      ]);
      final items = results[0] as List<DownloadItem>;
      final queues = results[1] as List<QueueItem>;
      final settings = results[2] as AppSettings;

      final map = <String, DownloadItem>{
        for (final item in items) item.id: item,
      };
      _seenDownloadIds.addAll(map.keys);
      final validSelected =
          state.selectedIds.where(map.containsKey).toSet();
      state = state.copyWith(
        byId: map,
        queues: queues,
        settings: settings,
        selectedIds: validSelected,
      );
      unawaited(
        LocalUiPrefs.save(
          showProgressWindow: settings.showProgressWindow,
          showCompletionDialog: settings.showCompletionDialog,
          maxProgressWindows: settings.maxProgressWindows,
          keepProgressStandby: settings.keepProgressStandby,
          theme: settings.theme,
          language: settings.language,
        ),
      );
      unawaited(refreshBrowserStatus());
      unawaited(refreshToolsStatus());
    } catch (_) {
      // Keep current state when daemon is temporarily unavailable.
    }
  }

  /// Refreshes external video tools status (`yt-dlp` & `ffmpeg`).
  Future<ToolStatus?> refreshToolsStatus() async {
    final api = _api;
    if (api == null) return null;
    try {
      final st = await api.getToolsStatus();
      state = state.copyWith(toolsStatus: st);
      return st;
    } catch (_) {
      return null;
    }
  }

  /// Starts (or attaches to) the async external video tools installation job.
  Future<ToolStatus?> startToolsInstall({List<String>? tools}) async {
    final api = _api;
    if (api == null) return null;
    final st = await api.installTools(tools: tools);
    state = state.copyWith(toolsStatus: st);
    return st;
  }

  /// Cancels any active video tools installation job.
  Future<ToolStatus?> cancelToolsInstall() async {
    final api = _api;
    if (api == null) return null;
    final st = await api.cancelToolsInstall();
    state = state.copyWith(toolsStatus: st);
    return st;
  }

  /// Validates and saves a user-selected binary path for `yt-dlp` or `ffmpeg`.
  Future<ToolStatus?> setToolPath({
    required String tool,
    required String path,
  }) async {
    final api = _api;
    if (api == null) return null;
    final st = await api.setToolPath(tool: tool, path: path);
    state = state.copyWith(toolsStatus: st);
    return st;
  }

  /// Runs `yt-dlp -U` via the daemon and updates cached tool status.
  Future<String?> updateYtDlp() async {
    final api = _api;
    if (api == null) return null;
    final res = await api.updateYtDlp();
    state = state.copyWith(toolsStatus: res.status);
    return res.output;
  }

  /// Removes managed video tools from NovaDrop's tools directory.
  Future<ToolStatus?> removeTools() async {
    final api = _api;
    if (api == null) return null;
    final st = await api.removeTools();
    state = state.copyWith(toolsStatus: st);
    return st;
  }

  /// Refreshes browser extension presence and native messaging host status.
  Future<void> refreshBrowserStatus() async {
    final api = _api;
    if (api == null) return;
    try {
      final statuses = await api.getExtensionStatus();
      state = state.copyWith(
        extensionStatuses: statuses,
        extensionStatusLoaded: true,
      );
    } catch (_) {}
    try {
      final host = await api.getHostStatus();
      state = state.copyWith(hostStatus: host);
    } catch (_) {}
  }

  /// Runs `nmhost --register` through the daemon and refreshes host status.
  Future<HostStatus?> repairHostRegistration() async {
    final api = _api;
    if (api == null) return null;
    final host = await api.repairHostRegistration();
    state = state.copyWith(hostStatus: host);
    return host;
  }

  Future<void> refreshQueues() async {
    final api = _api;
    if (api == null) return;
    final queues = await api.listQueues();
    state = state.copyWith(queues: queues);
  }

  void setFilter(SidebarFilter filter) {
    state = state.copyWith(
      filter: filter,
      selectedIds: const <String>{},
      clearLastSelected: true,
    );
  }

  void setSort(DownloadSortColumn col) {
    if (state.sortColumn == col) {
      state = state.copyWith(sortAscending: !state.sortAscending);
    } else {
      state = state.copyWith(sortColumn: col, sortAscending: true);
    }
  }

  void selectSingle(String id) {
    state = state.copyWith(selectedIds: <String>{id}, lastSelectedId: id);
    _syncWatchedDownloads();
  }

  void toggleSelect(String id) {
    final next = Set<String>.of(state.selectedIds);
    if (!next.remove(id)) {
      next.add(id);
    }
    state = state.copyWith(selectedIds: next, lastSelectedId: id);
    _syncWatchedDownloads();
  }

  void selectRange(String targetId, List<String> visibleOrder) {
    final anchor = state.lastSelectedId;
    if (anchor == null) {
      selectSingle(targetId);
      return;
    }
    final i1 = visibleOrder.indexOf(anchor);
    final i2 = visibleOrder.indexOf(targetId);
    if (i1 < 0 || i2 < 0) {
      selectSingle(targetId);
      return;
    }
    final start = i1 < i2 ? i1 : i2;
    final end = i1 < i2 ? i2 : i1;
    final next = Set<String>.of(state.selectedIds)
      ..addAll(visibleOrder.sublist(start, end + 1));
    state = state.copyWith(selectedIds: next, lastSelectedId: targetId);
  }

  void selectAll(List<String> visibleOrder) {
    state = state.copyWith(
      selectedIds: visibleOrder.toSet(),
      lastSelectedId: visibleOrder.isNotEmpty ? visibleOrder.last : null,
    );
  }

  void clearSelection() {
    state = state.copyWith(
      selectedIds: const <String>{},
      clearLastSelected: true,
    );
  }

  void setOpenWhenDone(String id, bool enabled) {
    final next = Set<String>.of(state.openWhenDoneIds);
    if (enabled) {
      next.add(id);
    } else {
      next.remove(id);
    }
    state = state.copyWith(openWhenDoneIds: next);
  }

  Future<void> pauseIds(Iterable<String> ids) async {
    final api = _api;
    if (api == null) return;
    for (final id in ids) {
      final updated = await api.pauseDownload(id);
      if (!mounted) return;
      final nextById = Map<String, DownloadItem>.of(state.byId);
      nextById[updated.id] = updated;
      state = state.copyWith(byId: nextById);
    }
  }

  Future<void> resumeIds(Iterable<String> ids) async {
    final api = _api;
    if (api == null) return;
    for (final id in ids) {
      final updated = await api.resumeDownload(id);
      if (!mounted) return;
      final nextById = Map<String, DownloadItem>.of(state.byId);
      nextById[updated.id] = updated;
      state = state.copyWith(byId: nextById);
    }
  }

  Future<void> cancelId(String id) async {
    final api = _api;
    if (api == null) return;
    final updated = await api.cancelDownload(id);
    if (!mounted) return;
    final nextById = Map<String, DownloadItem>.of(state.byId);
    nextById[updated.id] = updated;
    state = state.copyWith(byId: nextById);
  }

  Future<void> deleteIds(Iterable<String> ids, {bool deleteFile = false}) async {
    final api = _api;
    if (api == null) return;
    for (final id in ids.toList(growable: false)) {
      await api.deleteDownload(id, deleteFile: deleteFile);
    }
  }

  Future<void> deleteCompleted() async {
    final completedIds = state.byId.values
        .where((d) => d.isCompleted)
        .map((d) => d.id)
        .toList(growable: false);
    await deleteIds(completedIds, deleteFile: false);
  }

  Future<void> stopAll() async {
    final api = _api;
    if (api == null) return;
    await api.stopAll();
  }

  Future<void> resumeAll() async {
    final api = _api;
    if (api == null) return;
    await api.resumeAll();
  }

  Future<void> moveToQueue(Iterable<String> ids, String queueId) async {
    final api = _api;
    if (api == null) return;
    for (final id in ids) {
      await api.updateDownloadMeta(id, queueId: queueId);
    }
  }

  Future<void> setDownloadSpeedLimit(String id, int bytesPerSec) async {
    final api = _api;
    if (api == null) return;
    await api.updateDownloadMeta(id, speedLimit: bytesPerSec);
  }

  Future<void> startQueue(String queueId) async {
    final api = _api;
    if (api == null) return;
    await api.startQueue(queueId);
  }

  Future<void> stopQueue(String queueId) async {
    final api = _api;
    if (api == null) return;
    await api.stopQueue(queueId);
  }

  Future<void> cancelFinishBanner() async {
    final banner = state.finishBanner;
    if (banner == null) return;
    final api = _api;
    if (api != null) {
      await api.cancelFinishAction(banner.queueId);
    }
    state = state.copyWith(clearFinishBanner: true);
  }

  Future<AppSettings?> updateSettings(Map<String, dynamic> patch) async {
    final bool? showProgressWindow = patch['showProgressWindow'] is bool
        ? patch['showProgressWindow'] as bool
        : null;
    final bool? showCompletionDialog = patch['showCompletionDialog'] is bool
        ? patch['showCompletionDialog'] as bool
        : null;
    final int? maxProgressWindows = patch['maxProgressWindows'] is num
        ? (patch['maxProgressWindows'] as num).toInt().clamp(1, 10)
        : null;
    final bool? keepProgressStandby = patch['keepProgressStandby'] is bool
        ? patch['keepProgressStandby'] as bool
        : null;
    final String? theme =
        patch['theme'] is String ? patch['theme'] as String : null;
    final String? language =
        patch['language'] is String ? patch['language'] as String : null;

    if (showProgressWindow != null ||
        showCompletionDialog != null ||
        maxProgressWindows != null ||
        keepProgressStandby != null ||
        theme != null ||
        language != null) {
      await LocalUiPrefs.save(
        showProgressWindow: showProgressWindow,
        showCompletionDialog: showCompletionDialog,
        maxProgressWindows: maxProgressWindows,
        keepProgressStandby: keepProgressStandby,
        theme: theme,
        language: language,
      );
      state = state.copyWith(
        settings: state.settings.copyWith(
          showProgressWindow: showProgressWindow,
          showCompletionDialog: showCompletionDialog,
          maxProgressWindows: maxProgressWindows,
          keepProgressStandby: keepProgressStandby,
          theme: theme,
          language: language,
        ),
      );
    }

    final api = _api;
    if (api == null) return state.settings;
    final updated = await api.updateSettings(patch);
    state = state.copyWith(settings: updated);
    await LocalUiPrefs.save(
      showProgressWindow: updated.showProgressWindow,
      showCompletionDialog: updated.showCompletionDialog,
      maxProgressWindows: updated.maxProgressWindows,
      keepProgressStandby: updated.keepProgressStandby,
      theme: updated.theme,
      language: updated.language,
    );
    return updated;
  }

  @override
  void dispose() {
    _eventSub?.cancel();
    _wsConnSub?.cancel();
    _captureController.close();
    _progressCoalesceTimer?.cancel();
    _captureUpdateController.close();
    _videoController.close();
    _autoProgressController.close();
    _uiCommandController.close();
    super.dispose();
  }
}

/// Primary Riverpod provider holding normalized downloads, queues, and settings.
final downloadsProvider =
    StateNotifierProvider<DownloadsNotifier, DownloadsState>((ref) {
  return DownloadsNotifier(ref);
});

/// Selector for a single download item so only changed rows rebuild.
final downloadByIdProvider =
    Provider.family<DownloadItem?, String>((ref, id) {
  return ref.watch(downloadsProvider.select((s) => s.byId[id]));
});

/// Selector for a single download's live segments.
final segmentsByIdProvider =
    Provider.family<List<SegmentInfo>, String>((ref, id) {
  return ref.watch(
    downloadsProvider.select((s) => s.segmentsById[id] ?? const <SegmentInfo>[]),
  );
});

/// Selector for a single row's selection state.
final isSelectedRowProvider = Provider.family<bool, String>((ref, id) {
  return ref.watch(
    downloadsProvider.select((s) => s.selectedIds.contains(id)),
  );
});

/// Derived ordered list of visible download IDs matching current filter & sort.
final visibleDownloadIdsProvider = Provider<List<String>>((ref) {
  final byId = ref.watch(downloadsProvider.select((s) => s.byId));
  final filter = ref.watch(downloadsProvider.select((s) => s.filter));
  final sortCol = ref.watch(downloadsProvider.select((s) => s.sortColumn));
  final sortAsc = ref.watch(downloadsProvider.select((s) => s.sortAscending));

  final filtered = byId.values.where((d) {
    switch (filter.kind) {
      case SidebarFilterKind.all:
        return true;
      case SidebarFilterKind.category:
        return d.category == filter.value;
      case SidebarFilterKind.unfinished:
        return !d.isCompleted;
      case SidebarFilterKind.finished:
        return d.isCompleted;
      case SidebarFilterKind.queue:
        return d.queueId == filter.value;
    }
  }).toList();

  int cmp(DownloadItem a, DownloadItem b) {
    int result;
    switch (sortCol) {
      case DownloadSortColumn.fileName:
        result = a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase());
      case DownloadSortColumn.size:
        result = a.totalSize.compareTo(b.totalSize);
      case DownloadSortColumn.status:
        result = a.status.compareTo(b.status);
      case DownloadSortColumn.timeLeft:
        result = a.etaSeconds.compareTo(b.etaSeconds);
      case DownloadSortColumn.transferRate:
        result = a.speedBps.compareTo(b.speedBps);
      case DownloadSortColumn.lastTry:
        result = a.lastTryAt.compareTo(b.lastTryAt);
      case DownloadSortColumn.description:
        result =
            a.description.toLowerCase().compareTo(b.description.toLowerCase());
    }
    if (result == 0) {
      result = a.createdAt.compareTo(b.createdAt);
    }
    return sortAsc ? result : -result;
  }

  filtered.sort(cmp);
  return filtered.map((d) => d.id).toList(growable: false);
});

/// Aggregate global speed and active download count for the bottom status bar.
final globalStatsProvider = Provider<({int speedBps, int activeCount, int totalCount})>((ref) {
  final byId = ref.watch(downloadsProvider.select((s) => s.byId));
  var speed = 0;
  var active = 0;
  for (final d in byId.values) {
    if (d.isDownloading) {
      active++;
      speed += d.speedBps;
    }
  }
  return (speedBps: speed, activeCount: active, totalCount: byId.length);
});
