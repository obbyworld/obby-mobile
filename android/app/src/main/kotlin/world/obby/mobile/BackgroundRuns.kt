package world.obby.mobile

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Asks the system for a while with network, which an app without a window does not have. With the
 * same [id] it takes the place of the one before.
 */
fun Context.runInBackground(id: Int, call: PersistableBundle) {
    val jobs = getSystemService(JobScheduler::class.java)
    val job =
        JobInfo.Builder(id, ComponentName(this, BackgroundJob::class.java))
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setExtras(call)
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (jobs.schedule(job.setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return
        // We used up what the system gives each app for a day, so this one can wait.
        job.setExpedited(false)
    }
    jobs.schedule(job.build())
}

class BackgroundJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        RunningApp.startWithoutWindow(applicationContext)
        RunningApp.backgroundRuns.run(params.extras) { isDone -> jobFinished(params, !isDone) }
        return true
    }

    // Dart goes on for a moment and keeps an answer it cannot send. A second run would repeat it.
    override fun onStopJob(params: JobParameters) = params.extras.getString("what") != "answer"
}

/** Hands Dart what to do. It waits here until Dart has started. */
class BackgroundRuns(messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "world.obby.mobile/background")
    private val waiting = mutableListOf<() -> Unit>()
    private var isReady = false

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "ready") return@setMethodCallHandler result.notImplemented()
            isReady = true
            result.success(null)
            waiting.forEach { it() }
            waiting.clear()
        }
    }

    fun run(call: PersistableBundle, onEnd: (isDone: Boolean) -> Unit) {
        val arguments = call.keySet().associateWith { call.getString(it) }
        val start = {
            channel.invokeMethod(
                "run",
                arguments,
                object : MethodChannel.Result {
                    override fun success(result: Any?) = onEnd(result == true)

                    override fun error(code: String, message: String?, details: Any?) =
                        onEnd(false)

                    override fun notImplemented() = onEnd(false)
                },
            )
        }
        if (isReady) start() else waiting.add(start)
    }
}
