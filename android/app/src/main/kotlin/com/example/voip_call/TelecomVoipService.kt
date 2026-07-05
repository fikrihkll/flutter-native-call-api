package com.example.voip_call

import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Binder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.telecom.DisconnectCause
import android.util.Log
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.core.telecom.CallAttributesCompat
import androidx.core.telecom.CallControlResult
import androidx.core.telecom.CallControlScope
import androidx.core.telecom.CallEndpointCompat
import androidx.core.telecom.CallsManager
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import com.example.voip_call.model.CallData
import com.example.voip_call.model.CallState
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

class TelecomVoipService : LifecycleService() {

    companion object {
        const val ACTION_ANSWER_AND_SHOW_UI = "com.example.voip_call.ACTION_ANSWER_AND_SHOW_UI"
        const val ACTION_ANSWER_CALL = "com.example.voip_call.ACTION_ANSWER_CALL"
        const val ACTION_DECLINE_CALL = "com.example.voip_call.ACTION_DECLINE_CALL"
        const val ACTION_HANGUP_CALL = "com.example.voip_call.ACTION_HANGUP_CALL"
        const val ACTION_NEW_INCOMING_CALL = "com.example.voip_call.ACTION_NEW_INCOMING_CALL"
        const val ACTION_NEW_OUTGOING_CALL = "com.example.voip_call.ACTION_NEW_OUTGOING_CALL"
        const val EXTRA_CALL_ID = "call_id"
        const val EXTRA_CALLER_NAME = "caller_name"
        const val EXTRA_CALLER_NUMBER = "caller_number"
        private const val TAG = "TelecomVoipService"
    }

    inner class LocalBinder : Binder() {
        fun getService(): TelecomVoipService = this@TelecomVoipService
    }

    private val binder = LocalBinder()

    private val mainHandler = Handler(Looper.getMainLooper())

    private val callsManager by lazy { CallsManager(applicationContext) }

    private val _callDataList = MutableStateFlow<List<CallData>>(emptyList())
    val callDataUpdates: StateFlow<List<CallData>> = _callDataList

    private val callJobs = mutableMapOf<String, Job>()
    private val callScopes = mutableMapOf<String, CompletableDeferred<CallControlScope>>()

    override fun onCreate() {
        super.onCreate()
        callsManager.registerAppWithTelecom(CallsManager.CAPABILITY_BASELINE)
        CallNotificationManager.createChannels(this)
    }

    override fun onBind(intent: Intent): IBinder {
        super.onBind(intent)
        return binder
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        val callId = intent?.getStringExtra(EXTRA_CALL_ID)
        when (intent?.action) {
            ACTION_NEW_INCOMING_CALL -> {
                val callerName = intent.getStringExtra(EXTRA_CALLER_NAME) ?: "Unknown"
                val callerNumber = intent.getStringExtra(EXTRA_CALLER_NUMBER) ?: ""
                if (callId != null) {
                    addCall(callId, callerName, callerNumber, CallAttributesCompat.DIRECTION_INCOMING)
                }
            }
            ACTION_NEW_OUTGOING_CALL -> {
                val calleeName = intent.getStringExtra(EXTRA_CALLER_NAME) ?: "Unknown"
                val calleeNumber = intent.getStringExtra(EXTRA_CALLER_NUMBER) ?: ""
                if (callId != null) {
                    // addCall adds CallData synchronously before launching the coroutine
                    addCall(callId, calleeName, calleeNumber, CallAttributesCompat.DIRECTION_OUTGOING)
                    // Satisfy the 5-second startForeground() requirement immediately
                    val callData = _callDataList.value.find { it.callId == callId }
                    if (callData != null) promoteForeground(callData)
                }
            }
            ACTION_ANSWER_CALL -> {
                if (callId != null) {
                    // startForeground synchronously to satisfy the 5-second FGS requirement
                    val callData = _callDataList.value.find { it.callId == callId }
                    if (callData != null) {
                        promoteForeground(callData)
                    }
                    answerCallInternal(callId)
                }
            }
            ACTION_DECLINE_CALL -> callId?.let { disconnectCallInternal(it, DisconnectCause.REJECTED) }
            ACTION_HANGUP_CALL -> callId?.let { disconnectCallInternal(it, DisconnectCause.LOCAL) }
        }
        return START_NOT_STICKY
    }

