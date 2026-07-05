import Flutter
import Foundation

/// Owns the per-call headless Flutter engines that run the WebSocket/media
/// (Dart) code. Spawned from a `FlutterEngineGroup` so each engine shares the
/// snapshot with the UI engine instead of cold-loading.
///
/// One engine per call: started when the call's audio session activates and
/// destroyed on cleanup. All access is on the main thread — `CXProviderDelegate`
/// callbacks already run on the main queue.
final class VoipEngineHost {
    static let shared = VoipEngineHost()
    private init() {}

    // TODO: replace with the real signalling endpoint once it exists.
    private let stubSocketURL = "wss://stub.invalid/voip"

    // Created on first use; works even when the app was launched in the
    // background by PushKit with no UI engine (project: nil finds the bundle).
    private lazy var group = FlutterEngineGroup(name: "voip", project: nil)
    private var engines: [String: FlutterEngine] = [:]
    private var mediaApis: [String: VoipMediaFlutterApi] = [:]

    /// Must be called on the main thread (CXProviderDelegate runs on main queue).
    func start(callId: String) {
        guard engines[callId] == nil else {
            print("[VoipEngineHost] start ignored — engine already running for \(callId)")
            return
        }
        print("[VoipEngineHost] start: spawning headless engine for \(callId)")

        let options = FlutterEngineGroupOptions()
        options.entrypoint = "voipMain"
        options.entrypointArgs = [callId]   // seeds main(List<String> args)
        let engine = group.makeEngine(with: options)
        engines[callId] = engine

        let messenger = engine.binaryMessenger
        // Receive status reports from Dart.
        VoipMediaHostApiSetup.setUp(binaryMessenger: messenger, api: MediaStatusHandler())

        // Send the connect command to Dart.
        let mediaApi = VoipMediaFlutterApi(binaryMessenger: messenger)
        mediaApis[callId] = mediaApi
        let session = CallSession(callId: callId, socketUrl: stubSocketURL, authToken: nil)
        mediaApi.connectMedia(session: session) { result in
            if case .failure(let error) = result {
                print("[VoipEngineHost] connectMedia failed for \(callId): \(error)")
            }
        }
    }

    /// Must be called on the main thread.
    func stop(callId: String) {
        guard let engine = engines.removeValue(forKey: callId) else { return }
        print("[VoipEngineHost] stop: tearing down engine for \(callId)")
        mediaApis.removeValue(forKey: callId)?.disconnectMedia(callId: callId) { _ in }
        engine.destroyContext()
    }
}

/// Logs media status reports pushed from the headless Dart engine.
private final class MediaStatusHandler: VoipMediaHostApi {
    func onMediaConnected(callId: String) throws {
        print("[VoipEngineHost] onMediaConnected: \(callId)")
        // For outgoing calls, report the real connect time so CallKit's call
        // timer starts at media connect rather than at dial.
        CallKitManager.shared.reportMediaConnected(callId: callId)
        // TODO: cancel the connection-timeout watchdog started when connectMedia
        //  was sent (see onMediaError), and record connect latency for telemetry.
    }

    func onMediaDisconnected(callId: String) throws {
        print("[VoipEngineHost] onMediaDisconnected: \(callId)")
        // TODO: media/socket closed cleanly (normally in response to our
        //  disconnectMedia during teardown). Usually nothing extra is needed
        //  since cleanupCall already drives the CallKit end; use this only if
        //  native state must be reconciled when Dart closes first.
    }

    func onMediaError(callId: String, message: String) throws {
        print("[VoipEngineHost] onMediaError: \(callId) — \(message)")
        // Media/socket failed to establish or dropped mid-call — end the call so
        // the user isn't stuck on a dead session. (Not exercised by the stub,
        // which always connects.)
        CallKitManager.shared.endCall(callId: callId)
        // TODO: optionally surface a "call failed" UI/notification, and record
        //  the failure (with `message`) for telemetry.
    }
}
