/// Authenticated HTTP client for NovaDrop's local `/api/v1` REST API.
library;

import 'dart:convert';
import 'package:http/http.dart' as http;

import 'models.dart';

/// Error thrown when the NovaDrop daemon responds with an HTTP 4xx/5xx error.
class ApiException implements Exception {
  const ApiException(this.statusCode, this.message, {this.errorCode = ''});

  final int statusCode;
  final String message;
  final String errorCode;

  @override
  String toString() => 'ApiException($statusCode): $message';
}

/// Talks to `novadropd` over `http://127.0.0.1:<port>/api/v1` with `X-Auth-Token`.
/// Every API call enforces an 8-second timeout (except health at 2 s and
/// yt-dlp video analysis at 45 s) so the UI never hangs indefinitely.
class ApiClient {
  ApiClient({
    required this.port,
    required this.token,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  static const Duration defaultTimeout = Duration(seconds: 8);
  static const Duration healthTimeout = Duration(seconds: 2);
  static const Duration analyzeVideoTimeout = Duration(seconds: 45);

  final int port;
  final String token;
  final http.Client _http;

  String get baseUrl => 'http://127.0.0.1:$port';

  Map<String, String> _headers({bool jsonBody = false}) => <String, String>{
        'X-Auth-Token': token,
        if (jsonBody) 'Content-Type': 'application/json',
      };

  Future<http.Response> _get(Uri uri, {Duration timeout = defaultTimeout}) =>
      _http.get(uri, headers: _headers()).timeout(timeout);

  Future<http.Response> _post(
    Uri uri, {
    Object? body,
    bool jsonBody = false,
    Duration timeout = defaultTimeout,
  }) =>
      _http
          .post(uri, headers: _headers(jsonBody: jsonBody), body: body)
          .timeout(timeout);

  Future<http.Response> _put(
    Uri uri, {
    Object? body,
    bool jsonBody = false,
    Duration timeout = defaultTimeout,
  }) =>
      _http
          .put(uri, headers: _headers(jsonBody: jsonBody), body: body)
          .timeout(timeout);

  Future<http.Response> _delete(Uri uri, {Duration timeout = defaultTimeout}) =>
      _http.delete(uri, headers: _headers()).timeout(timeout);

  Future<bool> health() async {
    try {
      final resp = await _get(
        Uri.parse('$baseUrl/api/v1/health'),
        timeout: healthTimeout,
      );
      if (resp.statusCode != 200) return false;
      final map = jsonDecode(resp.body) as Map<String, dynamic>;
      return map['ok'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<ProbeResult> probe(
    String url, {
    Map<String, String>? headers,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/probe'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'url': url,
        if (headers != null && headers.isNotEmpty) 'headers': headers,
      }),
    );
    _ensureOk(resp);
    return ProbeResult.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<List<DownloadItem>> listDownloads({
    String? status,
    String? category,
    String? queueId,
    bool recover = false,
  }) async {
    final params = <String, String>{};
    if (status != null && status.isNotEmpty) params['status'] = status;
    if (category != null && category.isNotEmpty) params['category'] = category;
    if (queueId != null && queueId.isNotEmpty) params['queueId'] = queueId;
    if (recover) params['recover'] = '1';
    final uri = Uri.parse('$baseUrl/api/v1/downloads')
        .replace(queryParameters: params.isEmpty ? null : params);
    final resp = await _get(uri);
    _ensureOk(resp);
    final list = jsonDecode(resp.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(DownloadItem.fromJson)
        .toList(growable: false);
  }

  Future<DownloadItem> getDownload(String id) async {
    final resp = await _get(
      Uri.parse('$baseUrl/api/v1/downloads/${Uri.encodeComponent(id)}'),
    );
    _ensureOk(resp);
    return DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<AddDownloadResult> addDownload({
    required String url,
    Map<String, String>? headers,
    String? captureId,
    String? fileName,
    String? savePath,
    String? category,
    int? maxConns,
    int? speedLimit,
    String? queueId,
    bool startNow = true,
    String? description,
    bool allowDuplicate = false,
    bool showProgress = false,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/downloads'),
      jsonBody: true,
      timeout: const Duration(seconds: 20),
      body: jsonEncode(<String, dynamic>{
        'url': url,
        if (headers != null && headers.isNotEmpty) 'headers': headers,
        if (captureId != null && captureId.isNotEmpty) 'captureId': captureId,
        if (fileName != null && fileName.isNotEmpty) 'fileName': fileName,
        if (savePath != null && savePath.isNotEmpty) 'savePath': savePath,
        if (category != null && category.isNotEmpty) 'category': category,
        if (maxConns != null && maxConns > 0) 'maxConns': maxConns,
        if (speedLimit != null && speedLimit > 0) 'speedLimit': speedLimit,
        if (queueId != null && queueId.isNotEmpty) 'queueId': queueId,
        'startNow': startNow,
        if (description != null && description.isNotEmpty)
          'description': description,
        if (allowDuplicate) 'allowDuplicate': true,
        if (showProgress) 'showProgress': true,
      }),
    );

    if (resp.statusCode == 409) {
      final map = jsonDecode(resp.body) as Map<String, dynamic>;
      return AddDownloadResult(
        duplicate: true,
        existingId: (map['existingId'] ?? '').toString(),
        download: DownloadItem.fromJson(
          (map['download'] as Map<String, dynamic>?) ?? <String, dynamic>{},
        ),
      );
    }

    _ensureOk(resp);
    return AddDownloadResult(
      duplicate: false,
      download:
          DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>),
    );
  }

  Future<DownloadItem> updateDownloadMeta(
    String id, {
    String? queueId,
    int? speedLimit,
  }) async {
    final resp = await _put(
      Uri.parse('$baseUrl/api/v1/downloads/${Uri.encodeComponent(id)}'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'queueId': ?queueId,
        'speedLimit': ?speedLimit,
      }),
    );
    _ensureOk(resp);
    return DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<DownloadItem> pauseDownload(String id) =>
      _downloadAction(id, 'pause');

  Future<DownloadItem> resumeDownload(String id) =>
      _downloadAction(id, 'resume');

  Future<DownloadItem> cancelDownload(String id) =>
      _downloadAction(id, 'cancel');

  Future<DownloadItem> _downloadAction(String id, String action) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/downloads/${Uri.encodeComponent(id)}/$action'),
    );
    _ensureOk(resp);
    return DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> deleteDownload(String id, {bool deleteFile = false}) async {
    final uri = Uri.parse(
      '$baseUrl/api/v1/downloads/${Uri.encodeComponent(id)}',
    ).replace(queryParameters: <String, String>{'deleteFile': '$deleteFile'});
    final resp = await _delete(uri);
    _ensureOk(resp);
  }

  Future<void> stopAll() async {
    final resp = await _post(Uri.parse('$baseUrl/api/v1/downloads/stop-all'));
    _ensureOk(resp);
  }

  Future<void> resumeAll() async {
    final resp = await _post(Uri.parse('$baseUrl/api/v1/downloads/resume-all'));
    _ensureOk(resp);
  }

  Future<List<QueueItem>> listQueues() async {
    final resp = await _get(Uri.parse('$baseUrl/api/v1/queues'));
    _ensureOk(resp);
    final list = jsonDecode(resp.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(QueueItem.fromJson)
        .toList(growable: false);
  }

  Future<QueueItem> createQueue(QueueItem q) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/queues'),
      jsonBody: true,
      body: jsonEncode(q.toJson()),
    );
    _ensureOk(resp);
    return QueueItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<QueueItem> updateQueue(QueueItem q) async {
    final resp = await _put(
      Uri.parse('$baseUrl/api/v1/queues/${Uri.encodeComponent(q.id)}'),
      jsonBody: true,
      body: jsonEncode(q.toJson()),
    );
    _ensureOk(resp);
    return QueueItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> deleteQueue(String id) async {
    final resp = await _delete(
      Uri.parse('$baseUrl/api/v1/queues/${Uri.encodeComponent(id)}'),
    );
    _ensureOk(resp);
  }

  Future<void> startQueue(String id) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/queues/${Uri.encodeComponent(id)}/start'),
    );
    _ensureOk(resp);
  }

  Future<void> stopQueue(String id) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/queues/${Uri.encodeComponent(id)}/stop'),
    );
    _ensureOk(resp);
  }

  Future<void> cancelFinishAction(String id) async {
    final resp = await _post(
      Uri.parse(
        '$baseUrl/api/v1/queues/${Uri.encodeComponent(id)}/cancel-finish-action',
      ),
    );
    _ensureOk(resp);
  }

  Future<AppSettings> getSettings() async {
    final resp = await _get(Uri.parse('$baseUrl/api/v1/settings'));
    _ensureOk(resp);
    return AppSettings.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<AppSettings> updateSettings(Map<String, dynamic> patch) async {
    final resp = await _put(
      Uri.parse('$baseUrl/api/v1/settings'),
      jsonBody: true,
      body: jsonEncode(patch),
    );
    _ensureOk(resp);
    return AppSettings.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<ToolStatus> getToolsStatus() async {
    final resp = await _get(Uri.parse('$baseUrl/api/v1/tools/status'));
    _ensureOk(resp);
    return ToolStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<ToolStatus> installTools({List<String>? tools}) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/tools/install'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        if (tools != null && tools.isNotEmpty) 'tools': tools,
      }),
    );
    _ensureOk(resp);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final statusMap = decoded['status'];
    if (statusMap is Map<String, dynamic>) {
      return ToolStatus.fromJson(statusMap);
    }
    return ToolStatus.fromJson(decoded);
  }

