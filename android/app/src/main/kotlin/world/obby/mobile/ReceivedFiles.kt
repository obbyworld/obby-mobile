package world.obby.mobile

import android.content.ClipboardManager
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.BadParcelableException
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.IntentCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.UUID
import kotlin.concurrent.thread

private const val MOST_FILES = 20
private const val MOST_BYTES = 500L shl 20
private const val LONGEST_NAME = 255

/**
 * Copies what other apps share with us, and the picture on the clipboard. Dart gets our copies and
 * never an address of another app.
 */
class ReceivedFiles(private val context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {
    // The app ended before the reader chose a chat for what is in there.
    private val folder = File(context.cacheDir, "received").apply { deleteRecursively() }
    private val main = Handler(Looper.getMainLooper())
    private val clipboard = context.getSystemService(ClipboardManager::class.java)
    private var sink: EventChannel.EventSink? = null
    private var waiting: Map<String, Any?>? = null

    init {
        EventChannel(messenger, "world.obby.mobile/shared").setStreamHandler(this)
        MethodChannel(
                messenger,
                "world.obby.mobile/copied",
                StandardMethodCodec.INSTANCE,
                messenger.makeBackgroundTaskQueue(),
            )
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasPicture" -> result.success(hasPicture())
                    "takePicture" -> result.success(takePicture()?.path)
                    else -> result.notImplemented()
                }
            }
    }

    fun take(intent: Intent) {
        val isRepeated = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (isRepeated) return
        val addresses =
            try {
                when (intent.action) {
                    Intent.ACTION_SEND ->
                        listOfNotNull(
                            IntentCompat.getParcelableExtra(
                                intent,
                                Intent.EXTRA_STREAM,
                                Uri::class.java,
                            )
                        )
                    Intent.ACTION_SEND_MULTIPLE ->
                        IntentCompat.getParcelableArrayListExtra(
                                intent,
                                Intent.EXTRA_STREAM,
                                Uri::class.java,
                            )
                            .orEmpty()
                            .filterIsInstance<Uri>()
                    else -> return
                }
            } catch (_: BadParcelableException) {
                return
            }.distinct()
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        // Another app decides how long this takes.
        thread {
            val room = Room(MOST_BYTES)
            val files =
                addresses.take(MOST_FILES).mapNotNull { address ->
                    copy(address, room)?.let { mapOf("path" to it.path, "name" to nameOf(address)) }
                }
            val shared =
                mapOf(
                    "files" to files,
                    "text" to text,
                    "isComplete" to (files.size == addresses.size),
                )
            main.post {
                waiting = shared
                deliver()
            }
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        sink = events
        deliver()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private fun deliver() {
        val shared = waiting ?: return
        val sink = sink ?: return
        waiting = null
        sink.success(shared)
    }

    private fun hasPicture(): Boolean =
        clipboard.primaryClipDescription?.hasMimeType("image/*") == true

    private fun takePicture(): File? {
        val address = clipboard.primaryClip?.getItemAt(0)?.uri ?: return null
        return copy(address, Room(MOST_BYTES), isFromClipboard = true)
    }

    private class Room(var bytes: Long)

    private fun copy(address: Uri, room: Room, isFromClipboard: Boolean = false): File? {
        val isOurPicture = isFromClipboard && address.authority == "${context.packageName}.clipboard"
        if (address.scheme != ContentResolver.SCHEME_CONTENT || isOurs(address) && !isOurPicture) {
            return null
        }
        folder.mkdirs()
        val copy = File(folder, UUID.randomUUID().toString())
        val isWhole = ask {
            context.contentResolver.openInputStream(address)?.use { source ->
                copy.outputStream().use { target -> move(source, target, room) }
            }
        }
        if (isWhole == true) return copy
        copy.delete()
        return null
    }

    private fun move(source: InputStream, target: OutputStream, room: Room): Boolean {
        val part = ByteArray(1 shl 16)
        var count = source.read(part)
        while (count >= 0 && room.bytes >= count) {
            room.bytes -= count
            target.write(part, 0, count)
            count = source.read(part)
        }
        return count < 0
    }

    // Another app could name a private file of ours, which we can read and it cannot.
    private fun isOurs(address: Uri): Boolean {
        val authority = address.authority?.substringAfterLast('@') ?: return true
        val provider = context.packageManager.resolveContentProvider(authority, 0)
        return provider?.packageName == context.packageName
    }

    private fun nameOf(address: Uri): String? {
        val resolver = context.contentResolver
        val name =
            ask {
                    resolver
                        .query(address, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                        ?.use { if (it.moveToFirst()) it.getString(0) else null }
                }
                ?.take(LONGEST_NAME) ?: return null
        val ending =
            ask { resolver.getType(address) }
                ?.let { MimeTypeMap.getSingleton().getExtensionFromMimeType(it) }
        return if ('.' in name || ending == null) name else "$name.$ending"
    }

    /** Asks another app, which can answer with nearly any exception. */
    private fun <T> ask(question: () -> T): T? =
        try {
            question()
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            null
        }
}
