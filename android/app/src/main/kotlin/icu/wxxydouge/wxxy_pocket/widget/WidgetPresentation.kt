package icu.wxxydouge.wxxy_pocket.widget

import android.content.Context
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetPlugin
import icu.wxxydouge.wxxy_pocket.R

object WidgetPresentation {
    fun apply(ctx: Context, views: RemoteViews, root: Int, kind: String): RemoteViews {
         val p = HomeWidgetPlugin.getData(ctx)
         // 旧版天气卡片不跟随全局透明度。只调节背景层，保留圆角和文本对比度。
         val values = p.all
         val inherited = if (kind == "weather") null else values["pocket_opacity"]
         val percent = (values["pocket_opacity_$kind"] as? Number) ?: inherited as? Number
         val alpha = ((percent?.toInt() ?: 100).coerceIn(0, 100) * 255 + 50) / 100
         views.setInt(R.id.pocket_backdrop, "setImageAlpha", alpha)
         val target = p.getString("pocket_target", "default")
         if (kind != "weather" && target != "default") {
             val intent = when (target) {
                "exam" -> LaunchIntents.exam(ctx)
                "card" -> LaunchIntents.card(ctx)
                "weather" -> LaunchIntents.weather(ctx)
                else -> LaunchIntents.schedule(ctx)
            }
            views.setOnClickPendingIntent(root, intent)
        }
        return views
    }
}
