package world.obby.mobile

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.provider.MediaStore.Downloads.DISPLAY_NAME
import android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI
import android.provider.MediaStore.Downloads.MIME_TYPE
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException

/** Puts files into the downloads of the device, which needs no permission from Android 10 on. */
@RequiresApi(Build.VERSION_CODES.Q)
class Downloads(private val context: Context, messenger: BinaryMessenger) {
    init {
        MethodChannel(
                messenger,
                "world.obby.mobile/downloads",
                StandardMethodCodec.INSTANCE,
                messenger.makeBackgroundTaskQueue(),
            )
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isOffered" -> result.success(true)
                    "save" ->
                        result.success(
                            save(
                                File(call.argument<String>("path")!!),
                                call.argument("name")!!,
                                call.argument("mimeType")!!,
                            )
                        )
                    else -> result.notImplemented()
                }
            }
    }

    private fun save(file: File, name: String, mimeType: String): Boolean {
        val described =
            ContentValues().apply {
                put(DISPLAY_NAME, name)
                put(MIME_TYPE, mimeType)
            }
        val resolver = context.contentResolver
        val saved = resolver.insert(EXTERNAL_CONTENT_URI, described) ?: return false
        try {
            resolver.openOutputStream(saved)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
        } catch (_: IOException) {
            resolver.delete(saved, null, null)
            return false
        }
        return true
    }
}
