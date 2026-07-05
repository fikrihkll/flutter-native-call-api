import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {

    private var hasWiredFlutterApi = false

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        GeneratedPluginRegistrant.register(with: self)
        // Register PushKit early — wakes the app on VoIP push even when killed.
        PushKitManager.shared.register()
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }

    // Mirrors Android's MainActivity.onResume(): wire Pigeon on first foreground,
    // flush the buffered incoming call, then re-sync any in-progress call state.
    // By this point Dart's main() has run and VoipFlutterApi.setUp(this) has been
    // called, so BasicMessageChannel handlers are registered and safe to use.
    override func applicationDidBecomeActive(_ application: UIApplication) {
        super.applicationDidBecomeActive(application)
        if !hasWiredFlutterApi,
           let controller = window?.rootViewController as? FlutterViewController {
            hasWiredFlutterApi = true
            let messenger = controller.binaryMessenger
            VoipHostApiSetup.setUp(binaryMessenger: messenger, api: self)
            VoipCallManager.shared.flutterApi = VoipFlutterApi(binaryMessenger: messenger)
        }
        VoipCallManager.shared.flushPendingIncomingCall()
        VoipCallManager.shared.syncCallStateToFlutter()
    }
}

// MARK: - VoipHostApi (Flutter → Native commands)
// Mirrors Android MainActivity's anonymous VoipHostApi object.
extension AppDelegate: VoipHostApi {

    func answerCall(callId: String) throws {
        CallKitManager.shared.answerCall(callId: callId)
    }

    func rejectCall(callId: String) throws {
        CallKitManager.shared.rejectCall(callId: callId)
    }

    func endCall(callId: String) throws {
        CallKitManager.shared.endCall(callId: callId)
    }

    func muteCall(callId: String, muted: Bool) throws {
        CallKitManager.shared.setMuted(callId: callId, muted: muted)
    }

    func makeCall(callId: String, calleeName: String, calleeNumber: String) throws {
        // Notify Flutter first so go_router navigates to OngoingCallScreen immediately.
        VoipCallManager.shared.notifyOutgoingCall(
            callId: callId, calleeName: calleeName, calleeNumber: calleeNumber)
        // Then ask CallKit to place the outgoing call (CXStartCallAction).
        CallKitManager.shared.startOutgoingCall(
            callId: callId, calleeName: calleeName, calleeNumber: calleeNumber)
    }

    // Full-screen-intent permission is an Android 14+ concept; iOS uses CallKit for the
    // incoming-call UI, so these are inert here (the Home banner never shows on iOS).
    func canUseFullScreenIntent() throws -> Bool {
        return true
    }

    func requestFullScreenIntentPermission() throws {
        // No-op on iOS.
    }
}
