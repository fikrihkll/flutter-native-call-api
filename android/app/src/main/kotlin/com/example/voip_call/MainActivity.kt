package com.example.voip_call

import android.content.Intent
import android.os.Bundle
import androidx.core.content.ContextCompat
import com.example.voip_call.pigeon.VoipFlutterApi
import com.example.voip_call.pigeon.VoipHostApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState) // configureFlutterEngine() runs inside super.onCreate()
        intent?.let { processIntent(it) }  // handle cold-start Answer button tap
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        VoipCallManager.flutterApi = VoipFlutterApi(flutterEngine.dartExecutor.binaryMessenger)

        // Deliver any call buffered before the engine was ready (killed-state cold start)
        VoipCallManager.flushPendingIncomingCall()

        // Bind to service so UI can observe state and send actions
        CallRepository.maybeConnect(applicationContext)

        VoipHostApi.setUp(
            flutterEngine.dartExecutor.binaryMessenger,
            object : VoipHostApi {
                override fun answerCall(callId: String) {
                    CallRepository.answerCall(callId)
                }

                override fun rejectCall(callId: String) {
                    CallRepository.rejectCall(callId)
                }

                override fun endCall(callId: String) {
                    CallRepository.hangupCall(callId)
                }

                override fun muteCall(callId: String, muted: Boolean) {
                    val am = getSystemService(AUDIO_SERVICE) as android.media.AudioManager
                    am.isMicrophoneMute = muted
                }

                override fun makeCall(callId: String, calleeName: String, calleeNumber: String) {
                    CallRepository.onOutgoingCallRequested(applicationContext, callId, calleeName, calleeNumber)
                }

                override fun canUseFullScreenIntent(): Boolean {
                    return FullScreenIntentPermission.isGranted(applicationContext)
                }

                override fun requestFullScreenIntentPermission() {
                    FullScreenIntentPermission.openSettings(this@MainActivity)
                }
            },
        )
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        processIntent(intent)
    }

    override fun onResume() {
        super.onResume()
        // Re-flush in case the engine was attached after an incoming call buffered
        VoipCallManager.flushPendingIncomingCall()
        // Re-sync the native call state to Flutter so the router navigates correctly
        // after the app returns from background or the Flutter state was cleared
        CallRepository.syncCallStateToFlutter()
    }

    private fun processIntent(intent: Intent) {
        if (intent.action == TelecomVoipService.ACTION_ANSWER_AND_SHOW_UI) {
            val callId = intent.getStringExtra(TelecomVoipService.EXTRA_CALL_ID) ?: return
            val callerName = intent.getStringExtra(TelecomVoipService.EXTRA_CALLER_NAME) ?: ""
            val callerNumber = intent.getStringExtra(TelecomVoipService.EXTRA_CALLER_NUMBER) ?: ""
            // Drive answer through TelecomVoipService via startForegroundService so it can
            // call startForeground() within the required 5-second window (§3.5 in the guide).
            val serviceIntent = Intent(this, TelecomVoipService::class.java).apply {
                action = TelecomVoipService.ACTION_ANSWER_CALL
                putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
                putExtra(TelecomVoipService.EXTRA_CALLER_NAME, callerName)
                putExtra(TelecomVoipService.EXTRA_CALLER_NUMBER, callerNumber)
            }
            ContextCompat.startForegroundService(this, serviceIntent)
        }
    }
}
