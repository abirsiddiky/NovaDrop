/// Data models matching NovaDrop's `/api/v1` REST and WebSocket contract.
library;

/// All supported built-in download categories.
const List<String> kDownloadCategories = <String>[
  'General',
  'Compressed',
  'Documents',
  'Music',
  'Programs',
  'Video',
];

/// Represents one byte-range segment reported inside a [ProgressEvent].
class SegmentInfo {
  const SegmentInfo({
    required this.start,
    required this.end,
    required this.downloaded,
    required this.state,
  });

  final int start;
  final int end;
  final int downloaded;
  final String state;

  int get length => end < 0 || end < start ? 0 : (end - start + 1);

  factory SegmentInfo.fromJson(Map<String, dynamic> json) {
    return SegmentInfo(
      start: _asInt(json['start']),
      end: _asInt(json['end'], -1),
      downloaded: _asInt(json['downloaded']),
      state: (json['state'] ?? 'pending').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'start': start,
        'end': end,
        'downloaded': downloaded,
        'state': state,
      };
}

/// Live transfer progress event emitted over `/api/v1/events`.
class ProgressEvent {
  const ProgressEvent({
    required this.id,
    required this.status,
    required this.totalSize,
    required this.downloaded,
    required this.speedBps,
    required this.etaSeconds,
    required this.segments,
    required this.activeConns,
    this.error = '',
    this.peers = 0,
    this.seeds = 0,
    this.ratio = 0,
    this.uploadBps = 0,
    this.stage = '',
    this.diskStalled = false,
  });

  final String id;
  final String status;
  final int totalSize;
  final int downloaded;
  final int speedBps;
  final int etaSeconds;
  final List<SegmentInfo> segments;
  final int activeConns;
  final String error;
  final int peers;
  final int seeds;
  final double ratio;
  final int uploadBps;
  final String stage;
  final bool diskStalled;

