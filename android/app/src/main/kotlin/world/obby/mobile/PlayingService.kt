package world.obby.mobile

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import androidx.core.content.ContextCompat

private const val ID = 1

/** Keeps the app running while a sound plays, also when no window is open. */
class PlayingService : Service() {
    companion object {
        private var notification: Notification? = null
        private var isWanted = false
        private var running: PlayingService? = null

        /** Throws an [IllegalStateException] when no window is open and it does not run yet. */
        fun show(context: Context, notification: Notification) {
            this.notification = notification
            if (!isWanted) {
                val service = Intent(context, PlayingService::class.java)
                ContextCompat.startForegroundService(context, service)
            } else if (running != null) {
                context.getSystemService(NotificationManager::class.java).notify(ID, notification)
            }
            isWanted = true
        }

        fun hide() {
            isWanted = false
            running?.leave()
        }
    }

    override fun onBind(intent: Intent?) = null

    // Android ends the app when a service that it started never shows its notification, so we
    // show it also when the sound is over by now.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(ID, notification)
        running = this
        if (!isWanted) leave()
        return START_NOT_STICKY
    }

    /** The reader swiped the app away. */
    override fun onTaskRemoved(rootIntent: Intent?) {
        sendBroadcast(Intent(STOP).setPackage(packageName))
    }

    private fun leave() {
        running = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
