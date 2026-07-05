package com.example.voip_call

import android.util.Log
import com.example.voip_call.pigeon.CallInfo
import com.example.voip_call.pigeon.VoipFlutterApi

object VoipCallManager {

    // Set from MainActivity once FlutterEngine is attached
    var flutterApi: VoipFlutterApi? = null

    // Buffered when Flutter engine is not yet ready (app was killed)
    var pendingIncomingCall: CallInfo? = null

    fun notifyIncomingCall(callId: String, callerName: String, callerNumber: String) {
        val info = CallInfo(callId = callId, callerName = callerName, callerNumber = callerNumber)
        if (flutterApi != null) {
            Log.d("VoipCallManager", "notifyIncomingCall: firing immediately for $callId")
            flutterApi?.onIncomingCall(info) {}
        } else {
            Log.d("VoipCallManager", "notifyIncomingCall: buffering $callId")
            pendingIncomingCall = info
        }
    }

    fun flushPendingIncomingCall() {
        val pending = pendingIncomingCall ?: return
        pendingIncomingCall = null
        Log.d("VoipCallManager", "flushPendingIncomingCall: flushing ${pending.callId}")
        flutterApi?.onIncomingCall(pending) {}
    }

    fun notifyOutgoingCall(callId: String, calleeName: String, calleeNumber: String) {
        flutterApi?.onOutgoingCall(
            CallInfo(callId = callId, callerName = calleeName, callerNumber = calleeNumber),
        ) {}
    }

    fun notifyCallAnswered(callId: String) {
        flutterApi?.onCallAnswered(callId) {}
    }

    fun notifyCallEnded(callId: String) {
        flutterApi?.onCallEnded(callId) {}
    }

    fun notifyCallStateChanged(callId: String, state: String, connectTimeMillis: Long? = null) {
        flutterApi?.onCallStateChanged(callId, state, connectTimeMillis) {}
    }
}
