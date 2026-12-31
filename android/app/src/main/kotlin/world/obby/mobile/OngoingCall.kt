package world.obby.mobile

import android.media.AudioManager
import android.media.ToneGenerator
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

private const val VOLUME = 60
private const val LENGTH_MS = 400

/** Does what a call needs from the system. */
class OngoingCall(messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "world.obby.mobile/call").setMethodCallHandler { call, result ->
            if (call.method != "playReturn") return@setMethodCallHandler result.notImplemented()
            playReturn()
            result.success(null)
        }
    }

    private fun playReturn() {
        val tones = ToneGenerator(AudioManager.STREAM_VOICE_CALL, VOLUME)
        tones.startTone(ToneGenerator.TONE_PROP_ACK, LENGTH_MS)
        Handler(Looper.getMainLooper()).postDelayed(tones::release, 2L * LENGTH_MS)
    }
}
