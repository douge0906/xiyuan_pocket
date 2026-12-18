import 'package:flutter/material.dart';

import '../models/tool_model.dart';
import '../theme/app_theme.dart';

/// 服务页的**单个功能入口**（网页端「常用章节」那种格子，不是整行列表）。
///
/// 为什么改格子：服务从 5 个涨到 12 个之后，整行卡片一屏只能放 6 个，
/// 「云打印扫描件」「锡院在线课表」这种新功能要滑很久才看得到。
/// 换成两列格子后一屏能放 4 行 8 个，配合分组标题，找东西是「看区块」
/// 而不是「逐行扫」—— 这也和网页端 fast-grid 的读法一致。
class ServiceEntry extends StatelessWidget {
  const ServiceEntry({
    super.key,
    required this.tool,
    required this.onTap,
    this.onLongPress,
    this.favorite = false,
    this.highlightTick = 0,
  });

  final ToolModel tool;
  final VoidCallback onTap;

  /// 长按：服务页用它切换收藏（收藏项固定在最上面）。
  final VoidCallback? onLongPress;

  /// 是否已收藏（显示实心星）。
  final bool favorite;

  /// 新功能卡片被滑掉时 +1 —— 这个格子会亮一下，表示「它落在这儿了」。
  final int highlightTick;

  @override
  Widget build(BuildContext context) {
    final tint = context.textPrimary;
    final body = InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 54),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(tool.icon, size: 22, color: tint),
            const SizedBox(width: 10),
            Expanded(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tool.name,
                    style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: FontWeight.w500,
                        color: tint)),
                if (tool.badgeText?.isNotEmpty ?? false)
                  Text(tool.badgeText!,
                      style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          color: context.warningColor)),
              ],
            )),
            if (favorite)
              Icon(Icons.star_rounded, size: 14, color: context.warningColor),
          ]),
        ),
      ),
    );

    if (highlightTick <= 0) return body;
    // 新功能卡片被滑掉时亮一下：光晕从有到无，900ms 收干净。
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('service-pulse-$highlightTick'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) {
        final glow = (1 - v).clamp(0.0, 1.0);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            boxShadow: [
              BoxShadow(
                color: tint.withValues(alpha: 0.40 * glow),
                blurRadius: 20 * glow,
                spreadRadius: 1.5 * glow,
              ),
            ],
          ),
          child: child,
        );
      },
      child: body,
    );
  }
}
