package world.obby.mobile

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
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
import java.util.UUID

private const val CHANNEL = "messages"
private const val ID = 1
const val MAY_NOTIFY = 2
private const val OPEN = "world.obby.mobile.OPEN_CHAT"
private const val ANSWER = "world.obby.mobile.ANSWER"
private const val MARK_READ = "world.obby.mobile.MARK_READ"
private const val TEXT = "text"
private const val ABOUT = "about"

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
                    "shown" ->
                        return@setMethodCallHandler result.success(
                            shown().mapNotNull { it.notification.extras.getString(ABOUT) }
                        )
                    "isAllowed" ->
                        return@setMethodCallHandler result.success(
                            manager.areNotificationsEnabled()
                        )
                    "nameOfApp" ->
                        return@setMethodCallHandler result.success(
                            nameOfApp(call.arguments as String)
                        )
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

    private fun shown() = manager.activeNotifications.filter { it.id == ID }

    private fun show(call: MethodCall) {
        fun text(name: String): String? = call.argument<String>(name)
        fun has(name: String) = call.argument<Boolean>(name)!!
        val tag = text("tag")!!
        if (!has("isNews") && shown().none { it.tag == tag }) return
        createChannel(text("kind")!!)
        val style =
            NotificationCompat.MessagingStyle(person(text("me")!!))
                .setConversationTitle(text("channel"))
                .setGroupConversation(text("channel") != null)
        for (message in call.argument<List<Map<String, Any?>>>("messages")!!) {
            // Nobody stands for the reader.
            val sender = (message["sender"] as String?)?.let(::person)
            style.addMessage(message["text"] as String, message["timeMs"] as Long, sender)
        }
        text("note")?.let {
            val app = context.applicationInfo.loadLabel(context.packageManager)
            style.addMessage(it, System.currentTimeMillis(), person(app))
        }
        fun builder() =
            NotificationCompat.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.ic_notification)
                .setSubText(text("network"))
        val notification =
            builder()
                .setStyle(style)
                .addExtras(Bundle().apply { putString(ABOUT, text("about")) })
                .setCategory(NotificationCompat.CATEGORY_MESSAGE)
                .setPriority(NotificationCompat.PRIORITY_HIGH)
                .setDefaults(NotificationCompat.DEFAULT_ALL)
                .setWhen(style.messages.last().timestamp)
                .setOnlyAlertOnce(!has("makesSound"))
                .setSilent(has("isNews") && !has("makesSound"))
                .setAutoCancel(true)
                .setContentIntent(opening(tag))
                .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(builder().setContentTitle(text("hidden")).build())
        if (has("canAnswer")) {
            val label = text("answer")!!
            notification.addAction(
                button(ANSWER, label, tag, text("about")!!)
                    .addRemoteInput(RemoteInput.Builder(TEXT).setLabel(label).build())
                    .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
                    .setAllowGeneratedReplies(false)
                    .setAuthenticationRequired(true)
                    .build()
            )
        }
        notification.addAction(
            button(MARK_READ, text("markRead")!!, tag, text("about")!!)
                .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
                .setAuthenticationRequired(has("isEncrypted"))
                .build()
        )
        try {
            manager.notify(tag, ID, notification.build())
        } catch (_: SecurityException) {
            // The reader took the permission back.
        }
    }

    private fun person(name: CharSequence) = Person.Builder().setName(name).setKey("$name").build()

    /** The address tells the intents of two chats apart, which Android takes for one otherwise. */
    private fun intent(action: String, tag: String, target: Class<*>) =
        Intent(action, Uri.fromParts("chat", tag, null), context, target)

    private fun opening(tag: String) =
        PendingIntent.getActivity(
            context,
            0,
            intent(OPEN, tag, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE,
        )

    private fun button(
        action: String,
        label: String,
        tag: String,
        about: String,
    ): NotificationCompat.Action.Builder {
        // The system writes the answer into this one.
        val canChange =
            when {
                action != ANSWER -> PendingIntent.FLAG_IMMUTABLE
                Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> PendingIntent.FLAG_MUTABLE
                else -> 0
            }
        val press = intent(action, tag, PressReceiver::class.java).putExtra(ABOUT, about)
        val flags = canChange or PendingIntent.FLAG_UPDATE_CURRENT
        return NotificationCompat.Action.Builder(
                0,
                label,
                PendingIntent.getBroadcast(context, 0, press, flags),
            )
            .setShowsUserInterface(false)
    }

    private fun nameOfApp(name: String): String? {
        if (name == context.packageName) return null
        val apps = context.packageManager
        return try {
            apps.getApplicationLabel(apps.getApplicationInfo(name, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            name
        }
    }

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
        val answer = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(TEXT)?.toString()
        if (intent.action == ANSWER && answer == null) return
        val press = PersistableBundle()
        press.putString("id", UUID.randomUUID().toString())
        press.putString("about", intent.getStringExtra(ABOUT))
        press.putLong("pressedMs", System.currentTimeMillis())
        press.putString("answer", answer)
        context.runInBackground(press)
    }
}
