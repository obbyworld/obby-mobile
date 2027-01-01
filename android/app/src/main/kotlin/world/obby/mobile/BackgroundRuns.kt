package world.obby.mobile

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.PowerManager
import io.flutter.plugin.common.MethodChannel
import kotlin.random.Random
import org.unifiedpush.android.connector.data.PushMessage
import org.unifiedpush.flutter.connector.UnifiedPushService

private const val TRIES = "tries"
private const val MOST_TRIES = 3
private const val LONGEST_PUSH_MS = 30_000L

/**
 * Asks the system for a while with network, which an app without a window does not have. Each
 * [press] has a job of its own, so that a second one does not replace the first.
 */
fun Context.runInBackground(press: PersistableBundle) {
    val jobs = getSystemService(JobScheduler::class.java)
    val job =
        JobInfo.Builder(Random.nextInt(), ComponentName(this, BackgroundJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setExtras(press)
    val tries = press.getInt(TRIES)
    if (tries > 0) {
        job.setMinimumLatency(tries * 30_000L)
    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (jobs.schedule(job.setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return
        // We used up what the system gives each app for a day, so this one can wait.
        job.setExpedited(false)
    }
    jobs.schedule(job.build())
}

/** Starts the app when it does not run. [onEnd] gets null when Dart failed. */
fun Context.askDart(
    what: String,
    about: Map<String, Any?> = emptyMap(),
    onEnd: (Any?) -> Unit = {},
) {
    val messenger = RunningApp.withoutWindow(this).dartExecutor.binaryMessenger
    val channel = MethodChannel(messenger, "world.obby.mobile/$what")
    // What we send waits until Dart listens.
    channel.resizeChannelBuffer(20)
    channel.invokeMethod(
        what,
        about,
        object : MethodChannel.Result {
            override fun success(result: Any?) = onEnd(result)

            override fun error(code: String, message: String?, details: Any?) = onEnd(null)

            override fun notImplemented() = onEnd(null)
        },
    )
}

class BackgroundJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val press = params.extras
        applicationContext.askDart(
            "press",
            mapOf(
                "id" to press.getString("id"),
                "about" to press.getString("about"),
                "pressedMs" to press.getLong("pressedMs"),
                "answer" to press.getString("answer"),
            ),
        ) { answer ->
            // An answer may have left before an error, so we never repeat it.
            finish(params, isDone = answer != false)
        }
        return true
    }

    private fun finish(params: JobParameters, isDone: Boolean) {
        jobFinished(params, false)
        // Dart goes on after the system stopped us, and then the second run has nothing to do.
        applicationContext.getSystemService(JobScheduler::class.java).cancel(params.jobId)
        val tries = params.extras.getInt(TRIES) + 1
        if (isDone || tries == MOST_TRIES) return
        params.extras.putInt(TRIES, tries)
        applicationContext.runInBackground(params.extras)
    }

    // The app can end before Dart is done. Dart knows the press by its id and does nothing twice.
    override fun onStopJob(params: JobParameters) = true
}

/** Hands a push to the app of this process, and starts it when it does not run. */
class PushEvents : UnifiedPushService() {
    private lateinit var starting: PowerManager.WakeLock

    override fun getEngine(context: Context) = RunningApp.withoutWindow(context.applicationContext)

    // The connector lets the phone sleep once it asked for this service.
    override fun onCreate() {
        starting = stayAwake()
        super.onCreate()
    }

    override fun onDestroy() {
        starting.release()
        super.onDestroy()
    }

    override fun onMessage(message: PushMessage, instance: String) {
        val awake = stayAwake()
        starting.release()
        val push =
            mapOf(
                "server" to instance,
                "content" to message.content,
                "isDecrypted" to message.decrypted,
            )
        // The connector calls us on a thread of its own, and Flutter wants the main one.
        Handler(Looper.getMainLooper()).post {
            applicationContext.askDart("push", push) { awake.release() }
        }
    }

    private fun stayAwake() =
        getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "world.obby.mobile:push")
            .apply {
                // The time can be over before we let go of it.
                setReferenceCounted(false)
                acquire(LONGEST_PUSH_MS)
            }
}
