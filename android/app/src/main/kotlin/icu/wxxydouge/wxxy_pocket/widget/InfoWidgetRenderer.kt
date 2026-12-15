package icu.wxxydouge.wxxy_pocket.widget

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.res.Configuration
import android.util.TypedValue
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import icu.wxxydouge.wxxy_pocket.R
import org.json.JSONObject
import java.util.Locale

/**
 * 信息型小组件：考试倒计时 / 校园卡余额。
 *
 * 数据由 Flutter 侧写入 home_widget 的共享存储，key 分别为
 * `widget_exam_data` / `widget_card_data`。均为本地缓存，不在小组件里发网络请求。
 */
object InfoWidgetRenderer {

    enum class Kind { EXAM, CARD }

    private const val EXAM_KEY = "widget_exam_data"
    private const val CARD_KEY = "widget_card_data"

    fun updateAll(context: Context, kind: Kind) {
        val manager = AppWidgetManager.getInstance(context)
        val cls = when (kind) {
            Kind.EXAM -> ExamWidgetProvider::class.java
            Kind.CARD -> CardWidgetProvider::class.java
        }
        val ids = manager.getAppWidgetIds(ComponentName(context, cls))
        if (ids.isEmpty()) {
            // 2026-11-05（用户 m24210）：**「桌面没装」必须留证据**。
            // 原来这里直接 return，自检页只会显示「已装组件：无」，无法区分
            // 「用户没添加」与「渲染整份被丢」。记一条 0/0。
            WidgetDiagnostics.recordApplied(context, if (kind == Kind.EXAM) "EXAM" else "CARD", 0, 0)
            return
        }
        val key = if (kind == Kind.EXAM) EXAM_KEY else CARD_KEY
        val raw = HomeWidgetPlugin.getData(context).getString(key, null)
        val json = try {
            raw?.let { JSONObject(it) }
        } catch (_: Exception) {
            null
        }
        var applied = 0
        for (id in ids) {
            // 2026-11-04（用户 m20455 #7）：逐 id 兜底，见 TodayWidgetRenderer 同处注释。
            try {
                manager.updateAppWidget(id, WidgetPresentation.apply(context, build(context, json, kind), R.id.info_root, if (kind == Kind.EXAM) "exam" else "card"))
                applied++
            } catch (t: Throwable) {
                WidgetDiagnostics.recordError(context, "info.updateAppWidget($kind, id=$id)", t)
            }
        }
        WidgetDiagnostics.recordApplied(context, if (kind == Kind.EXAM) "EXAM" else "CARD", applied, ids.size)
        if (kind == Kind.EXAM) TodayWidgetRenderer.scheduleAlarmIfAny(context)
    }

    fun isInstalled(context: Context, kind: Kind): Boolean {
        val manager = AppWidgetManager.getInstance(context)
        val cls = if (kind == Kind.EXAM) {
            ExamWidgetProvider::class.java
        } else {
            CardWidgetProvider::class.java
        }
        return manager.getAppWidgetIds(ComponentName(context, cls)).isNotEmpty()
    }

    private fun entries(root: JSONObject?): List<JSONObject> {
        if (root == null || !root.optBoolean("hasExam")) return emptyList()
        val following = root.optJSONArray("following")
        return listOf(root) + (0 until (following?.length() ?: 0)).mapNotNull {
            following?.optJSONObject(it)
        }
    }

    private fun rank(exam: JSONObject, now: Long): Int {
        val start = exam.optLong("startsAt")
        if (start == 0L) return 3
        if (start > now) return 1
        return if (exam.optLong("endsAt") > now) 0 else 2
    }

    internal fun nextExam(root: JSONObject?, now: Long = System.currentTimeMillis()): Pair<JSONObject, Int>? =
        entries(root).mapNotNull { exam ->
            val days = CountdownWidgetRenderer.daysFromToday(exam.optString("date"))
                ?: exam.optInt("daysLeft", 0)
            val end = exam.optLong("endsAt")
            if (end > 0 && end <= now) return@mapNotNull null
            if (days < 0 && rank(exam, now) != 0) return@mapNotNull null
            exam to days.coerceAtLeast(0)
        }.minWithOrNull(compareBy({ it.second }, { rank(it.first, now) },
            { it.first.optLong("startsAt", Long.MAX_VALUE) }))