  factory ProgressEvent.fromJson(Map<String, dynamic> json) {
    final rawSegs = json['segments'];
    final segs = rawSegs is List
        ? rawSegs
            .whereType<Map<String, dynamic>>()
            .map(SegmentInfo.fromJson)
            .toList(growable: false)
        : const <SegmentInfo>[];
    return ProgressEvent(
      id: (json['id'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      totalSize: _asInt(json['totalSize'], -1),
      downloaded: _asInt(json['downloaded']),
      speedBps: _asInt(json['speedBps']),
      etaSeconds: _asInt(json['etaSeconds'], -1),
      segments: segs,
      activeConns: _asInt(json['activeConns']),
      error: (json['error'] ?? '').toString(),
      peers: _asInt(json['peers']),
      seeds: _asInt(json['seeds']),
      ratio: _asDouble(json['ratio']),
      uploadBps: _asInt(json['uploadBps']),
      stage: (json['stage'] ?? '').toString(),
      diskStalled: json['diskStalled'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'status': status,
        'totalSize': totalSize,
        'downloaded': downloaded,
        'speedBps': speedBps,
        'etaSeconds': etaSeconds,
        'segments': segments.map((s) => s.toJson()).toList(growable: false),
        'activeConns': activeConns,
        if (error.isNotEmpty) 'error': error,
        if (stage.isNotEmpty) 'stage': stage,
      };
}

/// Represents a download record returned by the NovaDrop daemon API.
class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.url,
    required this.finalUrl,
    required this.fileName,
    required this.filePath,
    required this.category,
    required this.totalSize,
    required this.downloaded,
    required this.status,
    required this.speedBps,
    required this.etaSeconds,
    required this.createdAt,
    required this.finishedAt,
    required this.lastTryAt,
    required this.description,
    required this.errorMessage,
    required this.queueId,
    required this.maxConns,
    required this.kind,
    this.speedLimit = 0,
    this.activeConns = 0,
    this.peers = 0,
    this.seeds = 0,
    this.ratio = 0,
    this.uploadBps = 0,
    this.acceptRanges = false,
    this.showProgress = false,
    this.stage = '',
    this.diskStalled = false,
  });

  final String id;
  final String url;
  final String finalUrl;
  final String fileName;
  final String filePath;
  final String category;
  final int totalSize;
  final int downloaded;
  final String status;
  final int speedBps;
  final int etaSeconds;
  final String createdAt;
  final String finishedAt;
  final String lastTryAt;
  final String description;
  final String errorMessage;
  final String queueId;
  final int maxConns;
  final String kind;
  final int speedLimit;
  final int activeConns;
  final int peers;
  final int seeds;
  final double ratio;
  final int uploadBps;
  final bool acceptRanges;
  final bool showProgress;
  final String stage;
  final bool diskStalled;

  bool get isCompleted => status == 'completed';
  bool get isDownloading => status == 'downloading';
  bool get isPausing => status == 'pausing';
  bool get isPaused => status == 'paused';
  bool get isCancelling => status == 'cancelling';
  bool get isCancelled => status == 'cancelled' || status == 'canceled';
  bool get isQueued => status == 'queued';
  bool get isError => status == 'error';
  bool get isTorrent => kind == 'torrent';
  bool get isVideo => kind == 'video';

  double get progressFraction {
    if (isCompleted) return 1.0;
    if (totalSize <= 0) return 0.0;
    return (downloaded / totalSize).clamp(0.0, 1.0);
  }

  DownloadItem copyWith({
    String? id,
    String? url,
    String? finalUrl,
    String? fileName,
    String? filePath,
    String? category,
    int? totalSize,
    int? downloaded,
    String? status,
    int? speedBps,
    int? etaSeconds,
    String? createdAt,
    String? finishedAt,
    String? lastTryAt,
    String? description,
    String? errorMessage,
    String? queueId,
    int? maxConns,
    String? kind,
    int? speedLimit,
    int? activeConns,
    int? peers,
    int? seeds,
    double? ratio,
    int? uploadBps,
    bool? acceptRanges,
    bool? showProgress,
    String? stage,
    bool? diskStalled,
  }) {
    return DownloadItem(
      id: id ?? this.id,
      url: url ?? this.url,
      finalUrl: finalUrl ?? this.finalUrl,
      fileName: fileName ?? this.fileName,
      filePath: filePath ?? this.filePath,
      category: category ?? this.category,
      totalSize: totalSize ?? this.totalSize,
      downloaded: downloaded ?? this.downloaded,
      status: status ?? this.status,
      speedBps: speedBps ?? this.speedBps,
      etaSeconds: etaSeconds ?? this.etaSeconds,
      createdAt: createdAt ?? this.createdAt,
      finishedAt: finishedAt ?? this.finishedAt,
      lastTryAt: lastTryAt ?? this.lastTryAt,
      description: description ?? this.description,
      errorMessage: errorMessage ?? this.errorMessage,
      queueId: queueId ?? this.queueId,
      maxConns: maxConns ?? this.maxConns,
      kind: kind ?? this.kind,
      speedLimit: speedLimit ?? this.speedLimit,
      activeConns: activeConns ?? this.activeConns,
      peers: peers ?? this.peers,
      seeds: seeds ?? this.seeds,
      ratio: ratio ?? this.ratio,
      uploadBps: uploadBps ?? this.uploadBps,
      acceptRanges: acceptRanges ?? this.acceptRanges,
      showProgress: showProgress ?? this.showProgress,
      stage: stage ?? this.stage,
      diskStalled: diskStalled ?? this.diskStalled,
    );
  }

  factory DownloadItem.fromJson(Map<String, dynamic> json) {
    return DownloadItem(
      id: (json['id'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      finalUrl: (json['finalUrl'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      category: (json['category'] ?? 'General').toString(),
      totalSize: _asInt(json['totalSize'], -1),
      downloaded: _asInt(json['downloaded']),
      status: (json['status'] ?? 'queued').toString(),
      speedBps: _asInt(json['speedBps']),
      etaSeconds: _asInt(json['etaSeconds'], -1),
      createdAt: (json['createdAt'] ?? '').toString(),
      finishedAt: (json['finishedAt'] ?? '').toString(),
      lastTryAt: (json['lastTryAt'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      errorMessage: (json['errorMessage'] ?? '').toString(),
      queueId: (json['queueId'] ?? 'main').toString(),
      maxConns: _asInt(json['maxConns'], 8),
      kind: (json['kind'] ?? 'http').toString(),
      speedLimit: _asInt(json['speedLimit']),
      activeConns: _asInt(json['activeConns']),
      acceptRanges: json['acceptRanges'] == true,
      showProgress: json['showProgress'] == true,
      stage: (json['stage'] ?? '').toString(),
      diskStalled: json['diskStalled'] == true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'url': url,
        'finalUrl': finalUrl,
        'fileName': fileName,
        'filePath': filePath,
        'category': category,
        'totalSize': totalSize,
        'downloaded': downloaded,
        'status': status,
        'speedBps': speedBps,
        'etaSeconds': etaSeconds,
        'createdAt': createdAt,
        'finishedAt': finishedAt,
        'lastTryAt': lastTryAt,
        'description': description,
        'errorMessage': errorMessage,
        'queueId': queueId,
        'maxConns': maxConns,
        'kind': kind,
        'speedLimit': speedLimit,
        'acceptRanges': acceptRanges,
      };
}

/// Metadata returned by `POST /api/v1/probe`.
class ProbeResult {
  const ProbeResult({
    required this.finalUrl,
    required this.fileName,
    required this.totalSize,
    required this.acceptRanges,
    required this.contentType,
    required this.category,
  });

  final String finalUrl;
  final String fileName;
  final int totalSize;
  final bool acceptRanges;
  final String contentType;
  final String category;

  factory ProbeResult.fromJson(Map<String, dynamic> json) {
    return ProbeResult(
      finalUrl: (json['finalUrl'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      totalSize: _asInt(json['totalSize'], -1),
      acceptRanges: json['acceptRanges'] == true,
      contentType: (json['contentType'] ?? '').toString(),
      category: (json['category'] ?? 'General').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'finalUrl': finalUrl,
        'fileName': fileName,
        'totalSize': totalSize,
        'acceptRanges': acceptRanges,
        'contentType': contentType,
        'category': category,
      };
}

/// Result of `POST /api/v1/downloads`, capturing duplicate responses (HTTP 409).
class AddDownloadResult {
  const AddDownloadResult({
    required this.duplicate,
    required this.download,
    this.existingId = '',
  });

  final bool duplicate;
  final String existingId;
  final DownloadItem download;
}

/// Represents a download queue and its optional schedule.
class QueueItem {
  const QueueItem({
    required this.id,
    required this.name,
    required this.maxConcurrent,
    required this.enabled,
    required this.startTime,
    required this.stopTime,
    required this.daysMask,
    required this.onFinish,
  });

  final String id;
  final String name;
  final int maxConcurrent;
  final bool enabled;
  final String startTime;
  final String stopTime;
  final int daysMask;
  final String onFinish;

  QueueItem copyWith({
    String? id,
    String? name,
    int? maxConcurrent,
    bool? enabled,
    String? startTime,
    String? stopTime,
    int? daysMask,
    String? onFinish,
  }) {
    return QueueItem(
      id: id ?? this.id,
      name: name ?? this.name,
      maxConcurrent: maxConcurrent ?? this.maxConcurrent,
      enabled: enabled ?? this.enabled,
      startTime: startTime ?? this.startTime,
      stopTime: stopTime ?? this.stopTime,
      daysMask: daysMask ?? this.daysMask,
      onFinish: onFinish ?? this.onFinish,
    );
  }

  factory QueueItem.fromJson(Map<String, dynamic> json) {
    return QueueItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      maxConcurrent: _asInt(json['maxConcurrent'], 3),
      enabled: json['enabled'] != false,
      startTime: (json['startTime'] ?? '').toString(),
      stopTime: (json['stopTime'] ?? '').toString(),
      daysMask: _asInt(json['daysMask'], 127),
      onFinish: (json['onFinish'] ?? 'none').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'maxConcurrent': maxConcurrent,
        'enabled': enabled,
        'startTime': startTime,
        'stopTime': stopTime,
        'daysMask': daysMask,
        'onFinish': onFinish,
      };
}

/// Persistent application settings synchronized via `/api/v1/settings`.
class AppSettings {
  const AppSettings({
    this.maxConnsDefault = 8,
    this.globalSpeedLimit = 0,
    this.perDownloadLimit = 0,
    this.downloadsRoot = '',
    this.browserCaptureEnabled = true,
    this.minCaptureSizeKB = 512,
    this.captureExtensions = const <String>[
      'zip', 'rar', '7z', 'tar', 'gz', 'iso',
      'pdf', 'doc', 'docx', 'xls', 'xlsx', 'ppt', 'pptx', 'epub',
      'mp3', 'flac', 'wav', 'aac', 'ogg', 'm4a',
      'exe', 'msi', 'apk', 'dmg', 'deb', 'rpm',
      'mp4', 'mkv', 'avi', 'mov', 'webm', 'flv', 'bin',
    ],
    this.captureExcludedHosts = const <String>[],
    this.askBeforeStart = true,
    this.startWithWindows = false,
    this.minimizeToTray = true,
    this.keepDaemonRunning = true,
    this.categoryDirs = const <String, String>{},
    this.proxy = 'system',
    this.proxyHasAuth = false,
    this.userAgent = 'NovaDrop/1.0',
    this.theme = 'system',
    this.language = 'en',
    this.torrentEnabled = true,
    this.torrentFirstUseAcknowledged = false,
    this.torrentListenPort = 0,
    this.torrentUploadLimit = 0,
    this.seedAfterFinish = false,
    this.seedRatioLimit = 1.0,
    this.seedMinutesLimit = 0,
    this.showProgressWindow = true,
    this.showCompletionDialog = true,
    this.maxProgressWindows = 3,
    this.keepProgressStandby = true,
    this.preallocate = 'sparse',
    this.largeFileMaxConns = 0,
  });

  final int maxConnsDefault;
  final int globalSpeedLimit;
  final int perDownloadLimit;
  final String downloadsRoot;
  final bool browserCaptureEnabled;
  final int minCaptureSizeKB;
  final List<String> captureExtensions;
  final List<String> captureExcludedHosts;
  final bool askBeforeStart;
  final bool startWithWindows;
  final bool minimizeToTray;
  final bool keepDaemonRunning;
  final Map<String, String> categoryDirs;
  final String proxy;
  final bool proxyHasAuth;
  final String userAgent;
  final String theme;
  final String language;
  final bool torrentEnabled;
  final bool torrentFirstUseAcknowledged;
  final int torrentListenPort;
  final int torrentUploadLimit;
  final bool seedAfterFinish;
  final double seedRatioLimit;
  final int seedMinutesLimit;
  final bool showProgressWindow;
  final bool showCompletionDialog;
  final int maxProgressWindows;
  final bool keepProgressStandby;
  final String preallocate;
  final int largeFileMaxConns;

  AppSettings copyWith({
    int? maxConnsDefault,
    int? globalSpeedLimit,
    int? perDownloadLimit,
    String? downloadsRoot,
    bool? browserCaptureEnabled,
    int? minCaptureSizeKB,
    List<String>? captureExtensions,
    List<String>? captureExcludedHosts,
    bool? askBeforeStart,
    bool? startWithWindows,
    bool? minimizeToTray,
    bool? keepDaemonRunning,
    Map<String, String>? categoryDirs,
    String? proxy,
    bool? proxyHasAuth,
    String? userAgent,
    String? theme,
    String? language,
    bool? torrentEnabled,
    bool? torrentFirstUseAcknowledged,
    bool? showProgressWindow,
    bool? showCompletionDialog,
    int? maxProgressWindows,
    bool? keepProgressStandby,
    String? preallocate,
    int? largeFileMaxConns,
  }) {
    return AppSettings(
      maxConnsDefault: maxConnsDefault ?? this.maxConnsDefault,
      globalSpeedLimit: globalSpeedLimit ?? this.globalSpeedLimit,
      perDownloadLimit: perDownloadLimit ?? this.perDownloadLimit,
      downloadsRoot: downloadsRoot ?? this.downloadsRoot,
      browserCaptureEnabled:
          browserCaptureEnabled ?? this.browserCaptureEnabled,
      minCaptureSizeKB: minCaptureSizeKB ?? this.minCaptureSizeKB,
      captureExtensions: captureExtensions ?? this.captureExtensions,
      captureExcludedHosts: captureExcludedHosts ?? this.captureExcludedHosts,
      askBeforeStart: askBeforeStart ?? this.askBeforeStart,
      startWithWindows: startWithWindows ?? this.startWithWindows,
      minimizeToTray: minimizeToTray ?? this.minimizeToTray,
      keepDaemonRunning: keepDaemonRunning ?? this.keepDaemonRunning,
      categoryDirs: categoryDirs ?? this.categoryDirs,
      proxy: proxy ?? this.proxy,
      proxyHasAuth: proxyHasAuth ?? this.proxyHasAuth,
      userAgent: userAgent ?? this.userAgent,
      theme: theme ?? this.theme,
      language: language ?? this.language,
      torrentEnabled: torrentEnabled ?? this.torrentEnabled,
      torrentFirstUseAcknowledged:
          torrentFirstUseAcknowledged ?? this.torrentFirstUseAcknowledged,
      torrentListenPort: torrentListenPort,
      torrentUploadLimit: torrentUploadLimit,
      seedAfterFinish: seedAfterFinish,
      seedRatioLimit: seedRatioLimit,
      seedMinutesLimit: seedMinutesLimit,
      showProgressWindow: showProgressWindow ?? this.showProgressWindow,
      showCompletionDialog: showCompletionDialog ?? this.showCompletionDialog,
      maxProgressWindows: maxProgressWindows ?? this.maxProgressWindows,
      keepProgressStandby: keepProgressStandby ?? this.keepProgressStandby,
      preallocate: preallocate ?? this.preallocate,
      largeFileMaxConns: largeFileMaxConns ?? this.largeFileMaxConns,
    );
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) {
    final extList = json['captureExtensions'] is List
        ? (json['captureExtensions'] as List)
            .map((e) => e.toString())
            .toList(growable: false)
        : const AppSettings().captureExtensions;
    final hostList = json['captureExcludedHosts'] is List
        ? (json['captureExcludedHosts'] as List)
            .map((e) => e.toString())
            .toList(growable: false)
        : const <String>[];
    final catMap = <String, String>{};
    if (json['categoryDirs'] is Map) {
      (json['categoryDirs'] as Map).forEach((k, v) {
        catMap[k.toString()] = v.toString();
      });
    }
    return AppSettings(
      maxConnsDefault: _asInt(json['maxConnsDefault'], 8),
      globalSpeedLimit: _asInt(json['globalSpeedLimit']),
      perDownloadLimit: _asInt(json['perDownloadLimit']),
      downloadsRoot: (json['downloadsRoot'] ?? '').toString(),
      browserCaptureEnabled: json['browserCaptureEnabled'] != false,
      minCaptureSizeKB: _asInt(json['minCaptureSizeKB'], 512),
      captureExtensions: extList,
      captureExcludedHosts: hostList,
      askBeforeStart: json['askBeforeStart'] != false,
      startWithWindows: json['startWithWindows'] == true,
      minimizeToTray: json['minimizeToTray'] != false,
      keepDaemonRunning: json['keepDaemonRunning'] != false,
      categoryDirs: catMap,
      proxy: (json['proxy'] ?? 'system').toString(),
      proxyHasAuth: json['proxyHasAuth'] == true,
      userAgent: (json['userAgent'] ?? 'NovaDrop/1.0').toString(),
      theme: (json['theme'] ?? 'system').toString(),
      language: (json['language'] ?? 'en').toString(),
      torrentEnabled: json['torrentEnabled'] != false,
      torrentFirstUseAcknowledged: json['torrentFirstUseAcknowledged'] == true,
      torrentListenPort: _asInt(json['torrentListenPort']),
      torrentUploadLimit: _asInt(json['torrentUploadLimit']),
      seedAfterFinish: json['seedAfterFinish'] == true,
      seedRatioLimit: _asDouble(json['seedRatioLimit'], 1.0),
      seedMinutesLimit: _asInt(json['seedMinutesLimit']),
      showProgressWindow: json['showProgressWindow'] != false,
      showCompletionDialog: json['showCompletionDialog'] != false,
      maxProgressWindows: _asInt(json['maxProgressWindows'], 3).clamp(1, 10),
      keepProgressStandby: json['keepProgressStandby'] != false,
      preallocate: (json['preallocate'] ?? 'sparse').toString(),
      largeFileMaxConns: _asInt(json['largeFileMaxConns']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'maxConnsDefault': maxConnsDefault,
        'globalSpeedLimit': globalSpeedLimit,
        'perDownloadLimit': perDownloadLimit,
        'downloadsRoot': downloadsRoot,
        'browserCaptureEnabled': browserCaptureEnabled,
        'minCaptureSizeKB': minCaptureSizeKB,
        'captureExtensions': captureExtensions,
        'captureExcludedHosts': captureExcludedHosts,
        'askBeforeStart': askBeforeStart,
        'startWithWindows': startWithWindows,
        'minimizeToTray': minimizeToTray,
        'keepDaemonRunning': keepDaemonRunning,
        'categoryDirs': categoryDirs,
        'proxy': proxy,
        'userAgent': userAgent,
        'theme': theme,
        'language': language,
        'torrentEnabled': torrentEnabled,
        'torrentFirstUseAcknowledged': torrentFirstUseAcknowledged,
        'torrentListenPort': torrentListenPort,
        'torrentUploadLimit': torrentUploadLimit,
        'seedAfterFinish': seedAfterFinish,
        'seedRatioLimit': seedRatioLimit,
        'seedMinutesLimit': seedMinutesLimit,
        'showProgressWindow': showProgressWindow,
        'showCompletionDialog': showCompletionDialog,
        'maxProgressWindows': maxProgressWindows,
        'keepProgressStandby': keepProgressStandby,
        'preallocate': preallocate,
        'largeFileMaxConns': largeFileMaxConns,
      };
}

/// Browser-captured download request delivered via WebSocket `capture_request`.
class CaptureRequest {
  const CaptureRequest({
    required this.url,
    required this.fileName,
    required this.size,
    this.captureId = '',
    this.finalUrl = '',
    this.headers = const <String, String>{},
    this.mime = '',
    this.referer = '',
    this.source = 'browser',
    this.category = '',
  });

  final String captureId;
  final String url;
  final String finalUrl;
  final Map<String, String> headers;
  final String fileName;
  final int size;
  final String mime;
  final String referer;
  final String source;
  final String category;

  factory CaptureRequest.fromJson(Map<String, dynamic> json) {
    final hdrs = <String, String>{};
    if (json['headers'] is Map) {
      (json['headers'] as Map).forEach((k, v) {
        hdrs[k.toString()] = v.toString();
      });
    }
    return CaptureRequest(
      captureId: (json['captureId'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
      finalUrl: (json['finalUrl'] ?? '').toString(),
      headers: hdrs,
      fileName: (json['fileName'] ?? '').toString(),
      size: _asInt(json['size'], -1),
      mime: (json['mime'] ?? '').toString(),
      referer: (json['referer'] ?? '').toString(),
      source: (json['source'] ?? 'browser').toString(),
      category: (json['category'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'captureId': captureId,
        'url': url,
        'finalUrl': finalUrl,
        'headers': headers,
        'fileName': fileName,
        'size': size,
        'mime': mime,
        'referer': referer,
        'source': source,
        'category': category,
      };
}

/// Asynchronous probe enrichment delivered via WebSocket `capture_update`.
class CaptureUpdate {
  const CaptureUpdate({
    required this.captureId,
    this.finalUrl = '',
    this.fileName = '',
    this.totalSize = -1,
    this.acceptRanges = false,
    this.category = '',
    this.probeError = '',
  });

  final String captureId;
  final String finalUrl;
  final String fileName;
  final int totalSize;
  final bool acceptRanges;
  final String category;
  final String probeError;

  factory CaptureUpdate.fromJson(Map<String, dynamic> json) {
    return CaptureUpdate(
      captureId: (json['captureId'] ?? '').toString(),
      finalUrl: (json['finalUrl'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      totalSize: _asInt(json['totalSize'], -1),
      acceptRanges: json['acceptRanges'] == true,
      category: (json['category'] ?? '').toString(),
      probeError: (json['probeError'] ?? '').toString(),
    );
  }
}

/// Generic envelope for all WebSocket `/api/v1/events` messages.
class DaemonEvent {
  const DaemonEvent({
    required this.type,
    required this.data,
    this.target = '',
    this.cmd = '',
  });

  final String type;
  final dynamic data;
  final String target;
  final String cmd;

  factory DaemonEvent.fromJson(Map<String, dynamic> json) {
    return DaemonEvent(
      type: (json['type'] ?? '').toString(),
      data: json['data'],
      target: (json['target'] ?? '').toString(),
      cmd: (json['cmd'] ?? '').toString(),
    );
  }
}

int _asInt(dynamic value, [int fallback = 0]) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

double _asDouble(dynamic value, [double fallback = 0]) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value) ?? fallback;
  return fallback;
}

/// Single external helper tool installation details (`yt-dlp` or `ffmpeg`).
class ToolBinaryInfo {
  const ToolBinaryInfo({
    this.installed = false,
    this.version = '',
    this.path = '',
  });

  final bool installed;
  final String version;
  final String path;

  factory ToolBinaryInfo.fromJson(Map<String, dynamic> json) {
    return ToolBinaryInfo(
      installed: json['installed'] == true,
      version: (json['version'] ?? '').toString(),
      path: (json['path'] ?? '').toString(),
    );
  }
}

/// Live asynchronous installation job state for external video tools.
class ToolInstallJob {
  const ToolInstallJob({
    this.id = '',
    this.state = 'idle',
    this.tool = '',
    this.percent = 0,
    this.bytesDone = 0,
    this.bytesTotal = 0,
    this.speedBps = 0,
    this.error = '',
  });

  final String id;
  final String state; // idle | downloading | extracting | verifying | done | error
  final String tool;
  final int percent;
  final int bytesDone;
  final int bytesTotal;
  final int speedBps;
  final String error;

  bool get isRunning =>
      state == 'downloading' || state == 'extracting' || state == 'verifying';
  bool get isError => state == 'error';
  bool get isDone => state == 'done';

  double? get progressFraction {
    if (state == 'extracting' || state == 'verifying') return null;
    if (bytesTotal > 0 && bytesDone >= 0) {
      return (bytesDone / bytesTotal).clamp(0.0, 1.0);
    }
    if (percent > 0) {
      return (percent / 100.0).clamp(0.0, 1.0);
    }
    return null;
  }

  factory ToolInstallJob.fromJson(Map<String, dynamic> json) {
    return ToolInstallJob(
      id: (json['id'] ?? '').toString(),
      state: (json['state'] ?? 'idle').toString(),
      tool: (json['tool'] ?? '').toString(),
      percent: _asInt(json['percent']),
      bytesDone: _asInt(json['bytesDone']),
      bytesTotal: _asInt(json['bytesTotal']),
      speedBps: _asInt(json['speedBps']),
      error: (json['error'] ?? '').toString(),
    );
  }
}

/// External video tools installation status returned by `/api/v1/tools/status`
/// and WebSocket `"tools_progress"` events.
class ToolStatus {
  const ToolStatus({
    required this.ytDlpInstalled,
    required this.ytDlpPath,
    required this.ffmpegInstalled,
    required this.ffmpegPath,
    required this.toolsDir,
    this.ytDlp = const ToolBinaryInfo(),
    this.ffmpeg = const ToolBinaryInfo(),
    this.job = const ToolInstallJob(),
  });

  final bool ytDlpInstalled;
  final String ytDlpPath;
  final bool ffmpegInstalled;
  final String ffmpegPath;
  final String toolsDir;
  final ToolBinaryInfo ytDlp;
  final ToolBinaryInfo ffmpeg;
  final ToolInstallJob job;

  bool get isReady => ytDlpInstalled && ffmpegInstalled;

  factory ToolStatus.fromJson(Map<String, dynamic> json) {
    final ytMap = json['ytDlp'];
    final ffMap = json['ffmpeg'];
    final jobMap = json['job'];

    final ytInstalled = ytMap is Map<String, dynamic>
        ? (ytMap['installed'] == true)
        : (json['ytDlpInstalled'] == true);
    final ytPath = ytMap is Map<String, dynamic>
        ? (ytMap['path'] ?? '').toString()
        : (json['ytDlpPath'] ?? '').toString();
    final ytVersion = ytMap is Map<String, dynamic>
        ? (ytMap['version'] ?? '').toString()
        : '';

    final ffInstalled = ffMap is Map<String, dynamic>
        ? (ffMap['installed'] == true)
        : (json['ffmpegInstalled'] == true);
    final ffPath = ffMap is Map<String, dynamic>
        ? (ffMap['path'] ?? '').toString()
        : (json['ffmpegPath'] ?? '').toString();
    final ffVersion = ffMap is Map<String, dynamic>
        ? (ffMap['version'] ?? '').toString()
        : '';

    return ToolStatus(
      ytDlpInstalled: ytInstalled,
      ytDlpPath: ytPath,
      ffmpegInstalled: ffInstalled,
      ffmpegPath: ffPath,
      toolsDir: (json['toolsDir'] ?? '').toString(),
      ytDlp: ToolBinaryInfo(
        installed: ytInstalled,
        version: ytVersion,
        path: ytPath,
      ),
      ffmpeg: ToolBinaryInfo(
        installed: ffInstalled,
        version: ffVersion,
        path: ffPath,
      ),
      job: jobMap is Map<String, dynamic>
          ? ToolInstallJob.fromJson(jobMap)
          : const ToolInstallJob(),
    );
  }
}

/// One selectable video/audio quality format from `/api/v1/video/analyze`.
class VideoFormat {
  const VideoFormat({
    required this.id,
    required this.label,
    required this.ext,
    required this.height,
    required this.sizeApprox,
    required this.hasAudio,
    required this.hasVideo,
  });

  final String id;
  final String label;
  final String ext;
  final int height;
  final int sizeApprox;
  final bool hasAudio;
  final bool hasVideo;

  factory VideoFormat.fromJson(Map<String, dynamic> json) {
    return VideoFormat(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      ext: (json['ext'] ?? 'mp4').toString(),
      height: _asInt(json['height']),
      sizeApprox: _asInt(json['sizeApprox']),
      hasAudio: json['hasAudio'] == true,
      hasVideo: json['hasVideo'] == true,
    );
  }
}

/// Result returned by `/api/v1/video/analyze` and `"video_detected"` WS events.
class VideoAnalyzeResult {
  const VideoAnalyzeResult({
    required this.title,
    required this.thumbnail,
    required this.pageUrl,
    required this.formats,
  });

  final String title;
  final String thumbnail;
  final String pageUrl;
  final List<VideoFormat> formats;

  factory VideoAnalyzeResult.fromJson(Map<String, dynamic> json) {
    final raw = json['formats'];
    final fmts = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(VideoFormat.fromJson)
            .toList(growable: false)
        : const <VideoFormat>[];
    return VideoAnalyzeResult(
      title: (json['title'] ?? '').toString(),
      thumbnail: (json['thumbnail'] ?? '').toString(),
      pageUrl: (json['pageUrl'] ?? '').toString(),
      formats: fmts,
    );
  }
}

/// Event emitted when the browser extension clicks "Download video" on a page
/// (`POST /api/v1/video/detected` -> WS `"video_detected"`).
class VideoDetectedEvent {
  const VideoDetectedEvent({
    required this.pageUrl,
    this.requestId = '',
    this.title = '',
    this.browser = '',
    this.preAnalyzed,
  });

  final String requestId;
  final String pageUrl;
  final String title;
  final String browser;
  final VideoAnalyzeResult? preAnalyzed;

  factory VideoDetectedEvent.fromJson(Map<String, dynamic> json) {
    final rawFormats = json['formats'];
    VideoAnalyzeResult? pre;
    if (rawFormats is List && rawFormats.isNotEmpty) {
      pre = VideoAnalyzeResult.fromJson(json);
    }
    return VideoDetectedEvent(
      requestId: (json['requestId'] ?? '').toString(),
      pageUrl: (json['pageUrl'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      browser: (json['browser'] ?? '').toString(),
      preAnalyzed: pre,
    );
  }
}

/// One file inside a BitTorrent payload.
class TorrentFileEntry {
  const TorrentFileEntry({
    required this.index,
    required this.path,
    required this.size,
    this.bytesCompleted = 0,
    this.selected = true,
  });

  final int index;
  final String path;
  final int size;
  final int bytesCompleted;
  final bool selected;

  factory TorrentFileEntry.fromJson(Map<String, dynamic> json) {
    return TorrentFileEntry(
      index: _asInt(json['index']),
      path: (json['path'] ?? '').toString(),
      size: _asInt(json['size']),
      bytesCompleted: _asInt(json['bytesCompleted']),
      selected: json['selected'] != false,
    );
  }
}

/// Metadata returned by `POST /api/v1/torrents`.
class TorrentMetadata {
  const TorrentMetadata({
    required this.id,
    required this.name,
    required this.infoHash,
    required this.totalSize,
    required this.files,
  });

  final String id;
  final String name;
  final String infoHash;
  final int totalSize;
  final List<TorrentFileEntry> files;

  factory TorrentMetadata.fromJson(Map<String, dynamic> json) {
    final raw = json['files'];
    final files = raw is List
        ? raw
            .whereType<Map<String, dynamic>>()
            .map(TorrentFileEntry.fromJson)
            .toList(growable: false)
        : const <TorrentFileEntry>[];
    return TorrentMetadata(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      infoHash: (json['infoHash'] ?? '').toString(),
      totalSize: _asInt(json['totalSize']),
      files: files,
    );
  }
}

/// Connected peer entry inside [TorrentDetails].
class TorrentPeer {
  const TorrentPeer({required this.address, required this.clientName});

  final String address;
  final String clientName;

  factory TorrentPeer.fromJson(Map<String, dynamic> json) {
    return TorrentPeer(
      address: (json['address'] ?? '').toString(),
      clientName: (json['clientName'] ?? '').toString(),
    );
  }
}

/// Tracker entry inside [TorrentDetails].
class TorrentTracker {
  const TorrentTracker({required this.url});

  final String url;

  factory TorrentTracker.fromJson(Map<String, dynamic> json) {
    return TorrentTracker(url: (json['url'] ?? '').toString());
  }
}

/// Full live inspection data returned by `GET /api/v1/torrents/{id}/details`.
class TorrentDetails {
  const TorrentDetails({
    required this.id,
    required this.name,
    required this.infoHash,
    required this.totalSize,
    required this.downloaded,
    required this.uploaded,
    required this.ratio,
    required this.peers,
    required this.seeds,
    required this.downloadBps,
    required this.uploadBps,
    required this.files,
    required this.peerList,
    required this.trackers,
  });

  final String id;
  final String name;
  final String infoHash;
  final int totalSize;
  final int downloaded;
  final int uploaded;
  final double ratio;
  final int peers;
  final int seeds;
  final int downloadBps;
  final int uploadBps;
  final List<TorrentFileEntry> files;
  final List<TorrentPeer> peerList;
  final List<TorrentTracker> trackers;

  factory TorrentDetails.fromJson(Map<String, dynamic> json) {
    final files = (json['files'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(TorrentFileEntry.fromJson)
        .toList(growable: false);
    final peerList = (json['peerList'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(TorrentPeer.fromJson)
        .toList(growable: false);
    final trackers = (json['trackers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(TorrentTracker.fromJson)
        .toList(growable: false);

    return TorrentDetails(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      infoHash: (json['infoHash'] ?? '').toString(),
      totalSize: _asInt(json['totalSize']),
      downloaded: _asInt(json['downloaded']),
      uploaded: _asInt(json['uploaded']),
      ratio: _asDouble(json['ratio']),
      peers: _asInt(json['peers']),
      seeds: _asInt(json['seeds']),
      downloadBps: _asInt(json['downloadBps']),
      uploadBps: _asInt(json['uploadBps']),
      files: files,
      peerList: peerList,
      trackers: trackers,
    );
  }
}

/// Live presence state for one browser extension from `/api/v1/extension/status`.
class ExtensionPresence {
  const ExtensionPresence({
    required this.browser,
    required this.connected,
    required this.lastSeenAt,
    required this.version,
  });

  final String browser;
  final bool connected;
  final String lastSeenAt;
  final String version;

  factory ExtensionPresence.fromJson(Map<String, dynamic> json) {
    return ExtensionPresence(
      browser: (json['browser'] ?? '').toString().toLowerCase(),
      connected: json['connected'] == true,
      lastSeenAt: (json['lastSeenAt'] ?? '').toString(),
      version: (json['version'] ?? '').toString(),
    );
  }
}

/// Native messaging host registration status for a single browser.
class HostBrowserStatus {
  const HostBrowserStatus({
    required this.browser,
    required this.registered,
    required this.manifestPath,
    required this.hostPath,
    required this.hostExists,
  });

  final String browser;
  final bool registered;
  final String manifestPath;
  final String hostPath;
  final bool hostExists;

  factory HostBrowserStatus.fromJson(Map<String, dynamic> json) {
    return HostBrowserStatus(
      browser: (json['browser'] ?? '').toString().toLowerCase(),
      registered: json['registered'] == true,
      manifestPath: (json['manifestPath'] ?? '').toString(),
      hostPath: (json['hostPath'] ?? '').toString(),
      hostExists: json['hostExists'] == true,
    );
  }
}

/// Aggregate native messaging host registration check from
/// `/api/v1/extension/host-status`.
class HostStatus {
  const HostStatus({
    required this.ok,
    required this.browsers,
  });

  final bool ok;
  final List<HostBrowserStatus> browsers;

  factory HostStatus.fromJson(Map<String, dynamic> json) {
    final raw = json['browsers'] as List<dynamic>? ?? const <dynamic>[];
    return HostStatus(
      ok: json['ok'] == true,
      browsers: raw
          .whereType<Map<String, dynamic>>()
          .map(HostBrowserStatus.fromJson)
          .toList(growable: false),
    );
  }
}
