import 'package:flutter/material.dart';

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