    internal fun nextBoundary(context: Context): Long? {
        if (!isInstalled(context, Kind.EXAM)) return null
        val raw = HomeWidgetPlugin.getData(context).getString(EXAM_KEY, null) ?: return null
        val exams = entries(runCatching { JSONObject(raw) }.getOrNull())
        if (exams.isEmpty()) return null
        val now = System.currentTimeMillis()
        val midnight = java.util.Calendar.getInstance().apply {
            add(java.util.Calendar.DATE, 1)
            set(java.util.Calendar.HOUR_OF_DAY, 0)
            set(java.util.Calendar.MINUTE, 0)
            set(java.util.Calendar.SECOND, 0)
            set(java.util.Calendar.MILLISECOND, 0)
        }.timeInMillis
        return exams.flatMap { listOf(it.optLong("startsAt"), it.optLong("endsAt")) }
            .filter { it > now }.minOrNull()?.coerceAtMost(midnight) ?: midnight
    }

    private fun build(context: Context, root: JSONObject?, kind: Kind): RemoteViews {
        val layout = if (kind == Kind.EXAM) R.layout.widget_exam else R.layout.widget_card
        val views = RemoteViews(context.packageName, layout)
        val dark = useDark(context, root)
        // 2026-11-04 晚：皮肤是增强项，抛了不能连累文字。
        // 原来这行排在所有 setTextViewText 之前，一抛整份 RemoteViews 就被
        // updateAppWidget 的 try 丢掉 → 桌面停在 XML 默认文字、点击也没了。
        try {
            views.setInt(
                R.id.info_root,
                "setBackgroundResource",
                if (dark) R.drawable.widget_card_bg_dark else R.drawable.widget_card_bg_light
            )
        } catch (t: Throwable) {
            WidgetDiagnostics.recordError(context, "info.build.skin", t)
        }
        val primary = if (dark) 0xFFF3F4F6.toInt() else 0xFF1F2937.toInt()
        val secondary = if (dark) 0xFF9CA3AF.toInt() else 0xFF667085.toInt()
        val accent = accentColor(root, dark)
        val scale = (root?.optJSONObject("prefs")?.optDouble("fontScale", 1.0) ?: 1.0)
            .toFloat().coerceIn(0.8f, 1.2f)

        views.setTextViewText(R.id.info_title, if (kind == Kind.EXAM) "考试倒计时" else "校园卡")
        views.setTextColor(R.id.info_title, accent)
        views.setTextViewTextSize(
            R.id.info_title, TypedValue.COMPLEX_UNIT_SP, 12f * scale
        )

        if (kind == Kind.EXAM) {
            val next = nextExam(root)
            val hasExam = next != null
            val days = next?.second ?: 0
            val name = next?.first?.optString("name").orEmpty()
            val exam = next?.first
            val date = exam?.optString("date").orEmpty()
            val meta = if (date.isNotBlank()) {
                val time = exam?.optString("startTime").orEmpty()
                val room = exam?.optString("classroom").orEmpty()
                val whenText = listOf(date, time).filter { it.isNotBlank() }.joinToString(" · ")
                listOf(whenText, room).filter { it.isNotBlank() }.joinToString("\n")
            } else {
                exam?.optString("meta").orEmpty()
            }
            views.setInt(R.id.date_icon, "setColorFilter", accent)
            views.setTextColor(R.id.info_title, primary)
            views.setTextViewText(
                R.id.info_headline,
                if (hasExam && name.isNotEmpty()) name else "暂无考试安排"
            )
            views.setTextColor(R.id.info_headline, primary)
            views.setTextViewTextSize(
                R.id.info_headline, TypedValue.COMPLEX_UNIT_SP, 13f * scale
            )
            views.setTextViewText(
                R.id.info_value,
                when {
                    !hasExam -> "—"
                    exam != null && rank(exam, System.currentTimeMillis()) == 0 -> "进行中"
                    else -> CountdownWidgetRenderer.dayLabel(days)
                }
            )
            views.setTextColor(R.id.info_value, accent)
            views.setTextViewTextSize(
                R.id.info_value, TypedValue.COMPLEX_UNIT_SP, 34f * scale
            )
            views.setTextViewText(
                R.id.info_meta,
                if (hasExam) meta else "打开 App 同步考试安排"
            )
            views.setTextColor(R.id.info_meta, secondary)
            views.setTextViewTextSize(R.id.info_meta, TypedValue.COMPLEX_UNIT_SP, 10f * scale)
        } else {
            val hasBalance = root?.optBoolean("hasBalance", false) == true
            val balance = root?.optDouble("balance", 0.0) ?: 0.0
            val updated = root?.optString("updatedText", "").orEmpty()
            views.setTextViewText(
                R.id.info_value,
                if (hasBalance) String.format(Locale.CHINA, "¥ %.2f", balance) else "¥ --"
            )
            views.setTextColor(R.id.info_value, primary)
            views.setTextViewTextSize(
                R.id.info_value, TypedValue.COMPLEX_UNIT_SP, 26f * scale
            )
            views.setTextViewText(
                R.id.info_meta,
                if (hasBalance) {
                    "更新于 $updated"
                } else {
                    "打开 App 刷新余额"
                }
            )
            views.setTextColor(R.id.info_meta, secondary)
        }

        // 2026-11-05：改用 LaunchIntents（独立 requestCode + 后台启动许可），
        // 不再走插件那个 requestCode 恒为 0 的共享 PendingIntent。
        val pending = if (kind == Kind.EXAM) {
            LaunchIntents.exam(context)
        } else {
            LaunchIntents.card(context)
        }
        views.setOnClickPendingIntent(R.id.info_root, pending)
        return views
    }

