package world.obby.mobile

import android.Manifest
import android.app.Notification
import android.app.Person
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.ToneGenerator
import android.media.projection.MediaProjection
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.Window
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import androidx.core.content.ContextCompat
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.GetUserMediaImpl
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import com.twilio.audioswitch.AudioDevice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.webrtc.audio.JavaAudioDeviceModule

private const val CHANNEL = "call"
const val LEAVE = "world.obby.mobile.LEAVE"
private const val RETURN_VOLUME = 60
private const val RETURN_MS = 400

/** Tells the system about the call, and Dart what the system does to it. */
class OngoingCall(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "world.obby.mobile/call")
    private val handler = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(AudioManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private val awake = lock(PowerManager.PARTIAL_WAKE_LOCK)
    private val darkAtTheEar = lock(PowerManager.PROXIMITY_SCREEN_OFF_WAKE_LOCK)
    private val sound = Sound()
    private var window: Window? = null
    private var keepsScreenOn = false
    private var isShown = false
    private var isHeld = false
    private var isSilenced = false
    private var sharesScreen = false
    private lateinit var shown: MethodCall

    init {
        AudioSwitchManager.instance = sound
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "show" -> show(call)
                "hide" -> hide()
                "playThrough" -> playThrough(call.arguments as String)
                "playReturn" -> playReturn()
                "keepScreenOn" -> {
                    keepsScreenOn = call.arguments as Boolean
                    applyScreen()
                }
                "announceScreen" -> announceScreen()
                "watchScreen" -> watchScreen(call.arguments as String)
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    fun attach(window: Window) {
        this.window = window
        applyScreen()
    }

    fun detach(window: Window) {
        if (this.window === window) this.window = null
    }

    private fun applyScreen() {
        window?.setFlags(if (keepsScreenOn) FLAG_KEEP_SCREEN_ON else 0, FLAG_KEEP_SCREEN_ON)
    }

    /** The audio of the plugin, which stays ours while a lost call comes back. */
    private inner class Sound : AudioSwitchManager(context) {
        init {
            audioDeviceChangeListener = { devices, used -> onDevices(devices, used) }
            audioFocusChangeListener =
                AudioManager.OnAudioFocusChangeListener { change ->
                    hold(change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
                }
        }

        override fun stop() {
            if (!isShown) super.stop()
        }
    }

    /** Neither side of our call takes part while a phone call rings or runs. */
    private fun hold(isHeld: Boolean) {
        this.isHeld = isHeld
        FlutterWebRTCPlugin.sharedSingleton.audioDeviceModule?.setSpeakerMute(isHeld)
        onMicrophone()
    }

    private val receiver =
        object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) =
                channel.invokeMethod("leave", null)
        }

    private val recordings =
        object : AudioManager.AudioRecordingCallback() {
            override fun onRecordingConfigChanged(configs: List<AudioRecordingConfiguration>) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
                val ours = recorder()?.audioSessionId
                isSilenced =
                    configs.any { it.clientAudioSessionId == ours && it.isClientSilenced }
                onMicrophone()
            }
        }

    private val projection =
        object : MediaProjection.Callback() {
            override fun onStop() = channel.invokeMethod("screenStopped", null)
        }

    private fun announceScreen() {
        sharesScreen = true
        update()
    }

    private fun watchScreen(track: String) {
        val media =
            hidden<GetUserMediaImpl>(
                hidden(FlutterWebRTCPlugin.sharedSingleton, "methodCallHandler")!!,
                "getUserMediaImpl",
            )
        val capturer = media?.getCapturerInfo(track)?.capturer ?: return projection.onStop()
        val shared =
            hidden<MediaProjection>(capturer, "mediaProjection") ?: return projection.onStop()
        shared.registerCallback(projection, handler)
    }

    private fun show(call: MethodCall) {
        shown = call
        sharesScreen = sharesScreen && call.argument("sharesScreen")!!
        if (!isShown) {
            isShown = true
            awake.acquire()
            ContextCompat.registerReceiver(
                context,
                receiver,
                IntentFilter(LEAVE),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            audio.registerAudioRecordingCallback(recordings, handler)
            sound.start()
        }
        update()
    }

    private fun update() {
        val call = shown
        try {
            CallService.show(
                context,
                notification(call.argument("title")!!, call.argument("leave")!!),
                typesOf(isCameraOn = call.argument("isCameraOn")!!),
            )
        } catch (_: IllegalStateException) {
            // No window is open, so the call goes on for as long as the system lets us.
        } catch (_: SecurityException) {
            // No window is open either, and it goes on with what it had.
        }
    }

    private fun hide() {
        if (!isShown) return
        isShown = false
        CallService.hide()
        sound.stop()
        audio.unregisterAudioRecordingCallback(recordings)
        context.unregisterReceiver(receiver)
        awake.release()
        darkAtTheEar.release()
        sharesScreen = false
        isSilenced = false
        hold(false)
    }

    private fun typesOf(isCameraOn: Boolean): Int {
        var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (sharesScreen && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return types
        if (may(Manifest.permission.RECORD_AUDIO)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        }
        if (isCameraOn && may(Manifest.permission.CAMERA)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        }
        return types
    }

    private fun may(permission: String) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun notification(title: String, leave: String): Notification {
        val builder = context.notificationIn(CHANNEL, title).setOngoing(true)
        val end = context.press(LEAVE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val others = Person.Builder().setName(title).setImportant(true).build()
            builder.setStyle(Notification.CallStyle.forOngoingCall(others, end))
        } else {
            val icon = Icon.createWithResource(context, android.R.drawable.ic_menu_close_clear_cancel)
            builder
                .setContentTitle(title)
                .addAction(Notification.Action.Builder(icon, leave, end).build())
        }
        return builder.build()
    }

    private fun onMicrophone() = channel.invokeMethod("microphoneTaken", isHeld || isSilenced)

    private fun recorder(): AudioRecord? {
        val module = FlutterWebRTCPlugin.sharedSingleton.audioDeviceModule ?: return null
        val input = JavaAudioDeviceModule::class.java.getField("audioInput").get(module)
        return hidden(input, "audioRecord")
    }

    // The plugin keeps these to itself, and its rules for R8 leave their names as they are.
    private inline fun <reified T> hidden(owner: Any, name: String): T? =
        owner.javaClass.getDeclaredField(name).apply { isAccessible = true }.get(owner) as T?

    private fun onDevices(devices: List<AudioDevice>, used: AudioDevice?) {
        if (isShown && used is AudioDevice.Earpiece) darkAtTheEar.acquire()
        else darkAtTheEar.release()
        channel.invokeMethod(
            "devices",
            devices.map {
                mapOf("route" to routeOf(it), "name" to it.name, "isUsed" to (it == used))
            },
        )
    }

    private fun routeOf(device: AudioDevice) =
        when (device) {
            is AudioDevice.Earpiece -> "earpiece"
            is AudioDevice.Speakerphone -> "speaker"
            is AudioDevice.WiredHeadset -> "wired"
            is AudioDevice.BluetoothHeadset -> "bluetooth"
        }

    private fun playThrough(route: String) =
        sound.selectAudioOutput(
            when (route) {
                "earpiece" -> AudioDevice.Earpiece::class.java
                "speaker" -> AudioDevice.Speakerphone::class.java
                "wired" -> AudioDevice.WiredHeadset::class.java
                else -> AudioDevice.BluetoothHeadset::class.java
            }
        )

    private fun playReturn() {
        val tones = ToneGenerator(AudioManager.STREAM_VOICE_CALL, RETURN_VOLUME)
        tones.startTone(ToneGenerator.TONE_PROP_ACK, RETURN_MS)
        handler.postDelayed(tones::release, 2L * RETURN_MS)
    }

    private fun lock(kind: Int) =
        power.newWakeLock(kind, "obby:call").apply { setReferenceCounted(false) }
}
