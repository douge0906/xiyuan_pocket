import 'package:flutter/material.dart';

import '../models/service_group.dart';
import '../theme/app_theme.dart';

/// 经典模式下同一分组共用一个图标色，其他风格使用各自的调色板。
Color serviceIconColor(BuildContext context, String group, Color fallback) {
  if (!context.designStyle.isClassic) return fallback;
  final t = context.tokens;
  if (t.isAiry) {
    return switch (group) {
      ServiceGroup.academic => t.actionInk,
      ServiceGroup.study => t.info,
      ServiceGroup.tools => t.success,
      ServiceGroup.campus => t.warning,
      ServiceGroup.recreation => t.danger,
      _ => fallback,
    };
  }
  final color = switch (group) {
    ServiceGroup.academic => const Color(0xFF7250CF),
    ServiceGroup.study => const Color(0xFF2B69BF),
    ServiceGroup.tools => const Color(0xFF147E77),
    ServiceGroup.campus => const Color(0xFFB3601A),
    ServiceGroup.recreation => const Color(0xFFC44772),
    _ => fallback,
  };
  return context.isDark ? Color.lerp(color, Colors.white, .40)! : color;
}

/// 服务图标：优先使用 [logoAsset] 本地图片，没有就退回 Material 图标。
///
/// 品牌类服务（如菜鸟驿站）用官方 logo，其余服务仍走原来的 icon + 配色逻辑。
/// [size] 同时是图标字号和图片边长，各调用点传原样尺寸即可。
class ServiceIcon extends StatelessWidget {
  const ServiceIcon({
    super.key,
    required this.icon,
    required this.color,
    this.logoAsset,
    this.size = 20,
    this.borderRadius,
  });

  final IconData icon;
  final Color color;
  final String? logoAsset;
  final double size;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final asset = logoAsset;
    if (asset != null && asset.isNotEmpty) {
      return ClipRRect(
        borderRadius: borderRadius ?? BorderRadius.circular(size * 0.24),
        child: Image.asset(
          asset,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Icon(icon, size: size, color: color),
        ),
      );
    }
    return Icon(icon, size: size, color: color);
  }
}
