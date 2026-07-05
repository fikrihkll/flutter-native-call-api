package com.example.voip_call

import android.os.Handler
import android.os.Looper
import android.util.Log
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage

class FcmMessagingService : FirebaseMessagingService() {

    override fun onMessageReceived(remoteMessage: RemoteMessage) {
        super.onMessageReceived(remoteMessage)

        val data = remoteMessage.data
        Log.d("FcmMessagingService", "FCM data: $data")
        if (data["type"] != "voip_call") return

        val callId = data["call_id"] ?: return
        val callerName = data["caller_name"] ?: "Unknown"
        val callerNumber = data["caller_number"] ?: ""

        Log.d("FcmMessagingService", "Incoming call: callId=$callId")

        // 1. Bind to service (also ensures it stays alive via BIND_AUTO_CREATE)
        CallRepository.maybeConnect(applicationContext)

        // 2. Register the call with Telecom via Intent (avoids binder race condition on cold start)
        CallRepository.onIncomingCallDetected(applicationContext, callId, callerName, callerNumber)

        // 3. Tell Flutter about the incoming call (buffered if engine not ready).
        // Pigeon's VoipFlutterApi is @UiThread — dispatch to main thread since
        // onMessageReceived runs on Firebase's background thread.
        Handler(Looper.getMainLooper()).post {
            VoipCallManager.notifyIncomingCall(callId, callerName, callerNumber)
        }

        // 4. Post the ringing notification immediately — independent of Telecom/binder readiness
        val notification = CallNotificationManager.buildIncomingCallNotification(
            applicationContext,
            callId = callId,
            callerName = callerName,
            callerNumber = callerNumber,
        )
        CallNotificationManager.immediatelyPostNotification(
            applicationContext,
            CallNotificationManager.CALL_NOTIFICATION_ID,
            notification,
        )
    }

    override fun onNewToken(token: String) {
        super.onNewToken(token)
        Log.d("FcmMessagingService", "FCM token: $token")
    }
}
