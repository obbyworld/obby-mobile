package world.obby.mobile

import android.app.Notification
import android.app.NotificationManager
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/** Keeps the app running while something goes on, also when no window is open. */
abstract class ForegroundService(private val state: State) : Service() {
    /**
     * Each service has one of these, which outlives it. When the reader swipes the app away, it
     * sends [onSwipedAway], or runs on when that is null.
     */
    abstract class State(
        private val service: Class<out ForegroundService>,
        internal val id: Int,
        internal val onSwipedAway: String? = null,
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
            if (isWanted && running?.isKept == true && types == this.types) {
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

    /** Android takes this back when the reader restricts the battery use of the app. */
    internal val isKept
        get() = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || foregroundServiceType != 0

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
        state.onSwipedAway?.let { sendBroadcast(Intent(it).setPackage(packageName)) }
    }

    // Android also takes a service away while the app lives on, such as to save battery.
    override fun onDestroy() {
        if (state.running === this) {
            state.running = null
            state.isWanted = false
        }
        super.onDestroy()
    }

    private fun enter(types: Int) =
        ServiceCompat.startForeground(this, state.id, state.notification, types)

    private fun leave() {
        state.running = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }
}
