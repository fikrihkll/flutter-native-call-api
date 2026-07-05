import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/pigeon/voip_api.g.dart',
    dartOptions: DartOptions(),
    kotlinOut:
        'android/app/src/main/kotlin/com/example/voip_call/pigeon/VoipApi.kt',
    kotlinOptions: KotlinOptions(package: 'com.example.voip_call.pigeon'),
    swiftOut: 'ios/Runner/VoipApi.g.swift',
    swiftOptions: SwiftOptions(),
  ),
)
class CallInfo {
  CallInfo({
    required this.callId,
    required this.callerName,
    required this.callerNumber,
  });

  String callId;
  String callerName;
  String callerNumber;
}

/// Seed data passed to the headless media engine when a call connects.
class CallSession {
  CallSession({
    required this.callId,
    required this.socketUrl,
    this.authToken,
  });

  String callId;
  String socketUrl;
  String? authToken;
}

/// Flutter → Native: actions Flutter initiates
@HostApi()
abstract class VoipHostApi {
  void answerCall(String callId);
  void rejectCall(String callId);
  void endCall(String callId);
  void muteCall(String callId, bool muted);
  void makeCall(String callId, String calleeName, String calleeNumber);

  /// Whether the app currently holds the full-screen-intent permission.
  /// On Android 14+ this is not auto-granted to apps whose core purpose isn't
  /// calling/alarms; returns true on older Android and on iOS.
  bool canUseFullScreenIntent();

  /// Deep-links the user to the system settings screen where they can grant
  /// the full-screen-intent permission. No-op on iOS.
  void requestFullScreenIntentPermission();
}

/// Native → Flutter: events native pushes to Flutter
@FlutterApi()
abstract class VoipFlutterApi {
  void onIncomingCall(CallInfo call);
  void onCallAnswered(String callId);
  void onCallEnded(String callId);
  /// [connectTimeMillis] is the Unix epoch (ms) when the call connected, set on
  /// the transition to ACTIVE (and carried on HELD); null for non-connected states.
  /// The Flutter UI renders the call duration as now − connectTimeMillis so it stays
  /// in sync with the native notification chronometer and survives engine restarts.
  void onCallStateChanged(String callId, String state, int? connectTimeMillis);
  void onOutgoingCall(CallInfo call);
  void onVoipTokenRefreshed(String token);
}

// ── Headless media engine channel ───────────────────────────────────────────
// These are set up on the SECOND, headless Flutter engine's binary messenger
// (spawned natively when a call connects), never on the UI engine's. Channels
// are scoped per BinaryMessenger, so there is no collision with the APIs above.

/// Native (engine host) → headless Dart: media/socket commands
@FlutterApi()
abstract class VoipMediaFlutterApi {
  void connectMedia(CallSession session);
  void disconnectMedia(String callId);
  void setMuted(String callId, bool muted);
}

/// headless Dart → Native: media/socket status reports
@HostApi()
abstract class VoipMediaHostApi {
  void onMediaConnected(String callId);
  void onMediaDisconnected(String callId);
  void onMediaError(String callId, String message);
}
