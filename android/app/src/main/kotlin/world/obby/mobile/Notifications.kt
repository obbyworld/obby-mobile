package world.obby.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** A silent notification that opens the app. The reader finds [kind] in the system settings. */
fun Context.notificationIn(channel: String, kind: String): Notification.Builder {
    val builder =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            @Suppress("DEPRECATION") Notification.Builder(this)
        } else {
            getSystemService(NotificationManager::class.java)
                .createNotificationChannel(
                    NotificationChannel(channel, kind, NotificationManager.IMPORTANCE_LOW)
                )
            Notification.Builder(this, channel)
        }
    return builder
        .setSmallIcon(R.drawable.ic_notification)
        .setShowWhen(false)
        .setContentIntent(
            PendingIntent.getActivity(
                this,
                0,
                packageManager.getLaunchIntentForPackage(packageName),
                PendingIntent.FLAG_IMMUTABLE,
            )
        )
}

/** What a button in a notification sends, and only we hear. */
fun Context.press(action: String): PendingIntent =
    PendingIntent.getBroadcast(
        this,
        0,
        Intent(action).setPackage(packageName),
        PendingIntent.FLAG_IMMUTABLE,
    )
