import 'package:flutter/material.dart';
import '../models/tool_model.dart';
import '../theme/app_theme.dart';

/// 服务页竖列卡片（2.0.1：仿校园 App 格式）——细边框 + 图标 + 名称 + 超小描述 + 右箭头。
///
/// 2026-11-29：补「被点到」的手感 —— 按下整卡缩到 0.985、松开时图标轻弹到
/// 1.06 再回位；角标出现时弹一下。刻意不做「持续呼吸」：服务页一屏十来张卡，
/// 全部常驻动画既费电又吵。
class ServiceTile extends StatefulWidget {
  final ToolModel tool;
  final VoidCallback onTap;

  const ServiceTile({super.key, required this.tool, required this.onTap});

  @override
  State<ServiceTile> createState() => _ServiceTileState();
}

class _ServiceTileState extends State<ServiceTile>
    with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final AnimationController _iconPop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final AnimationController _badgePop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  @override
  void initState() {
    super.initState();
    final hasBadge =
        widget.tool.badgeText != null && widget.tool.badgeText!.isNotEmpty;
    if (hasBadge) {
      // 只弹一次：角标的意义是「这条是新的」，一直弹就成了装饰。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _badgePop.forward(from: 0);
      });
    }
  }

  @override
  void dispose() {
    _press.dispose();
    _iconPop.dispose();
    _badgePop.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) => _press.forward();

  void _onTapCancel() => _press.reverse();

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = context.textPrimary;
    final subColor = isDark ? Colors.grey.shade500 : const Color(0xFF9CA3AF);
    final borderColor = context.borderColor;
    final bgColor = isDark ? const Color(0xFF1A1A1A) : Colors.white;
    // v2.1.0：图标改为跟随主题色 —— 原来用 textPrimary（正文色），
    // 导致切主题色时服务页毫无变化，用户感知不到主题生效。
    final iconColor = AppTheme.primaryColor;

    return AnimatedBuilder(
      animation: _press,
      builder: (context, child) {
        final pressed = Curves.easeOut.transform(_press.value);
        return Transform.scale(scale: 1 - 0.015 * pressed, child: child);
      },
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(AppTheme.radiusMd),
        child: InkWell(
          // 涟漪留着（它告诉用户「这里是可点的」），缩放只是补上「按下去」的
          // 那一下。InkWell 没有 onTapUp，所以在 onTap 里回收。
          onTap: () {
            _press.reverse();
            _iconPop.forward(from: 0);
            widget.onTap();
          },
          onTapDown: _onTapDown,
          onTapCancel: _onTapCancel,
          borderRadius: BorderRadius.circular(AppTheme.radiusMd),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: borderColor, width: 1),
            ),
            child: Row(
              children: [
                AnimatedBuilder(
                  animation: _iconPop,
                  builder: (context, child) {
                    // 0 → 1.06 → 1：先弹出去再落回，曲线用 easeOutBack。
                    final t = Curves.easeOutBack.transform(_iconPop.value);
                    final bump = t <= 0.5 ? t * 2 : (1 - t) * 2;
                    return Transform.scale(scale: 1 + 0.06 * bump, child: child);
                  },
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: isDark ? 0.20 : 0.10),
                      borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    ),
                    child: Icon(tool.icon, size: 19, color: iconColor),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              tool.name,
                              style: TextStyle(
                                fontSize: AppTheme.fontBody,
                                fontWeight: FontWeight.w600,
                                color: titleColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (tool.badgeText != null &&
                              tool.badgeText!.isNotEmpty) ...[
                            const SizedBox(width: 6),
                            AnimatedBuilder(
                              animation: _badgePop,
                              builder: (context, child) => Transform.scale(
                                scale: 0.86 + 0.14 * _badgePop.value,
                                child: child,
                              ),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFF4E0),
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusSm),
                                  border: Border.all(
                                      color: const Color(0xFFF59E0B),
                                      width: 0.8),
                                ),
                                child: Text(
                                  tool.badgeText!,
                                  style: const TextStyle(
                                      fontSize: AppTheme.fontCaption,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFFB45309)),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, size: 20, color: subColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

