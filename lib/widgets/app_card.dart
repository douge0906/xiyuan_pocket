import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'bisque_drip_chrome.dart';
import 'liquid_chrome.dart';
import 'liquid_glass.dart';
import 'tie_dye_patchwork.dart';

/// 统一卡片外壳（2026-11-03，UI P0-2）。
///
/// 为什么要有它：改这个组件之前，全工程有 14 处各写一遍的 `BoxDecoration`
/// 卡片。它们**碰巧长得一样**——靠的是每个人抄的时候都抄对了。
/// 只要有一个人下次少写 `border` 或把 `cardShadow` 换成自己调的
/// `BoxShadow(blurRadius: 8)`，界面就开始「差一点点整齐」，
/// 而这正是看起来不正规的根因。
///
/// ## 🔴 radius 故意不给默认值
///
/// 现有 14 处的圆角**并不统一**：10 处是 [AppTheme.radiusLg]、4 处是
/// [AppTheme.radiusMd]。如果这里给一个默认值，那 10 处会在「无感重构」
/// 的名义下被悄悄改小，而现有测试**一条都发现不了**——它们只测逻辑不测像素。
///
/// 所以强制每处显式写出它现在的值，改完视觉必须零变化。
///
/// ## 内部固定三件事
///
/// 1. 底色走 [AppThemeContext.cardColor]（暗色 `0xFF1E1E1E` / 亮色白）
/// 2. 轮廓走 [AppTheme.cardShadowFor] 里的「隐形描边」（0 模糊 + 扩 1px 的
///    6% 黑）—— **不再用 1px 实线 `Border.all`**
/// 3. 纵深走同一组阴影的另外两层
///
/// 想改「全 App 卡片长什么样」，改 [AppTheme.cardShadowFor] 即可。
///
/// ## 🔴 2026-11-03：阴影代替边框
///
/// 原来这里**同时**画 `Border.all` 和一层 `alpha 0.04` 阴影：浅色下阴影
/// 几乎看不见（等于没纵深），1px `#E5E7EB` 又是一道硬线（等于不轻盈）。
/// 现在改成多层柔和阴影，第一层用 `spreadRadius: 1 / blurRadius: 0` 的
/// 6% 黑做「隐形描边」——观感上仍有一圈边界，但不会在深色模式下变成
/// 一道亮线。`bordered` 因此默认改为 `false`，只有确实需要硬线的高亮态
/// 才显式传 `bordered: true`。
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    required this.radius,
    this.padding,
    this.margin,
    this.color,
    this.bordered = false,
    this.isHero = false,
    this.isPedal = false,
    this.patchIndex = 0,
    this.clipBehavior = Clip.none,
  });

  /// 卡片内容。
  final Widget child;

  /// 圆角大小。**必填**，取值应为 [AppTheme.radiusMd] 或 [AppTheme.radiusLg]。
  final double radius;

  /// 内边距。默认不加（由内容自己控制，保持与改造前一致）。
  final EdgeInsetsGeometry? padding;

  /// 外边距。默认不加。
  final EdgeInsetsGeometry? margin;

  /// 底色。默认 [AppThemeContext.cardColor]，只有「高亮态」这类
  /// 需要临时换底色的场景才传。
  final Color? color;

  /// 是否**额外**画 1px 实线描边。默认 `false`。
  final bool bordered;

  /// 是否为主视觉卡（Native 使用清透玻璃 + 28pt 圆角；Even Keel 使用墨紫主卡 + 34pt；
  /// Stompbox Gig 使用 6pt 粗海报投影）。
  final bool isHero;

  /// Stompbox Gig 风格下是否按效果器踏板（10pt 圆角）渲染。
  final bool isPedal;

  /// Even Keel 扎染拼接风格的配色槽位索引（用于同屏多卡错落交替撞色）。
  final int patchIndex;

  /// 裁剪方式。需要内容不溢出圆角时传 [Clip.antiAlias]。
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    // 将点击水波纹限制在本卡，避免滚动时在共享 Scaffold 的 Material 上残留。
    final content = t.style.isClassic
        ? child
        : Material(
            type: MaterialType.transparency,
            textStyle: DefaultTextStyle.of(context).style,
            child: child,
          );
    if (t.isNativeGlass) {
      final effectiveRadius = isHero ? t.radiusHero : radius;
      final Color? effectiveTint =
          color?.withValues(alpha: t.isDark ? 0.56 : 0.62);
      return LiquidGlassSurface(
        variant: isHero ? LiquidGlassVariant.clear : LiquidGlassVariant.regular,
        borderRadius: effectiveRadius,
        tint: effectiveTint,
        padding: padding,
        margin: margin,
        clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
        child: content,
      );
    }

    if (t.isNativeChrome) {
      final effectiveRadius = isHero ? t.radiusHero : radius;
      return LiquidChromeSurface(
        borderRadius: effectiveRadius,
        tint: color,
        elevated: isHero,
        padding: padding,
        margin: margin,
        clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
        child: content,
      );
    }

    if (t.style == AppDesignStyle.evenKeel) {
      final effectiveRadius = isHero ? t.radiusHero : radius;
      return TieDyePatchworkCard(
        radius: effectiveRadius,
        patchIndex: patchIndex,
        boldContrast: isHero,
        tintOverride: color,
        padding: padding,
        margin: margin,
        clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
        child: content,
      );
    }

    if (t.style == AppDesignStyle.bisqueDrip) {
      final effectiveRadius = isHero ? t.radiusHero : t.radiusLg;
      final glaze = BisqueGlaze.ofIndex(patchIndex);
      return BisqueDripCard(
        radius: effectiveRadius,
        color: color,
        glaze: isHero ? glaze : null,
        glazeBandHeight: isHero ? 26 : 0,
        drips: isHero
            ? const [
                BisqueDripSpec(xFraction: 0.14, width: 12, length: 14),
                BisqueDripSpec(xFraction: 0.36, width: 10, length: 12),
                BisqueDripSpec(xFraction: 0.68, width: 13, length: 15),
                BisqueDripSpec(xFraction: 0.88, width: 15, length: 28),
              ]
            : const [],
        padding: padding,
        margin: margin,
        clipBehavior: clipBehavior == Clip.none ? Clip.antiAlias : clipBehavior,
        child: child,
      );
    }

    // Stompbox Gig / Lilac Bento 规范：带硬投影的盒子右侧与底部需预留偏移空间，避免投影超出页边距被裁切。
    EdgeInsetsGeometry? effectiveMargin = margin;
    if (t.useHardShadow) {
      final offX = t.style == AppDesignStyle.lilacBento
          ? 4.0
          : (isHero ? t.posterShadowOffset : t.hardShadowOffset);
      final offY = t.style == AppDesignStyle.lilacBento
          ? 5.0
          : (isHero ? t.posterShadowOffset : t.hardShadowOffset);
      final base =
          margin?.resolve(Directionality.of(context)) ?? EdgeInsets.zero;
      effectiveMargin = EdgeInsets.fromLTRB(
        base.left,
        base.top,
        base.right + offX,
        base.bottom + offY,
      );
    }

    return Container(
      decoration: t.cardDecoration(
        color: color,
        radius: radius,
        bordered: bordered,
        isHero: isHero,
        isPedal: isPedal,
      ),
      clipBehavior: clipBehavior,
      padding: padding,
      margin: effectiveMargin,
      child: content,
    );
  }
}
