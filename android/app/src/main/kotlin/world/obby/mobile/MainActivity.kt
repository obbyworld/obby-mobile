package world.obby.mobile

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.provider.Settings
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    // Android closes a window and lets the process live, so we have to show the same
    // running app in the next window. A second one would connect to every server again.
    private companion object {
        var engine: FlutterEngine? = null
        val links = LinkStream { if (it.action == Intent.ACTION_VIEW) it.dataString else null }
        val pressedChats = LinkStream(::chatIn)
        var isHidden = false
        lateinit var smallWindow: SmallWindow
        lateinit var received: ReceivedFiles
        lateinit var ongoingCall: OngoingCall
        lateinit var chatNotifications: ChatNotifications
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine =
        engine ?: FlutterEngine(applicationContext, flutterEngineFlags.toTypedArray()).also {
            EventChannel(it.dartExecutor.binaryMessenger, "world.obby.mobile/links")
                .setStreamHandler(links)
            EventChannel(it.dartExecutor.binaryMessenger, "world.obby.mobile/pressed_chats")
                .setStreamHandler(pressedChats)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                Downloads(applicationContext, it.dartExecutor.binaryMessenger)
            }
            Pictures(it.dartExecutor.binaryMessenger)
            received = ReceivedFiles(applicationContext, it.dartExecutor.binaryMessenger)
            PlayingNow(applicationContext, it.dartExecutor.binaryMessenger)
            ongoingCall = OngoingCall(applicationContext, it.dartExecutor.binaryMessenger)
            chatNotifications =
                ChatNotifications(applicationContext, it.dartExecutor.binaryMessenger)
            smallWindow = SmallWindow(it.dartExecutor.binaryMessenger)
            engine = it
        }

    // The system starts an activity again with the intent it had before.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyHiding()
        smallWindow.attach(this)
        ongoingCall.attach(this)
        chatNotifications.attach(this)
        if (savedInstanceState == null) open(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    private fun open(intent: Intent) {
        links.take(intent)
        pressedChats.take(intent)
        received.take(intent)
    }

    override fun onDestroy() {
        smallWindow.detach(this)
        ongoingCall.detach(this)
        chatNotifications.detach(this)
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        ongoingCall.onPermission()
        if (requestCode == MAY_NOTIFY) chatNotifications.onAnswer()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        smallWindow.leaveApp()
    }

    override fun onPictureInPictureModeChanged(isSmall: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isSmall, newConfig)
        smallWindow.changed(isSmall)
        // A window that gets large again is visible at this point, and a closed one is not.
        if (!isSmall && lifecycle.currentState == Lifecycle.State.CREATED) smallWindow.closed()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "world.obby.mobile/language")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "choose" -> {
                        startActivity(languageSettings())
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(messenger, "world.obby.mobile/privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "confirmsCopies" ->
                        result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                    "copyPicture" -> {
                        copyPicture(call.arguments as String)
                        result.success(null)
                    }
                    "needsCopiedPicture" -> result.success(needsCopiedPicture())
                    "copyPrivately" -> {
                        copyPrivately(call.arguments as String)
                        result.success(null)
                    }
                    "hideFromCapture" -> {
                        isHidden = call.arguments as Boolean
                        applyHiding()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Before Android 13 there is one language for all apps.
    private fun languageSettings() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(Settings.ACTION_APP_LOCALE_SETTINGS, Uri.fromParts("package", packageName, null))
        } else {
            Intent(Settings.ACTION_LOCALE_SETTINGS)
        }

    private fun applyHiding() {
        window.setFlags(if (isHidden) FLAG_SECURE else 0, FLAG_SECURE)
    }

    private fun copyPicture(path: String) {
        val name = "$packageName.clipboard"
        val picture = FileProvider.getUriForFile(this, name, File(path))
        getSystemService(ClipboardManager::class.java)
            .setPrimaryClip(ClipData.newUri(contentResolver, name, picture))
    }

    // Android tells only the app in front what is on the clipboard.
    private fun needsCopiedPicture(): Boolean {
        val clip = getSystemService(ClipboardManager::class.java).primaryClipDescription
        return !hasWindowFocus() || clip?.label?.toString() == "$packageName.clipboard"
    }

    private fun copyPrivately(text: String) {
        val clip = ClipData.newPlainText("", text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }
}
