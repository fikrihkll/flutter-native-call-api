import 'dart:async';

import 'package:flutter/foundation.dart';

/// Simulates a signalling WebSocket connection for a single call.
///
/// No real socket is opened — connect/send/close are faked with delays, logs
/// and a periodic heartbeat so the spawn → connect → teardown pipeline can be
/// exercised end-to-end before real signalling exists.
class StubWebSocketClient {
  StubWebSocketClient({required this.callId, required this.url, this.authToken});

  final String callId;
  final String url;
  final String? authToken;

  Timer? _heartbeat;
  bool _open = false;

  bool get isOpen => _open;

  /// Mimics the connect handshake. Returns once the socket is "open".
  Future<void> connect() async {
    _log('connecting to $url${authToken != null ? ' (auth)' : ''}');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    _open = true;
    _log('open');
    _heartbeat = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_open) _log('ping → pong');
    });
  }

  void send(String payload) {
    if (!_open) {
      _log('send dropped (socket not open)');
      return;
    }
    _log('send: $payload');
  }

  Future<void> close() async {
    if (!_open && _heartbeat == null) return;
    _heartbeat?.cancel();
    _heartbeat = null;
    _open = false;
    _log('closed');
  }

  void _log(String msg) => debugPrint('[StubWebSocket $callId] $msg');
}
