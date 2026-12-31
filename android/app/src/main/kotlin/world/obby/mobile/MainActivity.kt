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
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private companion object {
        var isHidden = false
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine =
        RunningApp.engine(applicationContext, flutterEngineFlags.toTypedArray())

    // The system starts an activity again with the intent it had before.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyHiding()
        RunningApp.smallWindow.attach(this)
        RunningApp.ongoingCall.attach(this)
        RunningApp.chatNotifications.attach(this)
        if (savedInstanceState == null) open(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    private fun open(intent: Intent) {
        RunningApp.links.take(intent)
        RunningApp.pressedChats.take(intent)
        RunningApp.received.take(intent)
    }

    override fun onDestroy() {
        RunningApp.smallWindow.detach(this)
        RunningApp.ongoingCall.detach(this)
        RunningApp.chatNotifications.detach(this)
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        RunningApp.ongoingCall.onPermission()
        if (requestCode == MAY_NOTIFY) RunningApp.chatNotifications.onAnswer()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        RunningApp.smallWindow.leaveApp()
    }

    override fun onPictureInPictureModeChanged(isSmall: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isSmall, newConfig)
        RunningApp.smallWindow.changed(isSmall)
        // A window that gets large again is visible at this point, and a closed one is not.
        if (!isSmall && lifecycle.currentState == Lifecycle.State.CREATED) {
            RunningApp.smallWindow.closed()
        }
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
