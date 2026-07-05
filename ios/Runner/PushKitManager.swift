import PushKit

final class PushKitManager: NSObject, PKPushRegistryDelegate {
    static let shared = PushKitManager()
    private var registry: PKPushRegistry?
    private override init() {}

    func register() {
        // .main queue ensures all delegate callbacks run on main thread,
        // matching CXProvider's delegate queue and VoipCallManager's threading contract.
        let reg = PKPushRegistry(queue: .main)
        reg.delegate = self
        reg.desiredPushTypes = [.voIP]
        registry = reg
    }

    // MARK: - PKPushRegistryDelegate

    func pushRegistry(_ registry: PKPushRegistry,
                      didUpdate pushCredentials: PKPushCredentials,
                      for type: PKPushType) {
        guard type == .voIP else { return }
        let token = pushCredentials.token
            .map { String(format: "%02x", $0) }.joined()
        print("[PushKitManager] VoIP token: \(token)")
        VoipCallManager.shared.notifyVoipTokenRefreshed(token: token)
    }

    func pushRegistry(_ registry: PKPushRegistry,
                      didReceiveIncomingPushWith payload: PKPushPayload,
                      for type: PKPushType,
                      completion: @escaping () -> Void) {
        guard type == .voIP else { completion(); return }

        let data = payload.dictionaryPayload
        let callId     = data["call_id"]       as? String ?? UUID().uuidString
        let callerName = data["caller_name"]   as? String ?? "Unknown"
        let callerNum  = data["caller_number"] as? String ?? ""
        let uuid = UUID()

        // Step 1: Report to CallKit SYNCHRONOUSLY.
        // Apple kills the process if CXProvider.reportNewIncomingCall is not called
        // within this delegate method. Do NOT dispatch it to another queue.
        CallKitManager.shared.reportNewIncomingCall(
            callId: callId,
            callerName: callerName,
            callerNumber: callerNum,
            uuid: uuid,
            completion: { _ in completion() }
        )

        // Step 2: Buffer for Flutter.
        // Always buffered; flushed in applicationDidBecomeActive once
        // Dart's VoipFlutterApi.setUp(this) has registered channel handlers.
        VoipCallManager.shared.notifyIncomingCall(
            callId: callId,
            callerName: callerName,
            callerNumber: callerNum
        )
    }

    func pushRegistry(_ registry: PKPushRegistry,
                      didInvalidatePushTokenFor type: PKPushType) {
        print("[PushKitManager] VoIP token invalidated for type: \(type.rawValue)")
    }
}
