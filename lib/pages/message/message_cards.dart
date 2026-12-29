import 'package:flutter/material.dart';

import '../../models/message.dart';
import '../../services/app_locale.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_card.dart';
import '../../widgets/tie_dye_patchwork.dart';
import 'msg_style.dart';

/// 消息列表卡片 —— **所有消息源共用的一种行**。
///
/// 重构前有两套：`SchoolNoticeCard`（教务处）与页面内联拼的资讯行，
/// 各写各的很快就漂了（圆角 / 描边都不一致）—— 现在只剩这一份。
///
/// 两种样式由 [MsgStyle.card] 切换（消息设置页可改）：
/// * `false` 纯白无缝：左右不留页边距，行内 20/15，行间一条 1px 细线
///   （分割线由列表绘制，见 notification_page.dart）。
/// * `true`  圆角卡片：浅色纯白 / 深色表面色底 + 1px `context.borderColor`
///   细边框 + `AppTheme.radiusLg`(20) 圆角，无阴影，卡间距 `AppTheme.gapSm`。
class MessageCard extends StatelessWidget {
  final Message message;

  /// 是否显示未读红点（直接收 `isUnread`，调用方不必取反）。
  final bool isUnread;

  /// 是否在日期前显示来源标签。
  ///
  /// 默认 `false`：同一个页签下**所有行的来源都一样**，每行都挂一个
  /// 「教务处」纯属噪音。保留这个开关是为了将来出现「跨来源混合列表」时
  /// 能直接打开，而不是到时候再复制一份卡片。
  final bool showBadge;

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool pinned, starred, followed;

  const MessageCard({
    super.key,
    required this.message,
    required this.onTap,
    this.onLongPress,
    this.pinned = false,
    this.starred = false,
    this.followed = false,
    this.isUnread = false,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = context.isDark;
    final t = context.tokens;
    final rowBg = t.style.isClassic && !t.isAiry
        ? (isDark ? context.surfaceColor : Colors.white)
        : t.surface;
    final cardRadius = t.style == AppDesignStyle.stompboxGig
        ? BorderRadius.zero
        : AppTheme.radiusLgAll;

    final isEven = t.style == AppDesignStyle.evenKeel;
    final swatch = TieDyePalette.swatchOf(message.key.hashCode);

    final metadata = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppTheme.gapSm,
      runSpacing: 3,
      children: [
        if (showBadge && (message.badge ?? '').isNotEmpty)
          _badge(context, message.badge!),
        Text(
          message.date.isNotEmpty ? message.date : S.tr('日期未知'),
          style: TextStyle(
            fontSize: AppTheme.fontSmall,
            color: context.textSecondary,
          ),
        ),
      ],
    );
    final Widget inkBody = Material(
      color: (MsgStyle.card && !t.style.isClassic)
          ? Colors.transparent
          : (isEven
              ? (isDark
                  ? swatch.darkBase.withValues(alpha: 0.72)
                  : swatch.softBase.withValues(alpha: 0.78))
              : rowBg),
      borderRadius: MsgStyle.card ? cardRadius : null,
      clipBehavior: MsgStyle.card ? Clip.antiAlias : Clip.none,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: MsgStyle.card ? cardRadius : null,
        splashColor: AppTheme.primaryColor.withValues(alpha: 0.12),
        highlightColor: AppTheme.primaryColor.withValues(alpha: 0.08),
        child: Container(
          padding: t.isAiry
              ? const EdgeInsets.symmetric(horizontal: 16, vertical: 14)
              : MsgStyle.card
                  ? const EdgeInsets.symmetric(
                      horizontal: AppTheme.gapLg, vertical: 10)
                  : const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
          decoration: (MsgStyle.card && t.style.isClassic && !t.isAiry)
              ? BoxDecoration(
                  borderRadius: AppTheme.radiusLgAll,
                  border: Border.all(color: context.borderColor, width: 1),
                )
              : null,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (isEven)
                Container(
                  width: 4.5,
                  height: 36,
                  margin: const EdgeInsets.only(right: 11),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(99),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [swatch.boldPrimary, swatch.boldAccent],
                    ),
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (t.isAiry) ...[
                      metadata,
                      const SizedBox(height: 6),
                    ],
                    if (pinned || starred || followed)
                      Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Wrap(spacing: 10, runSpacing: 3, children: [
                            for (final (label, icon) in [
                              if (pinned) ('置顶', Icons.push_pin_rounded),
                              if (starred) ('已收藏', Icons.star_rounded),
                              if (followed) ('关注', Icons.bookmark_rounded),
                            ])
                              Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(icon,
                                    size: 14, color: context.actionColor),
                                const SizedBox(width: 3),
                                Text(label,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: context.actionColor,
                                        fontWeight: FontWeight.w600))
                              ])
                          ])),
                    Text(
                      message.title,
                      maxLines: t.isAiry ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        // 标题：fontTitle / 主文字色；未读加粗一档，区分更清晰。
                        fontSize: AppTheme.fontTitle,
                        fontWeight:
                            isUnread ? FontWeight.w700 : FontWeight.w600,
                        height: 1.4,
                        color: t.isAiry && !isUnread
                            ? t.inkSecondary
                            : context.textPrimary,
                      ),
                    ),
                    if (!t.isAiry) ...[
                      const SizedBox(height: AppTheme.gapSm),
                      metadata,
                    ],
                  ],
                ),
              ),
              if (isUnread)
                // 红点只在「刚出现」时放大一次（0.6→1，220ms），
                // 不做无限脉冲 —— 常亮呼吸会让人误以为页面在催他。
                TweenAnimationBuilder<double>(
                  key: ValueKey<String>('dot-${message.key}'),
                  tween: Tween<double>(begin: 0.6, end: 1),
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutBack,
                  builder: (context, v, child) =>
                      Transform.scale(scale: v, child: child),
                  child: Container(
                    width: 9,
                    height: 9,
                    margin: const EdgeInsets.only(left: AppTheme.gapSm),
                    decoration: BoxDecoration(
                      // 未读圆点用 dangerColor 语义红，深色下自动降饱和。
                      color: context.dangerColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              if (!t.isAiry)
                Icon(
                  Icons.chevron_right_rounded,
                  // 箭头：最弱层级，不抢标题。
                  color: context.textTertiary,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );

    if (!MsgStyle.card) return inkBody;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTheme.gapSm),
      child: t.style.isClassic
          ? inkBody
          : AppCard(
              radius: AppTheme.radiusLg,
              patchIndex: message.key.hashCode,
              child: inkBody,
            ),
    );
  }

  /// 来源标签（默认不显示，见 [showBadge]）。
  Widget _badge(BuildContext context, String text) => Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppTheme.gapSm,
          vertical: AppTheme.gapXs,
        ),
        decoration: BoxDecoration(
          color: context.tokens.isAiry
              ? context.tokens.accentWash
              : context.subtleFill,
          borderRadius: AppTheme.radiusSmAll,
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: AppTheme.fontCaption,
            fontWeight: context.tokens.isAiry ? FontWeight.w600 : null,
            color: context.tokens.isAiry
                ? context.tokens.actionInk
                : context.textSecondary,
          ),
        ),
      );
}
