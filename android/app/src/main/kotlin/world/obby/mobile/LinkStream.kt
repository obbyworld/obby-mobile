package world.obby.mobile

import android.content.Intent
import io.flutter.plugin.common.EventChannel

/** Hands over the links that open the app. One waits here while nobody listens yet. */
class LinkStream : EventChannel.StreamHandler {
    private var sink: EventChannel.EventSink? = null
    private var waiting: String? = null

    fun take(intent: Intent) {
        val isRepeated = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (intent.action != Intent.ACTION_VIEW || isRepeated) return
        waiting = intent.dataString
        deliver()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        deliver()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun deliver() {
        val link = waiting ?: return
        val sink = sink ?: return
        waiting = null
        sink.success(link)
    }
}
