package world.obby.mobile

import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val STAY = "stay"

/** What the notification says while the reader wants to stay connected, and null otherwise. */
private var Context.stayingText: String?
    get() = getSharedPreferences(STAY, Context.MODE_PRIVATE).getString(STAY, null)
    set(text) = getSharedPreferences(STAY, Context.MODE_PRIVATE).edit().putString(STAY, text).apply()

private fun Context.stayingNotification(text: String): Notification =
    notificationIn(STAY, text).setContentTitle(text).build()

/** Android can refuse while no window is open, and then the next window asks again. */
private fun Context.stay(text: String) =
    try {
        StayService.show(this, stayingNotification(text), FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
    } catch (_: IllegalStateException) {}

/** Android closes the connections of an app in the background, unless a service runs. */
class StayConnected(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "world.obby.mobile/stay").setMethodCallHandler { call, result ->
            when (call.method) {
                "stay" -> stay(call.arguments as String)
                "leave" -> leave()
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    private fun stay(text: String) {
        // The reader can wipe the notification away, and it stays away then.
        if (StayService.running?.isKept == true && text == context.stayingText) return
        context.stayingText = text
        context.stay(text)
    }

    private fun leave() {
        context.stayingText = null
        StayService.hide()
    }
}

/** Runs for as long as the reader wants to stay connected. */
class StayService : ForegroundService(StayService) {
    companion object : State(StayService::class.java, 3)

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // Android ended the app and starts only this service again.
        if (intent == null) {
            val text = stayingText ?: return stop()
            notification = stayingNotification(text)
            types = FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            isWanted = true
        }
        try {
            super.onStartCommand(intent, flags, startId)
        } catch (_: IllegalStateException) {
            return stop()
        }
        if (!isWanted) return START_NOT_STICKY
        applicationContext.askDart(STAY)
        return START_STICKY
    }

    private fun stop(): Int {
        isWanted = false
        stopSelf()
        return START_NOT_STICKY
    }
}

/** Android sends this when the phone has started, and after an update of the app. */
class StartReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        context.applicationContext.run { stayingText?.let(::stay) }
    }
}
