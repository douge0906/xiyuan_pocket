package icu.wxxydouge.wxxy_pocket.widget

import android.content.Context
import android.content.res.Configuration
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import icu.wxxydouge.wxxy_pocket.R

object WidgetPresentation {
    fun apply(ctx: Context, views: RemoteViews, root: Int, original: String, slot: Int = -1): RemoteViews {
        val p = HomeWidgetPlugin.getData(ctx)
        val hidden = p.getBoolean("pocket_private", false)
        val out = if (hidden) RemoteViews(ctx.packageName, R.layout.widget_private) else views
        val id = if (hidden) R.id.private_root else root
        val target = p.getString("pocket_target", "default")
        val opacity = ((p.all["pocket_opacity"] as? Number)?.toInt() ?: 100).coerceIn(20, 100)
        val dark = (ctx.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES
        if (hidden || opacity < 100) {
            out.setInt(id, "setBackgroundColor", ((opacity * 255 / 100) shl 24) or (if (dark) 0x1f2432 else 0xffffff))
            if (hidden) out.setTextColor(id, if (dark) 0xfff4f4ff.toInt() else 0xff252745.toInt())
        }
        if (hidden || target != "default") {
            val intent = when (if (target == "default") original else target) {
                "exam" -> LaunchIntents.exam(ctx)
                "card" -> LaunchIntents.card(ctx)
                "weather" -> LaunchIntents.weather(ctx)
                "countdown" -> LaunchIntents.countdownSlot(ctx, slot)
                else -> LaunchIntents.schedule(ctx)
            }
            out.setOnClickPendingIntent(id, intent)
        }
        return out
    }
}
