package world.obby.mobile

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PersistableBundle
import android.provider.Settings
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.random.Random

private const val CHANNEL = "messages"
private const val ID = 1
const val MAY_NOTIFY = 2
private const val OPEN = "world.obby.mobile.OPEN_CHAT"
private const val ANSWER = "world.obby.mobile.ANSWER"
private const val MARK_READ = "world.obby.mobile.MARK_READ"
private const val TEXT = "text"
private const val ENCRYPTED = "encrypted"
private const val FIRST_PRESS = 1000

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
                    "openSettings" -> openSettings(call.arguments as String)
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
        createChannel(call.argument<String>("kind")!!)
        val me = Person.Builder().setName(call.argument<String>("me")!!).build()
        val style =
            NotificationCompat.MessagingStyle(me)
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
        call.argument<String>("note")?.let {
            style.addMessage(it, System.currentTimeMillis(), null as Person?)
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
                    .setWhen(style.messages.last().timestamp)
                    .setOnlyAlertOnce(!isNews)
                    .setAutoCancel(true)
                    .setContentIntent(opening(tag))
                    .addAction(answer(call, tag))
                    .addAction(markRead(call, tag))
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
    private fun intent(action: String, tag: String, target: Class<*>, mark: String? = null) =
        Intent(action, Uri.fromParts("chat", tag, mark), context, target)

    private fun opening(tag: String) =
        PendingIntent.getActivity(
            context,
            0,
            intent(OPEN, tag, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )

    private fun press(action: String, tag: String, call: MethodCall, flag: Int): PendingIntent {
        val mark = if (call.argument<Boolean>("isEncrypted")!!) ENCRYPTED else null
        val intent = intent(action, tag, PressReceiver::class.java, mark)
        return PendingIntent.getBroadcast(context, 0, intent, flag)
    }

    private fun answer(call: MethodCall, tag: String): NotificationCompat.Action {
        val label = call.argument<String>("answer")!!
        // The system writes the text into this one.
        val isOpen =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        return NotificationCompat.Action.Builder(0, label, press(ANSWER, tag, call, isOpen))
            .addRemoteInput(RemoteInput.Builder(TEXT).setLabel(label).build())
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
            .setAllowGeneratedReplies(false)
            .setAuthenticationRequired(true)
            .setShowsUserInterface(false)
            .build()
    }

    private fun markRead(call: MethodCall, tag: String) =
        NotificationCompat.Action.Builder(
                0,
                call.argument<String>("markRead")!!,
                press(MARK_READ, tag, call, PendingIntent.FLAG_IMMUTABLE),
            )
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
            .setAuthenticationRequired(call.argument<Boolean>("isEncrypted")!!)
            .setShowsUserInterface(false)
            .build()

    private fun createChannel(kind: String) =
        manager.createNotificationChannel(
            NotificationChannelCompat.Builder(CHANNEL, NotificationManagerCompat.IMPORTANCE_HIGH)
                .setName(kind)
                .build()
        )

    /** The page of a channel shows nothing before the channel exists. */
    private fun openSettings(kind: String) {
        createChannel(kind)
        val page =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
            } else {
                Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", context.packageName, null),
                )
            }
        activity?.startActivity(page)
    }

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

/** Hears the buttons of a notification. The app can be gone by then. */
class PressReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val call = PersistableBundle()
        call.putString("tag", intent.data?.schemeSpecificPart ?: return)
        when (intent.action) {
            ANSWER -> {
                val typed = RemoteInput.getResultsFromIntent(intent) ?: return
                val text = typed.getCharSequence(TEXT) ?: return
                call.putString("what", "answer")
                call.putString("text", text.toString())
                call.putString("isEncrypted", "${intent.data?.fragment == ENCRYPTED}")
            }
            MARK_READ -> call.putString("what", "markRead")
            else -> return
        }
        // Each has a job of its own, so that a second answer does not replace the first.
        context.runInBackground(Random.nextInt(FIRST_PRESS, Int.MAX_VALUE), call)
    }
}