    fun addCall(callId: String, callerName: String, callerNumber: String, direction: Int) {
        if (callJobs.containsKey(callId)) return  // guard against duplicate adds

        val attrs = CallAttributesCompat(
            displayName = callerName,
            address = android.net.Uri.fromParts("tel", callerNumber, null),
            direction = direction,
            callType = CallAttributesCompat.CALL_TYPE_AUDIO_CALL,
        )

        val scopeDeferred = CompletableDeferred<CallControlScope>()
        callScopes[callId] = scopeDeferred

        val initialState = if (direction == CallAttributesCompat.DIRECTION_INCOMING) {
            CallState.RINGING
        } else {
            CallState.DIALING
        }

        _callDataList.value += CallData(
                    callId = callId,
                    callerName = callerName,
                    callerNumber = callerNumber,
                    direction = direction,
                    notificationId = CallNotificationManager.CALL_NOTIFICATION_ID,
                    callState = initialState,
                )

        // Tell Flutter about the outgoing call immediately (before the Telecom round-trip)
        if (direction == CallAttributesCompat.DIRECTION_OUTGOING) {
            VoipCallManager.notifyOutgoingCall(callId, callerName, callerNumber)
        }

        val job = lifecycleScope.launch(CoroutineName("Call-$callId")) {
            // Use stable addCall (not addCallWithExtensions) — the extension API is
            // @ExperimentalAppActions and has binder stability issues in 1.0.0.
            callsManager.addCall(
                callAttributes = attrs,
                onAnswer = { _ ->
                    updateCallState(callId, CallState.ACTIVE)
                    VoipCallManager.notifyCallAnswered(callId)
                    VoipCallManager.notifyCallStateChanged(callId, "ACTIVE", connectTimeOf(callId))
                },
                onDisconnect = { cause ->
                    val stateStr = if (cause.code == DisconnectCause.REJECTED) "REJECTED" else "ENDED"
                    updateCallState(callId, CallState.DISCONNECTED)
                    VoipCallManager.notifyCallEnded(callId)
                    VoipCallManager.notifyCallStateChanged(callId, stateStr)
                    cleanupCall(callId)
                },
                onSetActive = {
                    updateCallState(callId, CallState.ACTIVE)
                },
                onSetInactive = {
                    updateCallState(callId, CallState.INACTIVE)
                    VoipCallManager.notifyCallStateChanged(callId, "HELD", connectTimeOf(callId))
                },
            ) {
                // this: CallControlScope — provided directly with stable addCall
                scopeDeferred.complete(this)

                if (direction == CallAttributesCompat.DIRECTION_OUTGOING) {
                    val callData = _callDataList.value.find { it.callId == callId }
                    if (callData != null) promoteForeground(callData)
                    // addCall's block is CallControlScope.() -> Unit (not suspend), so
                    // suspend functions like setActive() must be called inside launch {}
                    launch {
                        when (setActive()) {
                            is CallControlResult.Success -> {
                                updateCallState(callId, CallState.ACTIVE)
                                VoipCallManager.notifyCallStateChanged(callId, "ACTIVE", connectTimeOf(callId))
                            }
                            is CallControlResult.Error -> Log.e(TAG, "setActive failed for outgoing $callId")
                        }
                    }
                }

                launch {
                    currentCallEndpoint.collect { endpoint ->
                        _callDataList.value = _callDataList.value.map { data ->
                            if (data.callId == callId) data.copy(currentEndpoint = endpoint) else data
                        }
                    }
                }
            }
        }
        callJobs[callId] = job
    }

    private fun answerCallInternal(callId: String) {
        val scopeDeferred = callScopes[callId] ?: return
        lifecycleScope.launch {
            val scope = scopeDeferred.await()
            when (val result = scope.setActive()) {
                is CallControlResult.Success -> {
                    // updateCallState stamps the connect time and re-posts the ongoing
                    // notification anchored to it (the single ACTIVE-edge chokepoint).
                    updateCallState(callId, CallState.ACTIVE)
                    VoipCallManager.notifyCallAnswered(callId)
                    VoipCallManager.notifyCallStateChanged(callId, "ACTIVE", connectTimeOf(callId))
                }
                is CallControlResult.Error -> Log.e(TAG, "setActive failed for $callId: $result")
            }
        }
    }

    private fun disconnectCallInternal(callId: String, causeCode: Int) {
        val scopeDeferred = callScopes[callId] ?: run {
            Log.w(TAG, "disconnectCallInternal: no scope for $callId, forcing cleanup")
            cleanupCall(callId)
            return
        }
        lifecycleScope.launch {
            val scope = scopeDeferred.await()
            // 3-second timeout guards against scope.disconnect() hanging when the app
            // is backgrounded and the Telecom binder is slow to respond.
            val result = withTimeoutOrNull(3_000) { scope.disconnect(DisconnectCause(causeCode)) }
            when (result) {
                null -> Log.e(TAG, "disconnect timed out for $callId — forcing cleanup")
                is CallControlResult.Success -> Log.d(TAG, "disconnect succeeded for $callId")
                is CallControlResult.Error -> Log.e(TAG, "disconnect failed for $callId: $result")
            }
            // Always notify Flutter and clean up here — don't wait for onDisconnect.
            // When we initiate the disconnect, onDisconnect may fire late (or after the
            // service is already stopping). onDisconnect will still call cleanupCall(),
            // but both notifyCallEnded and cleanupCall are idempotent so double-calls are safe.
            val stateStr = if (causeCode == DisconnectCause.REJECTED) "REJECTED" else "ENDED"
            updateCallState(callId, CallState.DISCONNECTED)
            VoipCallManager.notifyCallEnded(callId)
            VoipCallManager.notifyCallStateChanged(callId, stateStr)
            cleanupCall(callId)
        }
    }

