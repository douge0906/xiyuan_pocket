package icu.wxxydouge.wxxy_pocket.widget

import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import icu.wxxydouge.wxxy_pocket.R
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.time.LocalDateTime
import java.time.ZoneId

internal data class WeatherWindow(val brief: Boolean, val rain: Boolean) {
    val active get() = brief || rain

    companion object {
        fun due(now: LocalDateTime, options: Map<String, *>, lastDay: String?, lastRain: Long): WeatherWindow {
            val hour = (options["hour"] as? Int ?: 7).coerceIn(7, 10)
            val awake = now.hour in 7..21
            val elapsed = now.atZone(ZoneId.of("Asia/Shanghai")).toEpochSecond() - lastRain
            return WeatherWindow(
                options["brief"] == 1 && now.hour in hour..(hour + 1) && now.toLocalDate().toString() != lastDay,
                options["notifyRain"] == 1 && awake && elapsed >= 4 * 3600
            )
        }
    }
}

class WeatherJob : JobService() {
    companion object {
        private const val ID = 734810
        private const val CHANNEL = "campus_weather_v1"
        private val zone = ZoneId.of("Asia/Shanghai")

        private fun prefs(c: Context) = c.getSharedPreferences("weather_options", Context.MODE_PRIVATE)

        private fun allowed(c: Context): Boolean {
            if (!NotificationManagerCompat.from(c).areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT >= 26) {
                val nm = c.getSystemService(NotificationManager::class.java)
                if (nm.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
            }
            return true
        }

        fun bind(c: Context, messenger: BinaryMessenger) {
            MethodChannel(messenger, "xiyuan/weather").setMethodCallHandler { call, result ->
                when (call.method) {
                    "read" -> result.success(prefs(c).all)
                    "allowed" -> result.success(allowed(c))
                    "save" -> {
                        val settings = call.arguments as Map<*, *>
                        val store = prefs(c)
                        val enabled = settings["brief"] == 1 || settings["notifyRain"] == 1
                        val starting = listOf("brief", "notifyRain").any {
                            settings[it] == 1 && store.getInt(it, 0) != 1
                        }
                        val stopping = listOf("brief", "notifyRain").any {
                            settings[it] != 1 && store.getInt(it, 0) == 1
                        }
                        if (starting && !allowed(c)) {
                            result.error("blocked", null, null)
                            return@setMethodCallHandler
                        }
                        val jobs = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as JobScheduler
                        if (enabled && jobs.allPendingJobs.none { it.id == ID }) {
                            val job = JobInfo.Builder(ID, ComponentName(c, WeatherJob::class.java))
                                .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                                .setPeriodic(20 * 60 * 1000L)
                                .setPersisted(true)
                                .build()
                            if (jobs.schedule(job) != JobScheduler.RESULT_SUCCESS) {
                                result.error("schedule", null, null)
                                return@setMethodCallHandler
                            }
                        }
                        val editor = store.edit()
                        for ((k, v) in settings) editor.putInt(k as String, v as Int)
                        editor.apply()
                        if (!enabled) jobs.cancel(ID)
                        if (stopping) {
                            NotificationManagerCompat.from(c).cancel("weather", ID)
                        }
                        runCatching { WeatherWidgetProvider().render(c) }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private val history by lazy { getSharedPreferences("weather_delivery", MODE_PRIVATE) }
    private fun due(now: LocalDateTime) = WeatherWindow.due(now, prefs(this).all,
        history.getString("day", null), history.getLong("rain", 0))
    private var current: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (!due(LocalDateTime.now(zone)).active || !allowed(this)) return false
        current = params
        Thread {
            val raw = runCatching { WeatherWidgetProvider.download() }.getOrNull()
            Handler(Looper.getMainLooper()).post {
                if (current !== params) return@post
                current = null
                try {
                    if (raw != null && allowed(this)) runCatching { deliver(raw, LocalDateTime.now(zone)) }
                } finally {
                    jobFinished(params, false)
                }
            }
        }.start()
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        current = null
        return false
    }

    @SuppressLint("MissingPermission")
    private fun deliver(raw: String, now: LocalDateTime) {
        // Re-evaluate after downloading in case the user opted out or the window closed.
        val due = due(now)
        if (!due.active || org.json.JSONObject(raw).optBoolean("stale")) return
        val w = CampusWeather.parse(raw, now)
        if (w.time.isBefore(now.minusMinutes(30)) || w.time.toLocalDate() != now.toLocalDate()) return
        val rain = w.rainSoon?.takeIf { due.rain }
        if (!due.brief && rain == null) return
        val text = listOfNotNull(rain, if (due.brief) w.degrees + "  " + w.summary else null,
            w.credit).joinToString(" · ")
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "校园天气", NotificationManager.IMPORTANCE_DEFAULT))
        }
        val notification = NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_weather_notice)
            .setContentTitle(if (rain != null) "无锡学院 · 降水提醒" else "无锡学院 · 每日天气")
            .setContentText(text)
            .setStyle(NotificationCompat.BigTextStyle().bigText(text))
            .setContentIntent(LaunchIntents.weather(this))
            .apply {
                if (w.linked) addAction(R.drawable.ic_weather_notice, "数据来源",
                    CampusWeather.attributionIntent(this@WeatherJob))
            }
            .setAutoCancel(true)
            .setTimeoutAfter(if (rain != null) 3600000L else 7200000L)
            .build()
        NotificationManagerCompat.from(this).notify("weather", ID, notification)
        val edit = history.edit()
        if (due.brief) edit.putString("day", now.toLocalDate().toString())
        if (rain != null) edit.putLong("rain", now.atZone(zone).toEpochSecond())
        edit.apply()
    }
}
