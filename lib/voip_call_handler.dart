import 'package:flutter/foundation.dart';
import 'package:voip_call/pigeon/voip_api.g.dart';

/// Bridges generated Pigeon code to Flutter business logic.
/// Implements [VoipFlutterApi] to receive native → Flutter events.
/// Exposes [VoipHostApi] for Flutter → native commands.
class VoipCallHandler implements VoipFlutterApi {
  VoipCallHandler._();
  static final VoipCallHandler instance = VoipCallHandler._();

  final VoipHostApi _hostApi = VoipHostApi();

  final ValueNotifier<CallInfo?> incomingCall = ValueNotifier(null);
  final ValueNotifier<CallInfo?> outgoingCall = ValueNotifier(null);
  final ValueNotifier<String?> activeCallId = ValueNotifier(null);
  final ValueNotifier<String> callState = ValueNotifier('IDLE');

  /// Unix epoch (ms) when the call connected, pushed from native on the ACTIVE
  /// transition. The ongoing-call UI renders duration as now − this, so it matches
  /// the native notification chronometer and survives engine restarts. Null when
  /// not connected, or on iOS (which relies on CallKit's own timer).
  final ValueNotifier<int?> callConnectedAtMillis = ValueNotifier(null);
  final ValueNotifier<bool> isMuted = ValueNotifier(false);
  final ValueNotifier<String?> voipToken = ValueNotifier(null);

  /// Must be called in main() before runApp()
  void setup() {
    VoipFlutterApi.setUp(this);
  }

  // ── VoipFlutterApi: events pushed from native ─────────────────────────────

  @override
  void onIncomingCall(CallInfo call) {
    incomingCall.value = call;
    activeCallId.value = call.callId;
    callState.value = 'RINGING';
  }

  @override
  void onOutgoingCall(CallInfo call) {
    outgoingCall.value = call;
    activeCallId.value = call.callId;
    callState.value = 'DIALING';
  }

  @override
  void onCallAnswered(String callId) {
    callState.value = 'ACTIVE';
  }

  @override
  void onCallEnded(String callId) {
    incomingCall.value = null;
    outgoingCall.value = null;
    activeCallId.value = null;
    isMuted.value = false;
    callConnectedAtMillis.value = null;
    callState.value = 'IDLE';
  }

  @override
  void onCallStateChanged(String callId, String state, int? connectTimeMillis) {
    if (connectTimeMillis != null) {
      callConnectedAtMillis.value = connectTimeMillis;
    }
    callState.value = state;
    if (state == 'ENDED' || state == 'REJECTED') {
      incomingCall.value = null;
      outgoingCall.value = null;
      activeCallId.value = null;
      isMuted.value = false;
      callConnectedAtMillis.value = null;
    }
  }

  @override
  void onVoipTokenRefreshed(String token) {
    voipToken.value = token;
    // TODO: send this token to your backend so it can issue APNs VoIP pushes to iOS.
  }

  // ── Flutter → Native commands ─────────────────────────────────────────────

  Future<void> answerCall(String callId) => _hostApi.answerCall(callId);
  Future<void> rejectCall(String callId) => _hostApi.rejectCall(callId);
  Future<void> endCall(String callId) => _hostApi.endCall(callId);

  Future<void> makeCall(String callId, String calleeName, String calleeNumber) =>
      _hostApi.makeCall(callId, calleeName, calleeNumber);

  Future<void> toggleMute(String callId) async {
    final muted = !isMuted.value;
    await _hostApi.muteCall(callId, muted);
    isMuted.value = muted;
  }

  /// Whether the app can post full-screen intents (locked-screen incoming-call UI).
  /// False on Android 14+ until the user grants USE_FULL_SCREEN_INTENT; always true on iOS.
  Future<bool> canUseFullScreenIntent() => _hostApi.canUseFullScreenIntent();

  /// Opens the system settings screen where the user can grant the permission.
  Future<void> requestFullScreenIntentPermission() =>
      _hostApi.requestFullScreenIntentPermission();

  CallInfo? get currentCall => incomingCall.value ?? outgoingCall.value;
}
