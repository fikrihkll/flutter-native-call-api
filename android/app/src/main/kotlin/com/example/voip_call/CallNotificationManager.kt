package com.example.voip_call

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.RingtoneManager
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person

object CallNotificationManager {

    const val INCOMING_CALL_CHANNEL_ID = "incoming_calls"
    const val ONGOING_CALL_CHANNEL_ID = "ongoing_calls"
    const val CALL_NOTIFICATION_ID = 1001

    fun createChannels(context: Context) {
        val nm = NotificationManagerCompat.from(context)

        val incomingChannel = NotificationChannelCompat.Builder(
            INCOMING_CALL_CHANNEL_ID,
            NotificationManagerCompat.IMPORTANCE_HIGH,
        )
            .setName("Incoming calls")
            .setSound(
                RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
                    .setLegacyStreamType(AudioManager.STREAM_RING)
                    .build(),
            )
            .build()

        val ongoingChannel = NotificationChannelCompat.Builder(
            ONGOING_CALL_CHANNEL_ID,
            NotificationManagerCompat.IMPORTANCE_DEFAULT,
        )
            .setName("Ongoing calls")
            .setSound(null, null)
            .build()

        nm.createNotificationChannelsCompat(listOf(incomingChannel, ongoingChannel))
    }

    fun buildIncomingCallNotification(
        context: Context,
        callId: String,
        callerName: String,
        callerNumber: String,
    ): Notification {
        val caller = Person.Builder().setName(callerName).setImportant(true).build()

        val answerIntent = PendingIntent.getActivity(
            context,
            CALL_NOTIFICATION_ID + 1,
            Intent(context, MainActivity::class.java).apply {
                action = TelecomVoipService.ACTION_ANSWER_AND_SHOW_UI
                putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
                putExtra(TelecomVoipService.EXTRA_CALLER_NAME, callerName)
                putExtra(TelecomVoipService.EXTRA_CALLER_NUMBER, callerNumber)
                // SINGLE_TOP: if MainActivity is already on top, call onNewIntent() instead of
                // recreating it. FLAG_ACTIVITY_CLEAR_TASK would destroy the running Flutter engine
                // and cause a blank black screen when the app is already open.
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val declineIntent = PendingIntent.getService(
            context,
            CALL_NOTIFICATION_ID + 2,
            Intent(context, TelecomVoipService::class.java).apply {
                action = TelecomVoipService.ACTION_DECLINE_CALL
                putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        // Full-screen intent only shows the incoming-call UI — it must NOT use
        // ACTION_ANSWER_AND_SHOW_UI, because the OS fires this automatically on a locked device
        // before the user taps anything. Auto-answering before addCallWithExtensions completes
        // causes startForeground(PHONE_CALL) to fire too early, which Android 14+ rejects.
        val fullScreenIntent = PendingIntent.getActivity(
            context,
            CALL_NOTIFICATION_ID,
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val canUseFullScreenIntent = FullScreenIntentPermission.isGranted(context)

        return NotificationCompat.Builder(context, INCOMING_CALL_CHANNEL_ID)
            .setStyle(NotificationCompat.CallStyle.forIncomingCall(caller, declineIntent, answerIntent))
            .setSmallIcon(android.R.drawable.ic_menu_call)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setShowWhen(false)
            .apply { if (canUseFullScreenIntent) setFullScreenIntent(fullScreenIntent, true) }
            .build()
    }

    fun buildOngoingCallNotification(
        context: Context,
        callId: String,
        callerName: String,
        connectTimeMillis: Long? = null,
    ): Notification {
        val caller = Person.Builder().setName(callerName).setImportant(true).build()

        // getForegroundService (not getService) so this intent can reach the service
        // even if the process is momentarily background when the button is tapped.
        val hangupIntent = PendingIntent.getForegroundService(
            context,
            CALL_NOTIFICATION_ID + 3,
            Intent(context, TelecomVoipService::class.java).apply {
                action = TelecomVoipService.ACTION_HANGUP_CALL
                putExtra(TelecomVoipService.EXTRA_CALL_ID, callId)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val contentIntent = PendingIntent.getActivity(
            context,
            CALL_NOTIFICATION_ID + 4,
            Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        return NotificationCompat.Builder(context, ONGOING_CALL_CHANNEL_ID)
            .setStyle(NotificationCompat.CallStyle.forOngoingCall(caller, hangupIntent))
            .setSmallIcon(android.R.drawable.ic_menu_call)
            .setCategory(NotificationCompat.CATEGORY_CALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setUsesChronometer(true)
            // Anchor the chronometer to the real connect time (not the post time) so it
            // matches the Flutter duration and stays correct across notification reposts.
            .apply { if (connectTimeMillis != null) setWhen(connectTimeMillis).setShowWhen(true) }
            .setContentIntent(contentIntent)
            .build()
    }

    fun immediatelyPostNotification(context: Context, notificationId: Int, notification: Notification) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.notify(notificationId, notification)
    }

    fun cancelCallNotification(context: Context) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.cancel(CALL_NOTIFICATION_ID)
    }
}
