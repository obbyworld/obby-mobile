package world.obby.mobile

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.pm.PackageManager.FEATURE_PICTURE_IN_PICTURE
import android.os.Build
import android.util.Rational
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** The widest shape that Android allows. The tallest one is this turned by a quarter. */
private const val WIDEST = 2.39

/** Lets the app go on as a small window over other apps while Dart has something to show there. */
class SmallWindow(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "world.obby.mobile/small_window")
    private var activity: Activity? = null
    private var shape: Rational? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "follow") return@setMethodCallHandler result.notImplemented()
            shape = call.arguments?.let { shapeOf(call) }
            prepare()
            result.success(null)
        }
    }

    fun attach(activity: Activity) {
        this.activity = activity
        prepare()
    }

    fun detach(activity: Activity) {
        if (this.activity === activity) this.activity = null
    }

    /** From Android 12 on the system opens the small window by itself. */
    fun leaveApp() {
        val activity = activityWithSmallWindow() ?: return
        if (Build.VERSION.SDK_INT !in Build.VERSION_CODES.O..<Build.VERSION_CODES.S) return
        if (shape != null) activity.enterPictureInPictureMode(params())
    }

    fun changed(isSmall: Boolean) = channel.invokeMethod("changed", isSmall)

    fun closed() = channel.invokeMethod("closed", null)

    private fun prepare() {
        val activity = activityWithSmallWindow() ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        if (shape == null && activity.isInPictureInPictureMode) activity.moveTaskToBack(false)
        activity.setPictureInPictureParams(params())
    }

    private fun activityWithSmallWindow() =
        activity?.takeIf { it.packageManager.hasSystemFeature(FEATURE_PICTURE_IN_PICTURE) }

    @RequiresApi(Build.VERSION_CODES.O)
    private fun params() =
        PictureInPictureParams.Builder()
            .apply {
                shape?.let(::setAspectRatio)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setAutoEnterEnabled(shape != null)
                }
            }
            .build()

    private fun shapeOf(call: MethodCall): Rational {
        val width = call.argument<Number>("width")!!.toDouble()
        val height = call.argument<Number>("height")!!.toDouble()
        val ratio = (width / height).coerceIn(1 / WIDEST, WIDEST)
        return Rational((ratio * 1000).toInt(), 1000)
    }
}