    private fun promoteForeground(callData: CallData) {
        val notification = CallNotificationManager.buildOngoingCallNotification(
            this,
            callId = callData.callId,
            callerName = callData.callerName,
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // PHONE_CALL is always safe — covered by MANAGE_OWN_CALLS (normal/install-time permission).
            // MICROPHONE requires RECORD_AUDIO to be runtime-granted AND the app in foreground state.
            // CONNECTED_DEVICE requires BLUETOOTH_CONNECT to be runtime-granted.
            // Only include each optional type when the corresponding permission is already granted.
            var fgsType = ServiceInfo.FOREGROUND_SERVICE_TYPE_PHONE_CALL
            if (ContextCompat.checkSelfPermission(this, android.Manifest.permission.RECORD_AUDIO)
                == PackageManager.PERMISSION_GRANTED
            ) {
                fgsType = fgsType or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
            }
            if (ContextCompat.checkSelfPermission(this, android.Manifest.permission.BLUETOOTH_CONNECT)
                == PackageManager.PERMISSION_GRANTED
            ) {
                fgsType = fgsType or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            }
            ServiceCompat.startForeground(this, callData.notificationId, notification, fgsType)
        } else {
            ServiceCompat.startForeground(this, callData.notificationId, notification, 0)
        }
    }

    private fun connectTimeOf(callId: String): Long? =
        _callDataList.value.find { it.callId == callId }?.connectTimeMillis

    private fun updateCallState(callId: String, state: CallState) {
        val previous = _callDataList.value.find { it.callId == callId }?.callState
        val isFirstConnect = state == CallState.ACTIVE && previous != CallState.ACTIVE
        _callDataList.value = _callDataList.value.map { data ->
            if (data.callId != callId) {
                data
            } else {
                // Stamp the connect time once, on the first transition into ACTIVE, so an
                // ACTIVE→HELD→ACTIVE toggle preserves the original connect time.
                val connectTime = data.connectTimeMillis
                    ?: if (isFirstConnect) System.currentTimeMillis() else null
                data.copy(callState = state, connectTimeMillis = connectTime)
            }
        }
        // Edge-trigger: spawn the headless media engine exactly once, on the
        // transition into ACTIVE. This single chokepoint covers all four ACTIVE
        // paths (onAnswer, answerCallInternal, outgoing setActive, onSetActive).
        // FlutterEngine creation must run on the main thread; these callbacks
        // arrive on coroutines.
        if (isFirstConnect) {
            mainHandler.post { VoipEngineHost.start(applicationContext, callId) }
            // Re-post the ongoing notification anchored to the connect time so its
            // chronometer counts from connect (covers incoming-answer, outgoing-connect
            // and onSetActive paths in one place).
            val callData = _callDataList.value.find { it.callId == callId }
            if (callData != null) {
                val notification = CallNotificationManager.buildOngoingCallNotification(
                    this,
                    callId = callData.callId,
                    callerName = callData.callerName,
                    connectTimeMillis = callData.connectTimeMillis,
                )
                CallNotificationManager.immediatelyPostNotification(
                    this,
                    CallNotificationManager.CALL_NOTIFICATION_ID,
                    notification,
                )
            }
        }
    }

    private fun cleanupCall(callId: String) {
        // Tear down the headless media engine for this call (main thread).
        mainHandler.post { VoipEngineHost.stop(callId) }
        callScopes.remove(callId)
        // Don't cancel the job — when called from onDisconnect (inside the job), cancelling
        // mid-execution can interrupt the cleanup sequence. The job finishes naturally after
        // addCall() returns, which happens immediately after onDisconnect completes.
        callJobs.remove(callId)
        _callDataList.value = _callDataList.value.filter { it.callId != callId }
        CallNotificationManager.cancelCallNotification(this)
        if (callJobs.isEmpty()) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }
    }

    // Called from Flutter (via Pigeon → CallRepository → here)
    fun answerFromFlutter(callId: String) {
        val callData = _callDataList.value.find { it.callId == callId }
        if (callData != null) promoteForeground(callData)
        answerCallInternal(callId)
    }

    fun rejectFromFlutter(callId: String) = disconnectCallInternal(callId, DisconnectCause.REJECTED)
    fun hangupFromFlutter(callId: String) = disconnectCallInternal(callId, DisconnectCause.LOCAL)
}
