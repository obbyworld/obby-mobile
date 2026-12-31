package world.obby.mobile

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.os.Bundle
import android.os.PersistableBundle
import android.view.WindowManager.LayoutParams.FLAG_SECURE
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val links = LinkStream()

    // The system starts an activity again with the intent it had before.
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) links.take(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        links.take(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        EventChannel(messenger, "world.obby.mobile/links").setStreamHandler(links)
        MethodChannel(messenger, "world.obby.mobile/privacy")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copyPrivately" -> {
                        copyPrivately(call.arguments as String)
                        result.success(null)
                    }
                    "hideFromCapture" -> {
                        hideFromCapture(call.arguments as Boolean)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun hideFromCapture(isHidden: Boolean) {
        window.setFlags(if (isHidden) FLAG_SECURE else 0, FLAG_SECURE)
    }

    private fun copyPrivately(text: String) {
        val clip = ClipData.newPlainText("", text)
        clip.description.extras = PersistableBundle().apply {
            putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
        }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }
}
