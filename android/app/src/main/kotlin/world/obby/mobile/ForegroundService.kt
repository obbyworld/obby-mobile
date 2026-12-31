package world.obby.mobile

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** Keeps the app running while something goes on, also when no window is open. */
abstract class ForegroundService(private val state: State) : Service() {
    /** Each service has one of these, which outlives it. [onSwipedAway] is what it then sends. */
    abstract class State(
        private val service: Class<out ForegroundService>,
        internal val id: Int,
        internal val onSwipedAway: String,
    ) {
        internal lateinit var notification: Notification
        internal var types = 0
        internal var isWanted = false
        internal var running: ForegroundService? = null

        /**
         * Shows [notification], or changes it. Android asks for the [types] of what the service
         * does. Throws an [IllegalStateException] when no window is open and it does not run yet.
         */
        fun show(context: Context, notification: Notification, types: Int) {
            val running = running
            this.notification = notification
            if (isWanted && running != null && types == this.types) {
                context.getSystemService(NotificationManager::class.java).notify(id, notification)
                return
            }
            running?.enter(types)
            this.types = types
            if (!isWanted) {
                ContextCompat.startForegroundService(context, Intent(context, service))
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
    // show it also when all is over by now.
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            enter(state.types)
        } catch (_: SecurityException) {
            // The phone took a permission back since we asked. Sound alone needs none.
            state.types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
            enter(state.types)
        }
        state.running = this
        if (!state.isWanted) leave()
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        sendBroadcast(Intent(state.onSwipedAway).setPackage(packageName))
    }

    private fun enter(types: Int) =
        ServiceCompat.startForeground(this, state.id, state.notification, types)

    private fun leave() {
        state.running = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
