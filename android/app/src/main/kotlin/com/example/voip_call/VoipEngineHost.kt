package com.example.voip_call

import android.content.Context
import android.util.Log
import androidx.annotation.MainThread
import com.example.voip_call.pigeon.CallSession
import com.example.voip_call.pigeon.VoipMediaFlutterApi
import com.example.voip_call.pigeon.VoipMediaHostApi
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineGroup
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Owns the per-call headless Flutter engines that run the WebSocket/media (Dart)
 * code. Spawned from a [FlutterEngineGroup] so each engine shares the snapshot
 * with the UI engine (~tens-of-ms startup, ~180 KB + Dart heap each) instead of
 * cold-loading.
 *
 * One engine per call: started on the transition to ACTIVE and destroyed on
 * cleanup. All methods must run on the main thread — FlutterEngine creation and
 * destruction are not thread-safe.
 */
object VoipEngineHost {

    private const val TAG = "VoipEngineHost"

    // TODO: replace with the real signalling endpoint once it exists.
    private const val STUB_SOCKET_URL = "wss://stub.invalid/voip"

    private var group: FlutterEngineGroup? = null
    private val engines = mutableMapOf<String, FlutterEngine>()
    private val mediaApis = mutableMapOf<String, VoipMediaFlutterApi>()

    @MainThread
    fun start(context: Context, callId: String) {
        if (engines.containsKey(callId)) {
            Log.d(TAG, "start ignored — engine already running for $callId")
            return
        }
        Log.d(TAG, "start: spawning headless engine for $callId")
        val appContext = context.applicationContext
        val grp = group ?: FlutterEngineGroup(appContext).also { group = it }

        val entrypoint = DartExecutor.DartEntrypoint(
            FlutterInjector.instance().flutterLoader().findAppBundlePath(),
            "voipMain",
        )
        // dartEntrypointArgs seeds main(List<String> args) with the callId.
        val options = FlutterEngineGroup.Options(appContext)
            .setDartEntrypoint(entrypoint)
            .setDartEntrypointArgs(listOf(callId))
        val engine = grp.createAndRunEngine(options)
        engines[callId] = engine

        val messenger = engine.dartExecutor.binaryMessenger
        // Receive status reports from Dart.
        VoipMediaHostApi.setUp(
            messenger,
            object : VoipMediaHostApi {
                override fun onMediaConnected(callId: String) {
                    Log.d(TAG, "onMediaConnected: $callId")
                    // TODO: media/socket is up — react on the native side:
                    //  - Cancel the connection-timeout watchdog started when
                    //    connectMedia was sent (see onMediaError for the failure path).
                    //  - Record connect latency / success for telemetry.
                    // Note: no notification change needed — the ongoing-call
                    // notification is already posted at answer/promoteForeground.
                }

                override fun onMediaDisconnected(callId: String) {
                    Log.d(TAG, "onMediaDisconnected: $callId")
                    // TODO: media/socket closed cleanly (normally in response to our
                    //  disconnectMedia during teardown). Usually nothing extra is needed
                    //  here since cleanupCall already drives the Telecom disconnect; use
                    //  this only if native state must be reconciled when Dart closes first.
                }

                override fun onMediaError(callId: String, message: String) {
                    Log.e(TAG, "onMediaError: $callId — $message")
                    // Media/socket failed to establish or dropped mid-call — end the
                    // call so the user isn't stuck on a dead session. (Not exercised
                    // by the stub, which always connects.)
                    CallRepository.hangupCall(callId)
                    // TODO: optionally surface a "call failed" UI/notification, and
                    //  record the failure (with `message`) for telemetry.
                }
            },
        )

        // Send the connect command to Dart.
        val mediaApi = VoipMediaFlutterApi(messenger)
        mediaApis[callId] = mediaApi
        mediaApi.connectMedia(CallSession(callId, STUB_SOCKET_URL, null)) { result ->
            result.exceptionOrNull()?.let { Log.e(TAG, "connectMedia failed for $callId", it) }
        }
    }

    @MainThread
    fun stop(callId: String) {
        val engine = engines.remove(callId) ?: return
        Log.d(TAG, "stop: tearing down engine for $callId")
        mediaApis.remove(callId)?.disconnectMedia(callId) {}
        engine.destroy()
        if (engines.isEmpty()) group = null
    }
}
