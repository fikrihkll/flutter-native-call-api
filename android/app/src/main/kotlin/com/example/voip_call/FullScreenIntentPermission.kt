package com.example.voip_call

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.net.toUri

/**
 * Single source of truth for the full-screen-intent (USE_FULL_SCREEN_INTENT) permission.
 *
 * On Android 14+ (API 34) this permission is no longer auto-granted to apps whose core
 * functionality isn't calling/alarms. For those apps it must be requested from the user, and the
 * incoming-call UI must gracefully degrade to a high-priority CallStyle heads-up notification when
 * not granted (see CallNotificationManager). This helper backs both the runtime check and the
 * user-facing request flow.
 */
object FullScreenIntentPermission {

    /** Whether the app can currently post full-screen intents. Always true below API 34. */
    fun isGranted(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            NotificationManagerCompat.from(context).canUseFullScreenIntent()
        } else {
            true
        }
    }

    /**
     * Deep-links the user to the settings screen where the permission can be granted. On API 34+
     * this is the dedicated "Full screen notifications" screen; older versions fall back to the
     * app's notification settings.
     */
    fun openSettings(activity: Activity) {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                data = "package:${activity.packageName}".toUri()
            }
        } else {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
            }
        }
        activity.startActivity(intent)
    }
}
