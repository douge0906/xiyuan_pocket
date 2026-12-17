package icu.wxxydouge.wxxy_pocket.widget

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import icu.wxxydouge.wxxy_pocket.R
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt

internal data class CampusWeather(
    val time: LocalDateTime, val degrees: String, val summary: String,
    val tip: String, val hourly: String, val daily: String, val credit: String,
    val rainSoon: String?, val linked: Boolean
) {
    companion object {
        const val ATTRIBUTION = "https://developer.qweather.com/attribution.html"

        fun attributionIntent(c: Context): PendingIntent {
            val view = Intent(Intent.ACTION_VIEW, android.net.Uri.parse(ATTRIBUTION))
            return PendingIntent.getActivity(c, 1006, view, PendingIntent.FLAG_IMMUTABLE)
        }

        private fun description(code: Int) = when (code) {
            0 -> "晴"
            1, 2 -> "多云"
            3 -> "阴"
            45, 48 -> "雾"
            in 51..67, in 80..82 -> "雨"
            in 71..77, 85, 86 -> "雪"
            in 95..99 -> "雷雨"
            else -> "校区天气"
        }

        fun parse(json: String, now: LocalDateTime, showRain: Boolean = true, showWind: Boolean = true): CampusWeather {
            val data = JSONObject(json)
            val cur = data.getJSONObject("current")
            val at = LocalDateTime.parse(cur.getString("time"))
            require(!at.isAfter(now.plusMinutes(5)) && at.isAfter(now.minusHours(1)))
            val day = data.getJSONObject("daily")
            val dates = day.getJSONArray("time")
            val today = (0 until dates.length()).firstOrNull { dates.getString(it) == now.toLocalDate().toString() }
            fun range(i: Int): String {
                val lo = day.getJSONArray("temperature_2m_min").optDouble(i)
                val hi = day.getJSONArray("temperature_2m_max").optDouble(i)
                return if (lo.isFinite() && hi.isFinite()) "${lo.roundToInt()}~${hi.roundToInt()}°" else "—"
            }
            val daily = if (today == null) "" else (today+1 until dates.length()).take(3).joinToString("   ") {
                dates.getString(it).takeLast(2) + "日 " + range(it)
            }
            val h = data.getJSONObject("hourly")
            val times = h.getJSONArray("time")
            val hourly = (0 until times.length()).filter {
                LocalDateTime.parse(times.getString(it)).isAfter(now)
            }.take(3).joinToString("   ") {
                val t = h.getJSONArray("temperature_2m").optDouble(it)
                times.getString(it).substring(11,13) + "时 " + if (t.isFinite()) "${t.roundToInt()}°" else "—"
            }
            val step = data.optInt("step", 15)
            val rain = data.optJSONArray("rain")
            val start = data.optString("rainTime", "")
            val wet = if (rain != null && start.isNotBlank() &&
                !LocalDateTime.parse(start).isAfter(now.plusMinutes(5)) &&
                LocalDateTime.parse(start).isAfter(now.minusMinutes(if (step == 5) 15 else 30))) {
                val points = (0 until rain.length()).map { rain.getJSONObject(it) }
                points.withIndex().firstOrNull { (i, it) ->
                    val time = LocalDateTime.parse(it.getString("time"))
                    time.plusMinutes(step.toLong()).isAfter(now) && time.isBefore(now.plusHours(2)) &&
                        (it.optDouble("mm") >= 0.2 || (it.optDouble("mm") > 0 &&
                            points.getOrNull(i + 1)?.let { next ->
                                next.optDouble("mm") > 0 &&
                                    LocalDateTime.parse(next.getString("time")) == time.plusMinutes(step.toLong())
                            } == true))
                }?.value
            } else null
            val wind = cur.getDouble("wind_speed_10m").roundToInt()
            val rainText = wet?.let {
                val time = LocalDateTime.parse(it.getString("time"))
                val whenText = if (time.isBefore(now)) "当前时段" else it.getString("time").takeLast(5) + " 前后"
                whenText + if (it.optString("type") == "snow") "可能下雪，注意路滑" else "可能有降水，带好伞"
            }
            val soon = rainText?.takeIf {
                !data.optBoolean("stale") && LocalDateTime.parse(wet.getString("time")).isBefore(now.plusHours(1))
            }
            val tip = when {
                data.optBoolean("stale") -> "上次预报 · 点右上角更新"
                showRain && rainText != null -> rainText
                showWind && wind >= 25 -> "风大，步行留意落枝 · ${wind} km/h"
                else -> "湿度 ${cur.getInt("relative_humidity_2m")}%   风速 ${wind} km/h"
            }
            val condition = description(cur.getInt("weather_code"))
            val feel = cur.getDouble("apparent_temperature").roundToInt()
            val credit = data.optJSONArray("credits")
            val refs = (0 until (credit?.length() ?: 0)).map { credit!!.getString(it) }
            val provider = when {
                data.getString("source") == "Open-Meteo" -> "Open-Meteo（备用）"
                data.optString("sourceMode") == "hourly" -> "和风天气（逐时估算）"
                else -> data.getString("source")
            }
            val source = (listOf(provider) + refs.filterNot {
                it in setOf(ATTRIBUTION, "QWeather", "QWeather Developers License")
            }).joinToString(" · ")
            return CampusWeather(at, "${cur.getDouble("temperature_2m").roundToInt()}°",
                "$condition · 体感 $feel°   " + (today?.let { range(it) } ?: ""), tip, hourly, daily, source, soon, ATTRIBUTION in refs)
        }
    }
}

