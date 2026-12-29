import 'package:flutter/material.dart';
import '../../models/todo.dart';
import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import '../../theme/home_scale.dart';
import '../../widgets/pressable.dart';
import '../../widgets/liquid_chrome.dart';
import '../../widgets/liquid_glass.dart';

// 首页的两个独立展示组件（v1.0.0 从 home_page.dart 剥离）。
//
// 这两个类原本就是自洽的独立 widget —— 依赖只经构造函数传入，
// 无任何页面状态耦合，因此是**纯搬迁 + 私有名改公开名**（渲染逻辑逐行未改）。

class TodoTimelineItem extends StatelessWidget {
  final Todo todo;
  final bool isFirst;
  final bool isLast;
  final VoidCallback onToggle;
  final VoidCallback onDelete;
  final VoidCallback onEdit;
  final bool compact;

  /// 这条待办**所属的那一天**。
  ///
  /// 🔴 必须传：完成态是**按天归属**的（[Todo.completedDay]），
  ///    读裸 `todo.completed` 会把「另一天的完成」显示到今天。
  final DateTime date;

  const TodoTimelineItem({
    super.key,
    required this.todo,
    required this.date,
    required this.isFirst,
    required this.isLast,
    required this.onToggle,
    required this.onDelete,
    required this.onEdit,
    this.compact = false,
  });

  /// 这条待办在 [date] 这一天是否已完成（按天判定）。
  bool get _done => todo.isDoneOn(date);