  Future<ToolStatus> cancelToolsInstall() async {
    final resp = await _post(Uri.parse('$baseUrl/api/v1/tools/install/cancel'));
    _ensureOk(resp);
    return ToolStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<ToolStatus> setToolPath({
    required String tool,
    required String path,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/tools/set-path'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'tool': tool,
        'path': path,
      }),
    );
    _ensureOk(resp);
    return ToolStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<({String output, ToolStatus status})> updateYtDlp() async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/tools/update'),
      timeout: analyzeVideoTimeout,
    );
    _ensureOk(resp);
    final decoded = jsonDecode(resp.body) as Map<String, dynamic>;
    final statusMap = decoded['status'];
    return (
      output: (decoded['output'] ?? '').toString(),
      status: statusMap is Map<String, dynamic>
          ? ToolStatus.fromJson(statusMap)
          : await getToolsStatus(),
    );
  }

  Future<ToolStatus> removeTools() async {
    final resp = await _delete(Uri.parse('$baseUrl/api/v1/tools'));
    _ensureOk(resp);
    return ToolStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<VideoDetectedEvent> getVideoDetected(String requestId) async {
    final resp = await _get(
      Uri.parse(
        '$baseUrl/api/v1/video/detected/${Uri.encodeComponent(requestId)}',
      ),
    );
    _ensureOk(resp);
    return VideoDetectedEvent.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<VideoAnalyzeResult> analyzeVideo(
    String pageUrl, {
    String? requestId,
    Map<String, String>? headers,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/video/analyze'),
      jsonBody: true,
      timeout: analyzeVideoTimeout,
      body: jsonEncode(<String, dynamic>{
        'pageUrl': pageUrl,
        if (requestId != null && requestId.isNotEmpty) 'requestId': requestId,
        if (headers != null && headers.isNotEmpty) 'headers': headers,
      }),
    );
    _ensureOk(resp);
    return VideoAnalyzeResult.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<DownloadItem> downloadVideo({
    required String pageUrl,
    required String formatId,
    String? requestId,
    String? savePath,
    String? title,
    bool showProgress = false,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/video/download'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'pageUrl': pageUrl,
        'formatId': formatId,
        if (requestId != null && requestId.isNotEmpty) 'requestId': requestId,
        if (savePath != null && savePath.isNotEmpty) 'savePath': savePath,
        if (title != null && title.isNotEmpty) 'title': title,
        if (showProgress) 'showProgress': true,
      }),
    );
    _ensureOk(resp);
    return DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<TorrentMetadata> addTorrent({
    String? magnet,
    String? torrentFileBase64,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/torrents'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        if (magnet != null && magnet.isNotEmpty) 'magnet': magnet,
        if (torrentFileBase64 != null && torrentFileBase64.isNotEmpty)
          'torrentFileBase64': torrentFileBase64,
      }),
    );
    _ensureOk(resp);
    return TorrentMetadata.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<DownloadItem> startTorrent(
    String id,
    List<int> fileIndexes, {
    String? savePath,
    bool showProgress = false,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/torrents/${Uri.encodeComponent(id)}/start'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'fileIndexes': fileIndexes,
        if (savePath != null && savePath.isNotEmpty) 'savePath': savePath,
        if (showProgress) 'showProgress': true,
      }),
    );
    _ensureOk(resp);
    return DownloadItem.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> sendUiCommand({
    required String target,
    required String cmd,
  }) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/ui/command'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{
        'target': target,
        'cmd': cmd,
      }),
    );
    _ensureOk(resp);
  }

  /// Registers download IDs currently visible in a progress window or selected
  /// in the UI so the daemon emits 500 ms updates for them and 2 s updates for
  /// all other downloads.
  Future<void> setWatchedDownloads(List<String> ids) async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/ui/watched'),
      jsonBody: true,
      body: jsonEncode(<String, dynamic>{'ids': ids}),
    );
    _ensureOk(resp);
  }

  Future<TorrentDetails> getTorrentDetails(String id) async {
    final resp = await _get(
      Uri.parse('$baseUrl/api/v1/torrents/${Uri.encodeComponent(id)}/details'),
    );
    _ensureOk(resp);
    return TorrentDetails.fromJson(
      jsonDecode(resp.body) as Map<String, dynamic>,
    );
  }

  Future<List<ExtensionPresence>> getExtensionStatus() async {
    final resp = await _get(Uri.parse('$baseUrl/api/v1/extension/status'));
    _ensureOk(resp);
    final list = jsonDecode(resp.body) as List<dynamic>;
    return list
        .whereType<Map<String, dynamic>>()
        .map(ExtensionPresence.fromJson)
        .toList(growable: false);
  }

  Future<HostStatus> getHostStatus() async {
    final resp = await _get(Uri.parse('$baseUrl/api/v1/extension/host-status'));
    _ensureOk(resp);
    return HostStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<HostStatus> repairHostRegistration() async {
    final resp = await _post(
      Uri.parse('$baseUrl/api/v1/extension/repair-host'),
    );
    _ensureOk(resp);
    return HostStatus.fromJson(jsonDecode(resp.body) as Map<String, dynamic>);
  }

  Future<void> shutdownDaemon() async {
    final resp = await _post(
      Uri.parse('$baseUrl/shutdown'),
      timeout: const Duration(milliseconds: 800),
    );
    _ensureOk(resp);
  }

  void close() => _http.close();

  void _ensureOk(http.Response resp) {
    if (resp.statusCode >= 200 && resp.statusCode < 300) return;
    var msg = 'HTTP ${resp.statusCode}';
    var code = '';
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is Map<String, dynamic>) {
        if (decoded['errorCode'] != null &&
            decoded['errorCode'].toString().isNotEmpty) {
          code = decoded['errorCode'].toString();
        }
        if (decoded['error'] != null) {
          if (code.isEmpty) {
            code = decoded['error'].toString();
          }
          msg = decoded['error'].toString();
        }
        if (decoded['message'] != null &&
            decoded['message'].toString().isNotEmpty) {
          msg = decoded['message'].toString();
        }
      }
    } catch (_) {}
    throw ApiException(resp.statusCode, msg, errorCode: code);
  }
}
