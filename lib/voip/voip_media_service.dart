import 'package:flutter/foundation.dart';
import 'package:voip_call/pigeon/voip_api.g.dart';
import 'package:voip_call/voip/stub/stub_voip_session.dart';
import 'package:voip_call/voip/stub/stub_websocket_client.dart';

/// Per-call media/socket session: ties the stub WebSocket and stub VoIP media
/// session together.
class _Session {
  _Session({required this.socket, required this.voip});

  final StubWebSocketClient socket;
  final StubVoipSession voip;
}

/// Runs inside the headless Flutter engine spawned natively when a call
/// connects. Receives commands from native over [VoipMediaFlutterApi] and
/// reports status back over [VoipMediaHostApi].
///
/// This isolate is fully separate from the UI engine — it shares no state with
/// [VoipCallHandler] and owns its own Pigeon channels on its own messenger.
class VoipMediaService implements VoipMediaFlutterApi {
  VoipMediaService._();
  static final VoipMediaService instance = VoipMediaService._();

  final VoipMediaHostApi _hostApi = VoipMediaHostApi();
  final Map<String, _Session> _sessions = {};

  /// Registers the native → Dart channel handlers. Called once from voipMain().
  void start({required String initialCallId}) {
    VoipMediaFlutterApi.setUp(this);
    debugPrint('[VoipMediaService] started (callId=$initialCallId)');
  }

  // ── VoipMediaFlutterApi: commands pushed from native ──────────────────────

  @override
  Future<void> connectMedia(CallSession session) async {
    final callId = session.callId;
    if (_sessions.containsKey(callId)) {
      debugPrint('[VoipMediaService] connectMedia ignored — $callId already active');
      return;
    }
    final socket = StubWebSocketClient(
      callId: callId,
      url: session.socketUrl,
      authToken: session.authToken,
    );
    final voip = StubVoipSession(callId: callId);
    _sessions[callId] = _Session(socket: socket, voip: voip);

    try {
      await socket.connect();
      await voip.start();
      await _hostApi.onMediaConnected(callId);
    } catch (e) {
      _sessions.remove(callId);
      await _hostApi.onMediaError(callId, e.toString());
    }
  }

  @override
  Future<void> disconnectMedia(String callId) async {
    final session = _sessions.remove(callId);
    if (session == null) return;
    await session.voip.stop();
    await session.socket.close();
    await _hostApi.onMediaDisconnected(callId);
  }

  @override
  void setMuted(String callId, bool muted) {
    _sessions[callId]?.voip.setMuted(muted);
  }
}
