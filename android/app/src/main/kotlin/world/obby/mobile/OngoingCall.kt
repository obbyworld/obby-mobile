package world.obby.mobile

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.Person
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.graphics.drawable.Icon
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioRecordingConfiguration
import android.media.ToneGenerator
import android.media.projection.MediaProjection
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
import androidx.core.content.ContextCompat
import com.cloudwebrtc.webrtc.FlutterWebRTCPlugin
import com.cloudwebrtc.webrtc.GetUserMediaImpl
import com.cloudwebrtc.webrtc.audio.AudioSwitchManager
import com.twilio.audioswitch.AudioDevice
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

private const val CHANNEL = "call"
const val LEAVE = "world.obby.mobile.LEAVE"
private const val NOTIFICATIONS = 1
private const val CAMERA_PATIENCE_MS = 30_000L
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
    private var activity: Activity? = null
    private var keepsScreenOn = false
    private var isShown = false
    private var hasAsked = false
    private var isHeld = false
    private var isThroughEarpiece = false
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
                "awaitCamera" -> return@setMethodCallHandler awaitCamera(result)
                "prepareMicrophone" -> prepareMicrophone()
                "asksForMicrophone" ->
                    return@setMethodCallHandler result.success(asksForMicrophone())
                "openSettings" -> openSettings()
                "announceScreen" -> announceScreen()
                "watchScreen" -> watchScreen(call.arguments as String)
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    fun attach(activity: Activity) {
        this.activity = activity
        applyScreen()
    }

    fun detach(activity: Activity) {
        if (this.activity === activity) this.activity = null
    }

    /** Shows what Android kept back until now. */
    fun onPermission() {
        if (isShown) update()
    }

    private fun applyScreen() {
        val flag = if (keepsScreenOn) FLAG_KEEP_SCREEN_ON else 0
        activity?.window?.setFlags(flag, FLAG_KEEP_SCREEN_ON)
    }

    /** The audio of the plugin, which stays ours while a lost call comes back. */
    private inner class Sound : AudioSwitchManager(context) {
        init {
            audioDeviceChangeListener = { devices, used -> onDevices(devices, used) }
            audioFocusChangeListener =
                AudioManager.OnAudioFocusChangeListener { change ->
                    hold(change == AudioManager.AUDIOFOCUS_LOSS_TRANSIENT)
                    if (change == AudioManager.AUDIOFOCUS_LOSS) askAgain()
                }
        }

        // Who lost it for good hears nothing of a phone call. The other app plays on, more quietly.
        private fun askAgain() {
            @Suppress("DEPRECATION")
            audio.requestAudioFocus(
                audioFocusChangeListener,
                AudioManager.STREAM_VOICE_CALL,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK,
            )
        }

        // The plugin starts it also when the reader allows the microphone after the call.
        override fun start() {
            if (isShown) super.start()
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

    /**
     * Answers whether no app uses a camera, once that is so or after [CAMERA_PATIENCE_MS]. The
     * plugin blocks the main thread until the camera gives a picture, and forever when another app
     * takes it before that.
     */
    private fun awaitCamera(result: MethodChannel.Result) {
        val cameras = context.getSystemService(CameraManager::class.java)
        val used =
            try {
                cameras.cameraIdList.toMutableSet()
            } catch (_: CameraAccessException) {
                return result.success(false)
            }
        object : CameraManager.AvailabilityCallback(), Runnable {
            private var isAnswered = false

            init {
                cameras.registerAvailabilityCallback(this, handler)
                handler.postDelayed(this, CAMERA_PATIENCE_MS)
            }

            override fun onCameraAvailable(id: String) {
                used -= id
                if (used.isEmpty()) run()
            }

            override fun onCameraUnavailable(id: String) {
                used += id
            }

            override fun run() {
                if (isAnswered) return
                isAnswered = true
                cameras.unregisterAvailabilityCallback(this)
                handler.removeCallbacks(this)
                result.success(used.isEmpty())
            }
        }
    }

    private fun asksForMicrophone() =
        activity?.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO) ?: false

    private fun openSettings() {
        val app = Uri.fromParts("package", context.packageName, null)
        activity?.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app))
    }

    private fun announceScreen() {
        if (!isShown) return
        sharesScreen = true
        update()
    }

    private fun watchScreen(track: String) {
        val plugin = HiddenField.PLUGIN_CALLS.of(FlutterWebRTCPlugin.sharedSingleton)
        val captures = HiddenField.CAPTURES.of(plugin) as? GetUserMediaImpl
        val capturer = captures?.getCapturerInfo(track)?.capturer
        val shared = HiddenField.PROJECTION.of(capturer) as? MediaProjection
        // A screen whose end we would not notice is not shared.
        shared?.registerCallback(projection, handler) ?: projection.onStop()
    }

    private fun show(call: MethodCall) {
        shown = call
        sharesScreen = sharesScreen && call.argument("sharesScreen")!!
        if (!isShown) {
            isShown = true
            awake.acquire()
            applyDarkness()
            ContextCompat.registerReceiver(
                context,
                receiver,
                IntentFilter(LEAVE),
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            audio.registerAudioRecordingCallback(recordings, handler)
            sound.start()
        }
        if (!hasAsked && call.argument("mayAsk")!!) {
            hasAsked = true
            askForNotifications()
        }
        update()
    }

    /** Without them the reader cannot leave outside of the app. Only the first refusal counts. */
    private fun askForNotifications() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val permission = Manifest.permission.POST_NOTIFICATIONS
        val activity = activity ?: return
        if (may(permission) || activity.shouldShowRequestPermissionRationale(permission)) return
        activity.requestPermissions(arrayOf(permission), NOTIFICATIONS)
    }

    private fun update() {
        try {
            CallService.show(context, notification(), types())
        } catch (_: IllegalStateException) {
            // No window is open, so the call goes on for as long as the system lets us.
        } catch (_: SecurityException) {
            // No window is open either, and it goes on with what it had.
        }
    }

    private fun hide() {
        if (!isShown) return
        isShown = false
        hasAsked = false
        CallService.hide()
        sound.stop()
        audio.unregisterAudioRecordingCallback(recordings)
        context.unregisterReceiver(receiver)
        awake.release()
        applyDarkness()
        sharesScreen = false
        isSilenced = false
        hold(false)
    }

    private fun types(): Int {
        var types = ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK
        if (sharesScreen && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return types
        if (shown.argument("isMicrophoneOn")!! && may(Manifest.permission.RECORD_AUDIO)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE
        }
        if (shown.argument("isCameraOn")!! && may(Manifest.permission.CAMERA)) {
            types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CAMERA
        }
        return types
    }

    private fun may(permission: String) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun notification(): Notification {
        val title = shown.argument<String>("title")!!
        val builder =
            context
                .notificationIn(CHANNEL, title)
                .setOngoing(true)
                .setContentText(shown.argument("status"))
        val end = context.press(LEAVE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val others = Person.Builder().setName(title).setImportant(true).build()
            builder.setStyle(Notification.CallStyle.forOngoingCall(others, end))
        } else {
            val icon = Icon.createWithResource(context, android.R.drawable.ic_menu_close_clear_cancel)
            val leave = shown.argument<String>("leave")
            builder
                .setContentTitle(title)
                .addAction(Notification.Action.Builder(icon, leave, end).build())
        }
        return builder.build()
    }

    private fun onMicrophone() = channel.invokeMethod("microphoneTaken", isHeld || isSilenced)

    private fun soundInput() =
        HiddenField.SOUND_INPUT.of(FlutterWebRTCPlugin.sharedSingleton.audioDeviceModule)

    private fun recorder() = HiddenField.RECORDER.of(soundInput()) as? AudioRecord

    /**
     * WebRTC notes that it made and started a recorder before it does so, and keeps that note when
     * it fails. It then refuses the next try, or ends the app. Nothing records at this point.
     */
    private fun prepareMicrophone() {
        val input = soundInput()
        val isMade = HiddenField.IS_RECORDER_MADE.of(input) as? AtomicBoolean
        val isStarted = HiddenField.IS_RECORDER_STARTED.of(input) as? AtomicBoolean
        isMade?.set(recorder() != null)
        isStarted?.set(false)
    }

    private fun onDevices(devices: List<AudioDevice>, used: AudioDevice?) {
        isThroughEarpiece = used is AudioDevice.Earpiece
        applyDarkness()
        channel.invokeMethod(
            "devices",
            devices.map {
                mapOf("route" to routeOf(it), "name" to it.name, "isUsed" to (it == used))
            },
        )
    }

    private fun applyDarkness() =
        if (isShown && isThroughEarpiece) darkAtTheEar.acquire() else darkAtTheEar.release()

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
