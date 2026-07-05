package com.example.voip_call

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.telecom.CallAttributesCompat
import com.example.voip_call.model.CallState

object CallRepository {

    private const val TAG = "CallRepository"

    private var service: TelecomVoipService? = null
    private var isBound = false

    // Actions queued before the binder connects (§3.4 fix)
    private val pendingActions = mutableListOf<(TelecomVoipService) -> Unit>()

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            service = (binder as TelecomVoipService.LocalBinder).getService()
            isBound = true
            Log.d(TAG, "Service connected — flushing ${pendingActions.size} pending action(s)")
            pendingActions.forEach { it(service!!) }
            pendingActions.clear()
            // Re-sync call state to Flutter in case the engine restarted while a call was active
            syncCallStateToFlutter()
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            service = null
            isBound = false
            Log.d(TAG, "Service disconnected")
        }
    }

    fun maybeConnect(context: Context) {
        if (isBound) return
        val intent = Intent(context.applicationContext, TelecomVoipService::class.java)
        context.applicationContext.bindService(intent, connection, Context.BIND_AUTO_CREATE)
        Log.d(TAG, "bindService called")
    }

    fun maybeDisconnect(context: Context) {
        if (!isBound) return
        if (service?.callDataUpdates?.value?.isEmpty() == true) {
            context.applicationContext.unbindService(connection)
            isBound = false
        }
    }

    /**
     * Used by FCM for incoming calls. Uses startService (not startForegroundService) so the
     * service is not required to call startForeground() during RINGING — only on ANSWER (§2.4,
     * pitfall #4 in the guide). BIND_AUTO_CREATE from maybeConnect() keeps the process alive.
     */
    fun onIncomingCallDetected(context: Context, callId: String, callerName: String, callerNumber: String) {
        val intent = Intent(context.applicationContext, TelecomVoipService::class.java).apply {
            action = TelecomVoipService.ACTION_NEW_INCOMING_CALL
            putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
            putExtra(TelecomVoipService.EXTRA_CALLER_NAME, callerName)
            putExtra(TelecomVoipService.EXTRA_CALLER_NUMBER, callerNumber)
        }
        // Use startService — the BIND_AUTO_CREATE binding (from maybeConnect) keeps the process
        // alive without triggering the 5-second startForeground() requirement.
        context.applicationContext.startService(intent)
    }

    /** Used by Flutter UI for outgoing calls. Falls back to startService if binder not ready. */
    fun onOutgoingCallRequested(context: Context, callId: String, calleeName: String, calleeNumber: String) {
        val action = {
            svc: TelecomVoipService -> svc.addCall(callId, calleeName, calleeNumber, androidx.core.telecom.CallAttributesCompat.DIRECTION_OUTGOING)
        }
        if (isBound && service != null) {
            action(service!!)
        } else {
            pendingActions.add(action)
            // Also send via intent as a reliable fallback
            val intent = Intent(context.applicationContext, TelecomVoipService::class.java).apply {
                this.action = TelecomVoipService.ACTION_NEW_OUTGOING_CALL
                putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
                putExtra(TelecomVoipService.EXTRA_CALLER_NAME, calleeName)
                putExtra(TelecomVoipService.EXTRA_CALLER_NUMBER, calleeNumber)
            }
            ContextCompat.startForegroundService(context.applicationContext, intent)
        }
    }

    fun answerCall(callId: String) {
        service?.answerFromFlutter(callId) ?: Log.w(TAG, "answerCall: service not bound for $callId")
    }

    fun rejectCall(callId: String) {
        service?.rejectFromFlutter(callId) ?: Log.w(TAG, "rejectCall: service not bound for $callId")
    }

    fun hangupCall(callId: String) {
        service?.hangupFromFlutter(callId) ?: Log.w(TAG, "hangupCall: service not bound for $callId")
    }

    /**
     * Pushes the current native call state to Flutter. Called on service connect and on resume
     * so the Flutter router always reflects reality after the engine restarts or the app returns
     * from background with a stale (or reset) VoipCallHandler state.
     */
    fun syncCallStateToFlutter() {
        val svc = service ?: return
        val call = svc.callDataUpdates.value.firstOrNull() ?: return
        when (call.callState) {
            CallState.RINGING -> {
                VoipCallManager.notifyIncomingCall(call.callId, call.callerName, call.callerNumber)
            }
            CallState.DIALING -> {
                VoipCallManager.notifyOutgoingCall(call.callId, call.callerName, call.callerNumber)
            }
            CallState.ACTIVE, CallState.INACTIVE -> {
                // Re-deliver caller info so OngoingCallScreen has callerName/number, then
                // correct the state. Two messages are needed because no single Pigeon call
                // carries both call identity and an already-answered state.
                if (call.direction == CallAttributesCompat.DIRECTION_INCOMING) {
                    VoipCallManager.notifyIncomingCall(call.callId, call.callerName, call.callerNumber)
                } else {
                    VoipCallManager.notifyOutgoingCall(call.callId, call.callerName, call.callerNumber)
                }
                val stateStr = if (call.callState == CallState.ACTIVE) "ACTIVE" else "HELD"
                // Carry the stored connect time so a restarted UI engine anchors its
                // duration to the real connect moment, not the resync moment.
                VoipCallManager.notifyCallStateChanged(call.callId, stateStr, call.connectTimeMillis)
            }
            else -> Unit // DISCONNECTED / UNKNOWN — nothing to sync
        }
    }
}
