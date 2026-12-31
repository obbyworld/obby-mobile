package world.obby.mobile

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.PersistableBundle
import io.flutter.plugin.common.MethodChannel
import kotlin.random.Random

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
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        if (jobs.schedule(job.setExpedited(true).build()) == JobScheduler.RESULT_SUCCESS) return
        // We used up what the system gives each app for a day, so this one can wait.
        job.setExpedited(false)
    }
    jobs.schedule(job.build())
}

class BackgroundJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val press = params.extras
        RunningApp.withoutWindow(applicationContext)
            .invokeMethod(
                "press",
                mapOf(
                    "id" to press.getString("id"),
                    "about" to press.getString("about"),
                    "pressedMs" to press.getLong("pressedMs"),
                    "answer" to press.getString("answer"),
                ),
                object : MethodChannel.Result {
                    override fun success(result: Any?) = jobFinished(params, result == false)

                    // An answer may have left before the error, so we never repeat it.
                    override fun error(code: String, message: String?, details: Any?) =
                        jobFinished(params, false)

                    override fun notImplemented() = jobFinished(params, false)
                },
            )
        return true
    }

    // Dart goes on for a moment and keeps an answer it cannot send. A second run would repeat it.
    override fun onStopJob(params: JobParameters) = params.extras.getString("answer") == null
}
