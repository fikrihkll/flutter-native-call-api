import Foundation

final class VoipCallManager {
    static let shared = VoipCallManager()
    private init() {}

    // Set from AppDelegate once the Flutter engine's binary messenger is ready.
    // Only access from main thread.
    var flutterApi: VoipFlutterApi?

    // Buffered when PushKit fires before Dart registers message handlers (cold start).
    // Always buffer on notifyIncomingCall(); flush in applicationDidBecomeActive.
    private(set) var pendingIncomingCall: CallInfo?

    // Active call state for syncCallStateToFlutter() after engine restart.
    private(set) var activeCallInfo: CallInfo?
    private(set) var activeCallState: String = "IDLE"
    private(set) var activeCallDirection: String = "INCOMING"

    // MARK: - Notify methods (all must be called on main thread)

    // Always buffers — never fires directly — because PushKit can fire before
    // Dart's VoipFlutterApi.setUp(this) registers the channel handler.
    func notifyIncomingCall(callId: String, callerName: String, callerNumber: String) {
        let info = CallInfo(callId: callId, callerName: callerName, callerNumber: callerNumber)
        activeCallInfo = info
        activeCallState = "RINGING"
        activeCallDirection = "INCOMING"
        pendingIncomingCall = info
    }

    // Called from applicationDidBecomeActive after wireFlutterApi() — Dart is ready.
    func flushPendingIncomingCall() {
        guard let pending = pendingIncomingCall, let api = flutterApi else { return }
        pendingIncomingCall = nil
        api.onIncomingCall(call: pending, completion: { _ in })
    }

    func notifyOutgoingCall(callId: String, calleeName: String, calleeNumber: String) {
        let info = CallInfo(callId: callId, callerName: calleeName, callerNumber: calleeNumber)
        activeCallInfo = info
        activeCallState = "DIALING"
        activeCallDirection = "OUTGOING"
        flutterApi?.onOutgoingCall(call: info, completion: { _ in })
    }

    func notifyCallAnswered(callId: String) {
        activeCallState = "ACTIVE"
        // flutterApi may be nil if user answered from CallKit UI before app foregrounded;
        // syncCallStateToFlutter() re-delivers ACTIVE state when app becomes active.
        flutterApi?.onCallAnswered(callId: callId, completion: { _ in })
    }

    func notifyCallEnded(callId: String) {
        flutterApi?.onCallEnded(callId: callId, completion: { _ in })
    }

    func notifyCallStateChanged(callId: String, state: String) {
        activeCallState = state
        if state == "ENDED" || state == "REJECTED" { clearActiveCall() }
        // connectTimeMillis is Android-only (drives the notification-anchored timer);
        // iOS uses CallKit's own call timer, so pass nil.
        flutterApi?.onCallStateChanged(callId: callId, state: state, connectTimeMillis: nil, completion: { _ in })
    }

    func notifyVoipTokenRefreshed(token: String) {
        flutterApi?.onVoipTokenRefreshed(token: token, completion: { _ in })
    }

    // Re-delivers the current call state to Flutter after an engine restart.
    // Mirrors Android's CallRepository.syncCallStateToFlutter().
    func syncCallStateToFlutter() {
        guard let info = activeCallInfo, let api = flutterApi else { return }
        switch activeCallState {
        case "RINGING":
            // Handled entirely by flushPendingIncomingCall() — no-op here.
            break
        case "DIALING":
            api.onOutgoingCall(call: info, completion: { _ in })
        case "ACTIVE":
            // Re-deliver the initial call event so Flutter has the caller info,
            // then advance state to ACTIVE. If flushPendingIncomingCall() already
            // fired onIncomingCall, this second fire is harmless (same data).
            if activeCallDirection == "INCOMING" {
                api.onIncomingCall(call: info, completion: { _ in })
            } else {
                api.onOutgoingCall(call: info, completion: { _ in })
            }
            api.onCallStateChanged(callId: info.callId, state: "ACTIVE", connectTimeMillis: nil, completion: { _ in })
        case "HELD":
            if activeCallDirection == "INCOMING" {
                api.onIncomingCall(call: info, completion: { _ in })
            } else {
                api.onOutgoingCall(call: info, completion: { _ in })
            }
            api.onCallStateChanged(callId: info.callId, state: "HELD", connectTimeMillis: nil, completion: { _ in })
        default:
            break
        }
    }

    func clearActiveCall() {
        activeCallInfo = nil
        activeCallState = "IDLE"
        activeCallDirection = "INCOMING"
        pendingIncomingCall = nil
    }
}
