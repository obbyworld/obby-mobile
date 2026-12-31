package world.obby.mobile

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

private const val CHANNEL = "messages"
private const val ID = 1
const val MAY_NOTIFY = 2
private const val OPEN = "world.obby.mobile.OPEN_CHAT"

/** Shows the messages that wait in a chat. Dart gives each chat a tag and decides what it says. */
class ChatNotifications(private val context: Context, messenger: BinaryMessenger) {
    private val manager = NotificationManagerCompat.from(context)
    private var activity: Activity? = null
    private var asking: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "world.obby.mobile/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "show" -> show(call)
                    "remove" -> manager.cancel(call.arguments as String, ID)
                    "shown" -> return@setMethodCallHandler result.success(shown())
                    "allow" -> return@setMethodCallHandler allow(result)
                    else -> return@setMethodCallHandler result.notImplemented()
                }
                result.success(null)
            }
    }

    fun attach(activity: Activity) {
        this.activity = activity
    }

    fun detach(activity: Activity) {
        if (this.activity === activity) this.activity = null
    }

    private fun shown() = manager.activeNotifications.filter { it.id == ID }.mapNotNull { it.tag }

    private fun show(call: MethodCall) {
        val tag = call.argument<String>("tag")!!
        val isNews = call.argument<Boolean>("isNews")!!
        if (!isNews && tag !in shown()) return
        val network = call.argument<String>("network")!!
        val channel = call.argument<String>("channel")
        val messages = call.argument<List<Map<String, Any>>>("messages")!!
        manager.createNotificationChannel(
            NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_HIGH)
                .setName(call.argument<String>("kind")!!)
                .build()
        )
        // Android needs a name for the reader, and shows it only next to their own messages.
        val style =
            NotificationCompat.MessagingStyle(Person.Builder().setName(network).build())
                .setConversationTitle(channel)
                .setGroupConversation(channel != null)
        for (message in messages) {
            val sender = message["sender"] as String
            style.addMessage(
                message["text"] as String,
                message["timeMs"] as Long,
                Person.Builder().setName(sender).setKey(sender).build(),
            )
        }
        val hidden = builder(network).setContentTitle(call.argument<String>("hidden")!!).build()
        try {
            manager.notify(
                tag,
                ID,
                builder(network)
                    .setStyle(style)
                    .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                    .setPriority(NotificationCompat.PRIORITY_HIGH)
                    .setDefaults(NotificationCompat.DEFAULT_ALL)
                    .setWhen(messages.last()["timeMs"] as Long)
                    .setOnlyAlertOnce(!isNews)
                    .setAutoCancel(true)
                    .setContentIntent(opening(tag))
                    .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                    .setPublicVersion(hidden)
                    .build(),
            )
        } catch (_: SecurityException) {
            // The reader took the permission back.
        }
    }

    private fun builder(network: String) =
        NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setSubText(network)

    /** The address tells the intents of two chats apart, which Android takes for one otherwise. */
    private fun opening(tag: String) =
        PendingIntent.getActivity(
            context,
            0,
            Intent(OPEN, Uri.fromParts("chat", tag, null), context, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )

    /** Only Android 13 and newer ask. The reader finds the switch in the settings after a no. */
    private fun allow(result: MethodChannel.Result) {
        val activity = activity
        if (
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                activity == null ||
                manager.areNotificationsEnabled()
        ) {
            return result.success(manager.areNotificationsEnabled())
        }
        asking?.success(false)
        asking = result
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), MAY_NOTIFY)
    }

    fun onAnswer() {
        asking?.success(manager.areNotificationsEnabled())
        asking = null
    }
}

/** The chat whose notification the reader pressed. */
fun chatIn(intent: Intent): String? =
    if (intent.action == OPEN) intent.data?.schemeSpecificPart else null