  Widget _compactCard(BuildContext context, String time, Color priorityColor) {
    final title = todo.title.startsWith('【课程】')
        ? todo.title.substring('【课程】'.length)
        : todo.title;
    final t = context.tokens;
    final stompOff = t.useHardShadow ? t.hardShadowOffset : 0.0;
    final content = Row(
      children: [
        Container(
          width: 3,
          height: 18,
          margin: const EdgeInsets.only(right: 9),
          decoration: BoxDecoration(
            color: priorityColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Text(time,
            style: TextStyle(
                fontSize: HomeScale.meta,
                color: context.textTertiary,
                fontWeight: FontWeight.w600)),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: HomeScale.body,
              color: context.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        const Icon(Icons.check_rounded, color: AppTheme.success, size: 18),
      ],
    );
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 9);
    return Pressable(
      onTap: onToggle,
      onLongPress: onEdit,
      child: t.isNativeGlass
          ? LiquidGlassSurface(
              margin: const EdgeInsets.only(bottom: 10),
              padding: padding,
              borderRadius: t.radiusLg,
              child: content,
            )
          : t.isNativeChrome
          ? LiquidChromeSurface(
              margin: const EdgeInsets.only(bottom: 10),
              padding: padding,
              borderRadius: t.radiusLg,
              child: content,
            )
          : Container(
              margin: EdgeInsets.only(bottom: 10 + stompOff, right: stompOff),
              padding: padding,
              decoration: t.cardDecoration(radius: AppTheme.radiusLg),
              child: content,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 🔴 时间来源：**reminderTime ?? dueAt**。
    //    原来只读 reminderTime → 用新版弹窗新增的待办（时间写在 dueAt）
    //    一律显示成「全天」，用户会以为「设了几点都没生效」。
    //    dueAt 是「这天的什么时候」，reminderTime 是「提醒时刻」，
    //    展示上用哪个都该显示同一个时刻，所以取「有提醒优先」。
    final shownTime =
        todo.isLearningWork && !DateUtils.isSameDay(date, todo.dueAt)
            ? null
            : todo.reminderTime ?? todo.dueAt;
    final time = shownTime != null
        ? '${shownTime.hour.toString().padLeft(2, '0')}:${shownTime.minute.toString().padLeft(2, '0')}'
        : S.tr('全天');

    // 2026-11-30：删掉「即将到期」高亮。
    // 它原本把「今天还没到点」的那条整卡刷成墨黑实底（0xFF1F2937），
    // 手机上看着不像提示、更像「另一类卡片」；一列里只有一条深色，
    // 视觉重量也压过了标题。现在卡片一律 surfaceColor，
    // 时间远近只靠排序表达（`date` 参数仍保留：完成态是按天判定的）。
    final t = context.tokens;
    final font = DefaultTextStyle.of(context).style;
    final priorityColor = switch (todo.priority) {
      2 => t.isAiry ? t.danger : AppTheme.danger,
      1 => t.isAiry ? t.warning : AppTheme.warning,
      _ => t.isAiry ? t.accentWash : context.borderColor,
    };
    final stompOff = t.useHardShadow ? t.hardShadowOffset : 0.0;
    final content = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 4,
          height: 38,
          margin: const EdgeInsets.only(right: 9, top: 2),
          decoration: BoxDecoration(
            color: priorityColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                time,
                style: TextStyle(
                  fontSize: HomeScale.meta,
                  fontWeight: FontWeight.w600,
                  // 等宽数字：09:00 → 10:00 宽度不变，列表不会左右抖。
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: context.textTertiary,
                ),
              ),
              // 2026-11-30：时间与标题之间原来是 4，收成 2 ——
              // 两行挨近一点才像「一条待办」，而不是两张卡拼起来。
              const SizedBox(height: 2),
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                style: TextStyle(
                  fontFamily: font.fontFamily,
                  fontFamilyFallback: font.fontFamilyFallback,
                  fontSize: t.isAiry ? AppTheme.fontBody : HomeScale.body,
                  fontWeight: FontWeight.bold,
                  color: context.textPrimary,
                  decoration: TextDecoration.none,
                ),
                // 2026-11-04（m18409 #1）：标题**必须只占一行**。
                // 原来没有 maxLines —— 长标题折成两三行，
                // 卡片高度随标题长度变化，整列待办参差不齐。
                child: Text(
                  todo.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (todo.description?.isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 300),
                    style: TextStyle(
                      fontFamily: font.fontFamily,
                      fontFamilyFallback: font.fontFamilyFallback,
                      fontSize: HomeScale.meta,
                      color: context.textSecondary,
                      decoration: TextDecoration.none,
                    ),
                    child: Text(todo.description!),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 8),
// v2.1.0 勾选框重设计：未完成 → 描边圆环（空心，暗示待勾选）；
        // 完成 → 实心圆 + 白勾；高亮项用主题色描边。切换带弹性放大动画。
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 260),
          transitionBuilder: (child, anim) {
            final scale = Tween<double>(begin: 0.6, end: 1.0).animate(
                CurvedAnimation(parent: anim, curve: Curves.easeOutBack));
            return ScaleTransition(scale: scale, child: child);
          },
          child: Container(
            key: ValueKey(_done),
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: _done ? AppTheme.success : Colors.transparent,
              shape: BoxShape.circle,
              border: _done
                  ? null
                  : Border.all(
                      color: context.borderColor,
                      width: 1.6,
                    ),
            ),
            child: _done
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 17)
                : null,
          ),
        ),
      ],
    );
    final card = compact
        ? _compactCard(context, time, priorityColor)
        : Pressable(
            onTap: onToggle,
            onLongPress: onEdit,
            child: t.isNativeGlass
                ? LiquidGlassSurface(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    borderRadius: t.radiusLg,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 50),
                      child: content,
                    ),
                  )
                : t.isNativeChrome
                ? LiquidChromeSurface(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    borderRadius: t.radiusLg,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 50),
                      child: content,
                    ),
                  )
                : AnimatedContainer(
                    duration: const Duration(milliseconds: 300),
                    curve: Curves.easeOut,
                    margin:
                        EdgeInsets.only(bottom: 10 + stompOff, right: stompOff),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(minHeight: 74),
                    decoration: t.style.isClassic
                        ? BoxDecoration(
                            color: context.surfaceColor,
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusLg),
                            border: Border.all(
                                color: AppTheme.cardStrokeColor(isDark)),
                            boxShadow: isDark
                                ? const <BoxShadow>[]
                                : AppTheme.cardShadowFor(isDark),
                          )
                        : t.cardDecoration(radius: AppTheme.radiusLg),
                    child: content,
                  ),
          );

    final row = IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 2026-11-27 用户第 8 条：卡片往左拉伸、时间轴的点也往左移。
          // 原来是 40 宽 + 12 间隔（卡片起点 52），点画在正中（x≈20）；
          // 收到 22 + 10 后卡片起点 32、点中心 x≈11 —— 左边那截空白还给内容。
          SizedBox(
            width: 22,
            child: Column(
              children: [
                if (!isFirst)
                  Expanded(
                    child: Container(width: 2, color: context.borderColor),
                  )
                else
                  const Expanded(child: SizedBox()),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: _done ? AppTheme.success : context.textTertiary,
                    shape: BoxShape.circle,
                    border: Border.all(color: context.surfaceColor, width: 2),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(width: 2, color: context.borderColor),
                  )
                else
                  const Expanded(child: SizedBox()),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: card),
        ],
      ),
    );

    // 整行滑动删除：左滑露出全宽圆角红色面板 + 「删除」文字，滑动流畅统一。
    // 删除由父级同步从列表移除，避免残留组件报错。
    return Dismissible(
      key: Key(todo.id),
      direction: DismissDirection.horizontal,
      movementDuration: const Duration(milliseconds: 240),
      // 列表的收起动画交给 HomeTodoList（AnimatedList），避免双重 resize。
      resizeDuration: null,
      // 右滑完成：先切换完成态，再让 HomeTodoList 把它移出未完成列表。
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onToggle();
          return false;
        }
        if (todo.isLearningWork) {
          onDelete();
          return false;
        }
        return true;
      },
      background: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.success,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.only(left: 24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.check_rounded, color: Colors.white, size: 24),
              const SizedBox(width: 6),
              Text(S.tr('完成'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: HomeScale.body,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
      secondaryBackground: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.danger,
            borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          ),
          alignment: Alignment.centerRight,
          padding: const EdgeInsets.only(right: 24),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.delete_outline_rounded,
                  color: Colors.white, size: 24),
              const SizedBox(width: 6),
              Text(S.tr('删除'),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: HomeScale.body,
                      fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
      onDismissed: (_) => onDelete(),
      child: row,
    );
  }
}
