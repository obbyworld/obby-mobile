package world.obby.mobile

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.graphics.Matrix
import android.media.ExifInterface
import android.os.Build
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import kotlin.math.max

private const val LONGEST_SIDE = 6000
private const val QUALITY = 92

/** Draws pictures again, upright and in a format that every app opens. */
class Pictures(messenger: BinaryMessenger) {
    init {
        MethodChannel(
                messenger,
                "world.obby.mobile/pictures",
                StandardMethodCodec.INSTANCE,
                messenger.makeBackgroundTaskQueue(),
            )
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "redraw" -> result.success(redraw(File(call.arguments as String)))
                    else -> result.notImplemented()
                }
            }
    }

    private fun redraw(file: File): Boolean {
        val drawn = File("${file.path}.drawn")
        try {
            val picture =
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) decode(file)
                else decodeOnOldAndroid(file) ?: return false
            val format =
                if (picture.hasAlpha()) Bitmap.CompressFormat.PNG else Bitmap.CompressFormat.JPEG
            val isWritten = drawn.outputStream().use { picture.compress(format, QUALITY, it) }
            picture.recycle()
            return isWritten && drawn.renameTo(file)
        } catch (_: IOException) {
            return false
        } catch (_: OutOfMemoryError) {
            return false
        } finally {
            drawn.delete()
        }
    }

    // It turns the picture upright by itself.
    @RequiresApi(Build.VERSION_CODES.P)
    private fun decode(file: File): Bitmap =
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
            val longest = max(info.size.width, info.size.height)
            if (longest > LONGEST_SIDE) {
                decoder.setTargetSize(
                    max(1, info.size.width * LONGEST_SIDE / longest),
                    max(1, info.size.height * LONGEST_SIDE / longest),
                )
            }
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
        }

    private fun decodeOnOldAndroid(file: File): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, size)
        val longest = max(size.outWidth, size.outHeight)
        val options = BitmapFactory.Options().apply { inSampleSize = 1 }
        while (longest / options.inSampleSize > LONGEST_SIDE) options.inSampleSize *= 2
        val picture = BitmapFactory.decodeFile(file.path, options) ?: return null
        val turn = uprightMatrix(file) ?: return picture
        return Bitmap.createBitmap(picture, 0, 0, picture.width, picture.height, turn, true)
    }

    private fun uprightMatrix(file: File): Matrix? {
        val (degrees, isMirrored) =
            when (ExifInterface(file.path).getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> 0f to true
                ExifInterface.ORIENTATION_ROTATE_180 -> 180f to false
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> 180f to true
                ExifInterface.ORIENTATION_TRANSPOSE -> 270f to true
                ExifInterface.ORIENTATION_ROTATE_90 -> 90f to false
                ExifInterface.ORIENTATION_TRANSVERSE -> 90f to true
                ExifInterface.ORIENTATION_ROTATE_270 -> 270f to false
                else -> return null
            }
        return Matrix().apply {
            if (isMirrored) postScale(-1f, 1f)
            postRotate(degrees)
        }
    }
}
