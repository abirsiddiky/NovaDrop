/// Reconnecting WebSocket client for `/api/v1/events?token=...`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'models.dart';

/// Connection state of the WebSocket event stream.
enum EventsConnectionState { disconnected, connecting, connected }

const int _kBackgroundParseByteThreshold = 4096;
const int _kBackgroundParseRatePerSec = 20;

DaemonEvent? _parseFrame(String raw) {
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      return DaemonEvent.fromJson(decoded);
    }
  } catch (_) {}
  return null;
}

/// Streams live [DaemonEvent]s from `novadropd` with exponential backoff
/// reconnect up to 5 seconds. Frames larger than 4 KB or arriving faster than
/// 20 messages/second are parsed in a background isolate to keep the UI smooth.
class EventsService {
  EventsService({required this.port, required this.token});

  final int port;
  final String token;

  final _eventsController = StreamController<DaemonEvent>.broadcast();
  final _stateController = StreamController<EventsConnectionState>.broadcast();

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  bool _disposed = false;
  int _backoffMs = 500;
  EventsConnectionState _state = EventsConnectionState.disconnected;

  DateTime _rateWindowStart = DateTime.now();
  int _rateWindowCount = 0;

  Stream<DaemonEvent> get events => _eventsController.stream;
  Stream<EventsConnectionState> get connectionState => _stateController.stream;
  EventsConnectionState get currentState => _state;

  /// Begins connecting to `/api/v1/events` and auto-reconnecting on drop.
  void connect() {
    if (_disposed) return;
    _setState(EventsConnectionState.connecting);

    final uri = Uri.parse(
      'ws://127.0.0.1:$port/api/v1/events?token=${Uri.encodeQueryComponent(token)}',
    );

    try {
      final WebSocketChannel ch = kIsWeb
          ? WebSocketChannel.connect(uri)
          : IOWebSocketChannel.connect(
              uri,
              pingInterval: const Duration(seconds: 20),
            );
      _channel = ch;
      _backoffMs = 500;

      unawaited(
        ch.ready.then((_) {
          if (!_disposed && identical(_channel, ch)) {
            _setState(EventsConnectionState.connected);
          }
        }).catchError((_) {
          if (!_disposed && identical(_channel, ch)) {
            _scheduleReconnect();
          }
        }),
      );

      _sub = ch.stream.listen(
        (dynamic message) {
          if (message is! String) return;
          if (_state != EventsConnectionState.connected) {
            _setState(EventsConnectionState.connected);
          }
          _ingestRawMessage(message);
        },
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _ingestRawMessage(String message) {
    if (_disposed || _eventsController.isClosed) return;
    final now = DateTime.now();
    if (now.difference(_rateWindowStart) >= const Duration(seconds: 1)) {
      _rateWindowStart = now;
      _rateWindowCount = 0;
    }
    _rateWindowCount++;

    final shouldOffload = message.length > _kBackgroundParseByteThreshold ||
        _rateWindowCount > _kBackgroundParseRatePerSec;

    if (shouldOffload) {
      unawaited(_parseOffMainIsolate(message));
      return;
    }

    final ev = _parseFrame(message);
    if (ev != null && !_disposed && !_eventsController.isClosed) {
      _eventsController.add(ev);
    }
  }

  Future<void> _parseOffMainIsolate(String message) async {
    try {
      final ev = await Isolate.run(() => _parseFrame(message));
      if (ev != null && !_disposed && !_eventsController.isClosed) {
        _eventsController.add(ev);
      }
    } catch (_) {
      // Fallback inline if isolate spawn fails in restricted environments.
      final ev = _parseFrame(message);
      if (ev != null && !_disposed && !_eventsController.isClosed) {
        _eventsController.add(ev);
      }
    }
  }

  void _scheduleReconnect() {
    if (_disposed) return;
    _sub?.cancel();
    _sub = null;
    _channel = null;
    _setState(EventsConnectionState.disconnected);

    final delay = Duration(milliseconds: _backoffMs);
    _backoffMs = (_backoffMs * 2).clamp(500, 5000);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  void _setState(EventsConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    await _channel?.sink.close();
    await _eventsController.close();
    await _stateController.close();
  }
}