class WeatherWidgetProvider : AppWidgetProvider() {
    companion object {
        private const val REFRESH = "icu.wxxydouge.wxxy_pocket.WEATHER_REFRESH"
        private const val TREND = "icu.wxxydouge.wxxy_pocket.WEATHER_TREND"
        private val busy = AtomicBoolean()
        @Volatile private var last = -10000L
        private val zone = ZoneId.of("Asia/Shanghai")

        internal fun download(): String {
            val conn = URL("https://con.wxxydouge.icu/api/v2/weather/campus").openConnection() as HttpURLConnection
            try {
                conn.connectTimeout = 3000
                conn.readTimeout = 3500
                conn.instanceFollowRedirects = false
                check(conn.responseCode == 200)
                return conn.inputStream.bufferedReader().use { it.readText() }
            } finally {
                conn.disconnect()
            }
        }
    }

    private fun prefs(c: Context) = c.getSharedPreferences("campus_weather", Context.MODE_PRIVATE)
    private fun action(c: Context, name: String, id: Int): PendingIntent {
        val intent = Intent(c, WeatherWidgetProvider::class.java).setAction(name).putExtra("id", id)
        return PendingIntent.getBroadcast(c, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getIntExtra("id", -1)
        when (intent.action) {
            REFRESH -> update(context)
            TREND -> {
                val p = prefs(context)
                p.edit().putBoolean("days$id", !p.getBoolean("days$id", false)).apply()
                render(context)
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        prefs(context).edit().apply { ids.forEach { remove("days$it") } }.apply()
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = update(context)
    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, opts: Bundle) {
        render(context)
    }

    private fun update(c: Context) {
        if (SystemClock.elapsedRealtime() - last < 10000 || !busy.compareAndSet(false, true)) {
            render(c)
            return
        }
        last = SystemClock.elapsedRealtime()
        val pending = goAsync()
        val app = c.applicationContext
        Thread {
            try {
                render(app)
                val raw = download()
                CampusWeather.parse(raw, LocalDateTime.now(zone))
                prefs(app).edit().putString("json", raw).putBoolean("offline", false).apply()
            } catch (_: Exception) {
                prefs(app).edit().putBoolean("offline", true).apply()
            } finally {
                busy.set(false)
                try { render(app) } finally { pending?.finish() }
            }
        }.start()
    }

    internal fun render(c: Context) {
        val p = prefs(c)
        val manager = AppWidgetManager.getInstance(c)
        val now = LocalDateTime.now(zone)
        val options = c.getSharedPreferences("weather_options", Context.MODE_PRIVATE)
        val w = runCatching {
            CampusWeather.parse(p.getString("json", "")!!, now,
                options.getInt("rain", 1) == 1, options.getInt("wind", 1) == 1)
        }.getOrNull()
        val ids = manager.getAppWidgetIds(ComponentName(c, WeatherWidgetProvider::class.java))
        for (id in ids) {
            val height = manager.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 140)
            val compact = height in 1..128
            val days = p.getBoolean("days$id", false)
            val label = when {
                busy.get() -> "更新中…"
                w == null -> "↻  重试"
                else -> "↻  " + w.time.toLocalTime().truncatedTo(ChronoUnit.MINUTES).toString()
            }
            val rv = RemoteViews(c.packageName, R.layout.widget_weather)
            rv.setOnClickPendingIntent(R.id.wx_surface, LaunchIntents.weather(c))
            rv.setOnClickPendingIntent(R.id.wx_refresh, action(c, REFRESH, id))
            rv.setOnClickPendingIntent(R.id.wx_trend, action(c, TREND, id))
            rv.setTextViewText(R.id.wx_refresh, label)
            rv.setTextViewText(R.id.wx_temp, w?.degrees ?: "—°")
            rv.setTextViewText(R.id.wx_summary, w?.summary ?: "等待校区天气")
            rv.setTextViewText(R.id.wx_tip, when {
                w == null -> if (busy.get()) "正在获取天气" else "未获得近期数据，点右上角重试"
                p.getBoolean("offline", false) -> "离线缓存 · 降水信息暂不可用"
                else -> w.tip
            })
            rv.setTextViewText(R.id.wx_source, if (w == null) "校园天气" else
                "来源 · " + w.credit + if (w.linked) " ↗" else "")
            rv.setOnClickPendingIntent(R.id.wx_source,
                if (w?.linked == true) CampusWeather.attributionIntent(c) else LaunchIntents.weather(c))
            rv.setViewVisibility(R.id.wx_trend, if (compact || w == null) View.GONE else View.VISIBLE)
            rv.setTextViewText(R.id.wx_trend, "⇄  " + if (days) w?.daily.orEmpty() else w?.hourly.orEmpty())
            manager.updateAppWidget(id, WidgetPresentation.apply(c, rv, R.id.wx_surface, "weather"))
        }
    }
}
