package world.obby.mobile

import android.app.Notification
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "playing"
private const val PLAY = "world.obby.mobile.PLAY"
private const val PAUSE = "world.obby.mobile.PAUSE"
const val STOP = "world.obby.mobile.STOP"
private const val LONGEST_PAUSE_MS = 10 * 60 * 1000L

/** Tells the system what Dart plays, and Dart what the reader presses there. */
class PlayingNow(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "world.obby.mobile/playing")
    private val handler = Handler(Looper.getMainLooper())
    private val leave = Runnable(::hide)
    private val wakeLock =
        context
            .getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "obby:playing")
            .apply { setReferenceCounted(false) }
    private var session: MediaSession? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> show(call)
                "hide" -> hide()
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    private val receiver =
        object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                when (intent.action) {
                    PLAY -> tell("play")
                    PAUSE,
                    AudioManager.ACTION_AUDIO_BECOMING_NOISY -> tell("pause")
                    STOP -> tell("stop")
                }
            }
        }

    private fun tell(what: String, value: Any? = null) = channel.invokeMethod(what, value)

    private fun show(call: MethodCall) {
        val isPlaying = call.argument<Boolean>("isPlaying")!!
        val isVideo = call.argument<Boolean>("isVideo")!!
        // Android refuses a service that starts while no window is open, and only what plays
        // needs one.
        if (session == null && !isPlaying) return
        val session = session ?: open()
        describe(session, call, isPlaying)
        handler.removeCallbacks(leave)
        if (!isPlaying) handler.postDelayed(leave, LONGEST_PAUSE_MS)
        if (isVideo) return
        if (isPlaying) wakeLock.acquire() else wakeLock.release()
        try {
            PlayingService.show(
                context,
                notification(session, call, isPlaying),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } catch (_: IllegalStateException) {
            tell("pause")
            hide()
        }
    }

    private fun hide() {
        val session = session ?: return
        this.session = null
        handler.removeCallbacks(leave)
        wakeLock.release()
        PlayingService.hide()
        context.unregisterReceiver(receiver)
        session.release()
    }

    private fun open(): MediaSession {
        val actions = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        listOf(PLAY, PAUSE, STOP).forEach(actions::addAction)
        ContextCompat.registerReceiver(
            context,
            receiver,
            actions,
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        return MediaSession(context, CHANNEL).apply {
            setCallback(
                object : MediaSession.Callback() {
                    override fun onPlay() = tell("play")

                    override fun onPause() = tell("pause")

                    override fun onStop() = tell("stop")

                    override fun onSeekTo(pos: Long) = tell("seek", pos)
                }
            )
            isActive = true
            this@PlayingNow.session = this
        }
    }

    private fun describe(session: MediaSession, call: MethodCall, isPlaying: Boolean) {
        val isReading = call.argument<Boolean>("isReading")!!
        val length = call.argument<Number>("length")?.toLong()
        session.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, call.argument("title"))
                .apply { length?.let { putLong(MediaMetadata.METADATA_KEY_DURATION, it) } }
                .build()
        )
        val canSeek = if (length == null) 0 else PlaybackState.ACTION_SEEK_TO
        session.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or
                        PlaybackState.ACTION_PAUSE or
                        PlaybackState.ACTION_PLAY_PAUSE or
                        PlaybackState.ACTION_STOP or
                        canSeek
                )
                .setState(
                    when {
                        !isPlaying -> PlaybackState.STATE_PAUSED
                        isReading -> PlaybackState.STATE_BUFFERING
                        else -> PlaybackState.STATE_PLAYING
                    },
                    call.argument<Number>("position")!!.toLong(),
                    if (isPlaying && !isReading) 1f else 0f,
                )
                .build()
        )
    }

    private fun notification(
        session: MediaSession,
        call: MethodCall,
        isPlaying: Boolean,
    ): Notification {
        val turn =
            if (isPlaying) button(android.R.drawable.ic_media_pause, call.argument("pause"), PAUSE)
            else button(android.R.drawable.ic_media_play, call.argument("play"), PLAY)
        return context
            .notificationIn(CHANNEL, call.argument("kind")!!)
            .setContentTitle(call.argument("title"))
            .setDeleteIntent(context.press(STOP))
            .addAction(turn)
            .addAction(
                button(android.R.drawable.ic_menu_close_clear_cancel, call.argument("stop"), STOP)
            )
            .setStyle(
                Notification.MediaStyle()
                    .setMediaSession(session.sessionToken)
                    .setShowActionsInCompactView(0, 1)
            )
            .build()
    }

    private fun button(icon: Int, label: String?, action: String) =
        Notification.Action.Builder(
                Icon.createWithResource(context, icon),
                label,
                context.press(action),
            )
            .build()
}
