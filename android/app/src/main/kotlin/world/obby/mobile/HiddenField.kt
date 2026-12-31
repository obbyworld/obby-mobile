package world.obby.mobile

import java.lang.reflect.Field

/**
 * What the plugin for calls and WebRTC keep to themselves. The rules for R8 that the plugin brings
 * leave these names as they are.
 */
enum class HiddenField(private val owner: String, private val field: String) {
    PLUGIN_CALLS("com.cloudwebrtc.webrtc.FlutterWebRTCPlugin", "methodCallHandler"),
    CAPTURES("com.cloudwebrtc.webrtc.MethodCallHandlerImpl", "getUserMediaImpl"),
    PROJECTION("com.cloudwebrtc.webrtc.OrientationAwareScreenCapturer", "mediaProjection"),
    SOUND_INPUT("org.webrtc.audio.JavaAudioDeviceModule", "audioInput"),
    RECORDER("org.webrtc.audio.WebRtcAudioRecord", "audioRecord"),
    IS_RECORDER_MADE("org.webrtc.audio.WebRtcAudioRecord", "nativeCalledInitRecording"),
    IS_RECORDER_STARTED("org.webrtc.audio.WebRtcAudioRecord", "nativeCalledStartRecording");

    /** Null also when an update took the field away. */
    fun of(holder: Any?): Any? =
        try {
            holder?.let(find()::get)
        } catch (_: ReflectiveOperationException) {
            null
        }

    fun find(): Field =
        Class.forName(owner, false, javaClass.classLoader).getDeclaredField(field).apply {
            isAccessible = true
        }
}
