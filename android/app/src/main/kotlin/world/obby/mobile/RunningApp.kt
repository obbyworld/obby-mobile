package world.obby.mobile

import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

private const val MOST_WAITING = 20

/**
 * The app of this process. Android closes a window and lets the process live, and starts one
 * without a window for a job, so all of them share the same running app. A second one would
 * connect to every server again.
 */
object RunningApp {
    private var engine: FlutterEngine? = null
    val links = LinkStream { if (it.action == Intent.ACTION_VIEW) it.dataString else null }
    val pressedChats = LinkStream(::chatIn)
    lateinit var smallWindow: SmallWindow
        private set

    lateinit var received: ReceivedFiles
        private set

    lateinit var ongoingCall: OngoingCall
        private set

    lateinit var chatNotifications: ChatNotifications
        private set

    fun engine(context: Context, flags: Array<String> = emptyArray()): FlutterEngine =
        engine
            ?: FlutterEngine(context, flags).also {
                val messenger = it.dartExecutor.binaryMessenger
                EventChannel(messenger, "world.obby.mobile/links").setStreamHandler(links)
                EventChannel(messenger, "world.obby.mobile/pressed_chats")
                    .setStreamHandler(pressedChats)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) Downloads(context, messenger)
                Pictures(messenger)
                received = ReceivedFiles(context, messenger)
                PlayingNow(context, messenger)
                ongoingCall = OngoingCall(context, messenger)
                chatNotifications = ChatNotifications(context, messenger)
                smallWindow = SmallWindow(messenger)
                engine = it
            }

    /** Starts the app when it does not run. What we send waits until Dart listens. */
    fun withoutWindow(context: Context): MethodChannel {
        val dart = engine(context).dartExecutor
        val channel = MethodChannel(dart.binaryMessenger, "world.obby.mobile/background")
        if (!dart.isExecutingDart) {
            dart.executeDartEntrypoint(DartEntrypoint.createDefault(), listOf("no-window"))
        }
        channel.resizeChannelBuffer(MOST_WAITING)
        return channel
    }
}
