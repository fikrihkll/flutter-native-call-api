import CallKit
import AVFoundation

final class CallKitManager: NSObject {
    static let shared = CallKitManager()

    private let provider: CXProvider
    private let callController = CXCallController()

    // Bidirectional callId ↔ UUID map. All accesses on main thread.
    private var callIdToUUID: [String: UUID] = [:]
    private var uuidToCallId: [UUID: String] = [:]

    // UUIDs for calls where Flutter called rejectCall() — so CXEndCallAction
    // sends "REJECTED" instead of "ENDED" to match Android's DisconnectCause.
    private var pendingRejectUUIDs: Set<UUID> = []

    // callId of the answered/dialing call, used to spawn the headless media
    // engine in didActivate (which doesn't carry a callId itself).
    private var activeMediaCallId: String?

    // callIds placed as outgoing — so onMediaConnected can report connectedAt
    // (which starts CallKit's call timer) only for outgoing calls.
    private var outgoingCallIds: Set<String> = []

    private override init() {
        let config = CXProviderConfiguration()
        config.supportsVideo = false
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.phoneNumber, .generic]
        provider = CXProvider(configuration: config)
        super.init()
        // nil queue routes all CXProviderDelegate callbacks to the main queue.
        provider.setDelegate(self, queue: nil)
    }

    // MARK: - Incoming call (called synchronously from PushKitManager)

    func reportNewIncomingCall(callId: String, callerName: String, callerNumber: String,
                               uuid: UUID, completion: @escaping (Error?) -> Void) {
        callIdToUUID[callId] = uuid
        uuidToCallId[uuid] = callId

        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .phoneNumber, value: callerNumber)
        update.localizedCallerName = callerName
        update.supportsHolding = false
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.hasVideo = false

        provider.reportNewIncomingCall(with: uuid, update: update) { [weak self] error in
            // Completion fires on a background queue; dispatch mutations to main.
            DispatchQueue.main.async {
                if error != nil {
                    self?.callIdToUUID.removeValue(forKey: callId)
                    self?.uuidToCallId.removeValue(forKey: uuid)
                }
                completion(error)
            }
        }
    }

    // MARK: - Outgoing call

    func startOutgoingCall(callId: String, calleeName: String, calleeNumber: String) {
        let uuid = UUID()
        callIdToUUID[callId] = uuid
        uuidToCallId[uuid] = callId
        outgoingCallIds.insert(callId)

        let handle = CXHandle(type: .phoneNumber, value: calleeNumber)
        let action = CXStartCallAction(call: uuid, handle: handle)
        action.isVideo = false
        action.contactIdentifier = calleeName
        callController.request(CXTransaction(action: action)) { error in
            if let error { print("[CallKitManager] startOutgoingCall error: \(error)") }
        }
    }

    // MARK: - Actions from Flutter UI

    func answerCall(callId: String) {
        guard let uuid = callIdToUUID[callId] else { return }
        callController.request(CXTransaction(action: CXAnswerCallAction(call: uuid))) { _ in }
    }

    func rejectCall(callId: String) {
        guard let uuid = callIdToUUID[callId] else { return }
        pendingRejectUUIDs.insert(uuid)
        callController.request(CXTransaction(action: CXEndCallAction(call: uuid))) { _ in }
    }

    func endCall(callId: String) {
        guard let uuid = callIdToUUID[callId] else { return }
        callController.request(CXTransaction(action: CXEndCallAction(call: uuid))) { _ in }
    }

    // Called from the headless media engine (via onMediaConnected) once the
    // socket/media is actually up. For outgoing calls this reports the real
    // connect time so CallKit's call timer starts at media connect rather than
    // at dial. No-op for incoming calls (CXAnswerCallAction already activated).
    func reportMediaConnected(callId: String) {
        guard outgoingCallIds.contains(callId), let uuid = callIdToUUID[callId] else { return }
        provider.reportOutgoingCall(with: uuid, connectedAt: Date())
    }

    // Called when the remote side disconnects (no CXCallController needed).
    func reportCallEndedRemotely(callId: String, reason: CXCallEndedReason = .remoteEnded) {
        guard let uuid = callIdToUUID[callId] else { return }
        provider.reportCall(with: uuid, endedAt: Date(), reason: reason)
        cleanupCall(uuid: uuid)
    }

    func setMuted(callId: String, muted: Bool) {
        guard let uuid = callIdToUUID[callId] else { return }
        callController.request(
            CXTransaction(action: CXSetMutedCallAction(call: uuid, muted: muted))) { _ in }
    }

    // MARK: - Private

    private func cleanupCall(uuid: UUID) {
        guard let callId = uuidToCallId[uuid] else { return }
        // Tear down the headless media engine for this call.
        VoipEngineHost.shared.stop(callId: callId)
        if activeMediaCallId == callId { activeMediaCallId = nil }
        outgoingCallIds.remove(callId)
        callIdToUUID.removeValue(forKey: callId)
        uuidToCallId.removeValue(forKey: uuid)
        pendingRejectUUIDs.remove(uuid)
        VoipCallManager.shared.clearActiveCall()
    }
}

// MARK: - CXProviderDelegate
// All methods fire on main queue (provider.setDelegate queue: nil).
extension CallKitManager: CXProviderDelegate {

    func providerDidReset(_ provider: CXProvider) {
        for (callId, _) in callIdToUUID {
            VoipCallManager.shared.notifyCallEnded(callId: callId)
            VoipCallManager.shared.notifyCallStateChanged(callId: callId, state: "ENDED")
        }
        callIdToUUID.removeAll()
        uuidToCallId.removeAll()
        pendingRejectUUIDs.removeAll()
    }

    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        guard let callId = uuidToCallId[action.callUUID] else { action.fail(); return }
        configureAudioSession()
        activeMediaCallId = callId
        VoipCallManager.shared.notifyCallAnswered(callId: callId)
        VoipCallManager.shared.notifyCallStateChanged(callId: callId, state: "ACTIVE")
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard let callId = uuidToCallId[action.callUUID] else { action.fail(); return }
        let stateStr = pendingRejectUUIDs.contains(action.callUUID) ? "REJECTED" : "ENDED"
        VoipCallManager.shared.notifyCallEnded(callId: callId)
        VoipCallManager.shared.notifyCallStateChanged(callId: callId, state: stateStr)
        cleanupCall(uuid: action.callUUID)
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        guard let callId = uuidToCallId[action.callUUID] else { action.fail(); return }
        configureAudioSession()
        activeMediaCallId = callId
        provider.reportOutgoingCall(with: action.callUUID, startedConnectingAt: nil)
        VoipCallManager.shared.notifyCallStateChanged(callId: callId, state: "DIALING")
        action.fulfill()
    }

    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        action.fulfill()
    }

    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        print("[CallKitManager] audio session activated")
        // Audio is live ⇒ call is connected. Spawn the headless media engine.
        if let callId = activeMediaCallId {
            VoipEngineHost.shared.start(callId: callId)
        }
    }

    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        print("[CallKitManager] audio session deactivated")
    }

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat,
                                 options: [.allowBluetooth, .allowBluetoothA2DP])
    }
}