    private fun useDark(context: Context, root: JSONObject?): Boolean {
        val theme = root?.optJSONObject("prefs")?.optString("theme", "system") ?: "system"
        return when (theme) {
            "dark" -> true
            "light" -> false
            else -> (context.resources.configuration.uiMode and
                Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        }
    }

    private fun accentColor(root: JSONObject?, dark: Boolean): Int {
        val hex = root?.optJSONObject("prefs")?.optString("accent", "1F2937")
            ?.trim()?.removePrefix("#") ?: "1F2937"
        val c = try {
            if (hex.length == 6) (0xFF000000 or hex.toLong(16)).toInt() else 0xFF1F2937.toInt()
        } catch (_: Exception) {
            0xFF1F2937.toInt()
        }
        if (!dark) return c
        val r = (c shr 16) and 0xFF
        val g = (c shr 8) and 0xFF
        val b = c and 0xFF
        val lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        return if (lum < 0.5) 0xFFE5E7EB.toInt() else c
    }
}

abstract class BaseInfoWidgetProvider : android.appwidget.AppWidgetProvider() {
    protected abstract val kind: InfoWidgetRenderer.Kind

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        // 2026-11-04（用户 m20455 #7）：回调跑在 App 进程里，异常会直接闪退。
        try {
            InfoWidgetRenderer.updateAll(context, kind)
        } catch (t: Throwable) {
            WidgetDiagnostics.recordError(context, "info.onUpdate($kind)", t)
        }
    }

    override fun onEnabled(context: Context) {
        // 2026-11-04（用户 m20455 #7）：同上，回调异常会闪退。
        try {
            super.onEnabled(context)
            InfoWidgetRenderer.updateAll(context, kind)
        } catch (t: Throwable) {
            WidgetDiagnostics.recordError(context, "info.onEnabled($kind)", t)
        }
    }
}

class ExamWidgetProvider : BaseInfoWidgetProvider() {
    override val kind = InfoWidgetRenderer.Kind.EXAM
}

class CardWidgetProvider : BaseInfoWidgetProvider() {
    override val kind = InfoWidgetRenderer.Kind.CARD
}
