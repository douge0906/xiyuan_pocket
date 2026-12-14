import 'package:flutter/material.dart';

/// 全局 UI 设计风格枚举。
///
/// 除默认经典风格外，内置三套完整 Stringers 移动端设计规范（见根目录 `DESIGN.md`
/// 与 `docs/design/styles/`）：
///   · [classic]      —— 掌上锡院原版简约风格（默认，100% 兼容既有习惯与回归测试）
///   · [native]       —— Native：暖白雾光画布 + 磨砂玻璃面板 + 琥珀微光 + 悬浮胶囊导航
///   · [stompboxGig]  —— Stompbox Gig：报刊底纸 + 3pt 粗黑边框 + 零模糊硬投影 + 贴纸/效果器风
///   · [evenKeel]     —— Even Keel：燕麦画布 + 无边框大圆角白卡 + 墨紫主卡 + 鸢尾蓝主动作
enum AppDesignStyle {
  classic(
    id: 'classic',
    label: '默认经典',
    englishLabel: 'Classic',
    tagline: '纯白留白 · 细描边 · 自由配色',
  ),
  native(
    id: 'native',
    label: 'Native 原生',
    englishLabel: 'Native',
    tagline: '液态玻璃 · 折射高光',
  ),
  stompboxGig(
    id: 'stompbox-gig',
    label: 'Stompbox Gig',
    englishLabel: 'Stompbox Gig',
    tagline: '报刊海报 · 粗黑硬影',
  ),
  evenKeel(
    id: 'even-keel',
    label: 'Even Keel',
    englishLabel: 'Even Keel',
    tagline: '扎染拼接 · 鲜艳撞色',
  );

  const AppDesignStyle({
    required this.id,
    required this.label,
    required this.englishLabel,
    required this.tagline,
  });

  /// 持久化稳定键（切勿修改，改了老用户配置会回落 classic）。
  final String id;

  /// 中文展示名。
  final String label;

  /// 英文展示名。
  final String englishLabel;

  /// 一句话风格气质说明。
  final String tagline;

  bool get isClassic => this == AppDesignStyle.classic;

  static AppDesignStyle fromId(String? raw) {
    if (raw == null || raw.isEmpty) return AppDesignStyle.classic;
    for (final s in AppDesignStyle.values) {
      if (s.id == raw) return s;
    }
    return AppDesignStyle.classic;
  }
}

/// 底部导航栏的形态枚举。
enum DesignNavStyle {
  /// 经典贴底白条 + 轻弹性滑块。
  classicDocked,

  /// Native 悬浮磨砂玻璃胶囊 + 暖灰选中胶囊 + 琥珀高亮。
  nativeFloatingGlass,

  /// Stompbox Gig 50pt 粗野主义方格：选中拉宽为黑底黄字块，其余为黑框白方格。
  stompboxBrutalistSlab,

  /// Even Keel 悬浮纯白大圆角胶囊 + 鸢尾蓝高亮。
  evenKeelFloatingDock,
}

/// 统一设计令牌快照（按风格 + 明暗亮度解析）。
///
/// 所有色值、圆角、描边宽度、投影、排版特征与导航形态均以本类作为唯一真相源，
/// 避免各页面散落硬编码十六进制色值。
@immutable
class DesignTokens {
  const DesignTokens({
    required this.style,
    required this.isDark,
    required this.canvas,
    required this.surface,
    required this.clearSurface,
    required this.well,
    required this.hairline,
    required this.rimTop,
    required this.rimBottom,
    required this.ink,
    required this.inkSecondary,
    required this.inkTertiary,
    required this.accent,
    required this.accentWash,
    required this.ctaFill,
    required this.ctaForeground,
    required this.heroFill,
    required this.heroInk,
    required this.heroGlow,
    required this.mistTop,
    required this.mistMid,
    required this.warmGlow,
    required this.success,
    required this.successWash,
    required this.warning,
    required this.warningWash,
    required this.danger,
    required this.dangerWash,
    required this.info,
    required this.radiusSm,
    required this.radiusMd,
    required this.radiusLg,
    required this.radiusHero,
    required this.radiusPedal,
    required this.radiusPill,
    required this.allowRadiusScaling,
    required this.borderWidth,
    required this.smallBorderWidth,
    required this.hasCardBorder,
    required this.useHardShadow,
    required this.hardShadowOffset,
    required this.posterShadowOffset,
    required this.usesGlassPanels,
    required this.hasAtmosphereBackdrop,
    required this.cardStrokeColor,
    required this.cardShadows,
    required this.figureWeight,
    required this.titleWeight,
    required this.useAllCapsHeadlines,
    required this.useMonoMetadata,
    required this.splitDecimals,
    required this.useBareIcons,
    required this.dividerIndent,
    required this.dividerThickness,
    required this.navStyle,
    required this.accentPalette,
  });

  final AppDesignStyle style;
  final bool isDark;

  // ---- 画布与表面 ----
  final Color canvas;
  final Color surface;
  /// 独立弹窗、输入框和普通卡片始终有自己的不透明底色。
  Color get solidSurface => Color.alphaBlend(surface, canvas);

  Color get actionInk => switch (style) {
    AppDesignStyle.native => isDark ? const Color(0xFF70BCFF) : const Color(0xFF0064C5),
    AppDesignStyle.evenKeel => isDark ? const Color(0xFFB7A6FF) : accent,
    _ => accent,
  };

  final Color clearSurface;
  final Color well;
  final Color hairline;
  final Color rimTop;
  final Color rimBottom;

  // ---- 文字墨色三档 ----
  final Color ink;
  final Color inkSecondary;
  final Color inkTertiary;

  // ---- 强调色与主按钮 ----
  final Color accent;
  final Color accentWash;
  final Color ctaFill;
  final Color ctaForeground;

  // ---- Hero / 氛围背景 ----
  final Color heroFill;
  final Color heroInk;
  final Color heroGlow;
  final Color mistTop;
  final Color mistMid;
  final Color warmGlow;

  // ---- 语义色 ----
  final Color success;
  final Color successWash;
  final Color warning;
  final Color warningWash;
  final Color danger;
  final Color dangerWash;
  final Color info;

  // ---- 几何与深度 ----
  final double radiusSm;
  final double radiusMd;
  final double radiusLg;
  final double radiusHero;
  final double radiusPedal;
  final double radiusPill;

  /// 是否允许外部圆角滑杆缩放（Stompbox Gig 规范严禁圆角化方盒，为 false）。
  final bool allowRadiusScaling;

  final double borderWidth;
  final double smallBorderWidth;
  final bool hasCardBorder;
  final bool useHardShadow;
  final double hardShadowOffset;
  final double posterShadowOffset;
  final bool usesGlassPanels;
  final bool hasAtmosphereBackdrop;
  final Color cardStrokeColor;
  final List<BoxShadow> cardShadows;

  // ---- 排版与图标细节 ----
  final FontWeight figureWeight;
  final FontWeight titleWeight;
  final bool useAllCapsHeadlines;
  final bool useMonoMetadata;
  final bool splitDecimals;
  final bool useBareIcons;
  final double dividerIndent;
  final double dividerThickness;

  // ---- 导航形态与分类色板 ----
  final DesignNavStyle navStyle;
  final List<Color> accentPalette;

  // ---- Stompbox Gig 固定海报色常量 ----
  static const Color stompboxCobalt = Color(0xFF2743E8);
  static const Color stompboxTomato = Color(0xFFFF5A36);
  static const Color stompboxYellow = Color(0xFFFFD21F);
  static const Color stompboxPink = Color(0xFFFF8FC7);
  static const Color stompboxGreen = Color(0xFF16C27A);
  static const Color stompboxSteel = Color(0xFFD9D9D9);
  static const Color stompboxInk = Color(0xFF111111);
  static const Color stompboxCanvas = Color(0xFFF4F0E4);

  // ---- Even Keel 成员 / 分类 5 色常量 ----
  static const Color evenKeelIris = Color(0xFF5B4BFF);
  static const Color evenKeelSun = Color(0xFFFFBE2E);
  static const Color evenKeelSky = Color(0xFF36B5F2);
  static const Color evenKeelPink = Color(0xFFFF86B3);
  static const Color evenKeelLime = Color(0xFFB5DD3C);
  static const Color evenKeelMintGlow = Color(0xFF4BE3A4);
  static const Color evenKeelCoralGlow = Color(0xFFFF8B7A);

  /// 构造统一卡片的 [BoxDecoration]。
  BoxDecoration cardDecoration({
    Color? color,
    required double radius,
    bool bordered = false,
    bool isHero = false,
    bool isPedal = false,
  }) {
    final effectiveRadius = switch (style) {
      AppDesignStyle.stompboxGig => isPedal ? radiusPedal : 0.0,
      AppDesignStyle.native => isHero ? radiusHero : radius,
      AppDesignStyle.evenKeel => isHero ? radiusHero : radius,
      AppDesignStyle.classic => radius,
    };

    if (style == AppDesignStyle.stompboxGig) {
      final shadowOff = isHero ? posterShadowOffset : hardShadowOffset;
      final borderColor = isDark ? const Color(0xFFF4F0E4) : stompboxInk;
      return BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: [
          BoxShadow(
            color: borderColor,
            offset: Offset(shadowOff, shadowOff),
            blurRadius: 0,
            spreadRadius: 0,
          ),
        ],
      );
    }

    if (style == AppDesignStyle.evenKeel) {
      return BoxDecoration(
        color: color ?? (isHero ? heroFill : surface),
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: bordered ? Border.all(color: hairline, width: 1) : null,
        boxShadow: isHero
            ? [
                BoxShadow(
                  color: const Color(0xFF17152B)
                      .withValues(alpha: isDark ? 0.45 : 0.22),
                  blurRadius: 24,
                  offset: const Offset(0, 14),
                ),
              ]
            : cardShadows,
      );
    }

    if (style == AppDesignStyle.native) {
      return BoxDecoration(
        color: color ?? (isHero ? clearSurface : surface),
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: Border.all(
          color: bordered ? hairline : rimTop,
          width: bordered ? 1.0 : borderWidth,
        ),
        boxShadow: cardShadows,
      );
    }

    // Classic 默认样式（保持原样）
    return BoxDecoration(
      color: color ?? surface,
      borderRadius: BorderRadius.circular(effectiveRadius),
      border: Border.all(
        color: bordered ? hairline : cardStrokeColor,
        width: 1.0,
      ),
      boxShadow: cardShadows,
    );
  }

  /// 按风格与明暗返回缓存好的常量令牌实例。
  static DesignTokens of(AppDesignStyle style, {required bool isDark}) {
    return switch (style) {
      AppDesignStyle.classic => isDark ? _classicDark : _classicLight,
      AppDesignStyle.native => isDark ? _nativeDark : _nativeLight,
      AppDesignStyle.stompboxGig => isDark ? _stompboxDark : _stompboxLight,
      AppDesignStyle.evenKeel => isDark ? _evenKeelDark : _evenKeelLight,
    };
  }

  // ===========================================================================
  // 1. Classic（原版掌上锡院）
  // ===========================================================================
  static const DesignTokens _classicLight = DesignTokens(
    style: AppDesignStyle.classic,
    isDark: false,
    canvas: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    clearSurface: Color(0xFFFFFFFF),
    well: Color(0xFFF3F4F6),
    hairline: Color(0xFFE5E7EB),
    rimTop: Color(0x0F000000),
    rimBottom: Color(0x0F000000),
    ink: Color(0xFF1F2937),
    inkSecondary: Color(0xFF6B7280),
    inkTertiary: Color(0xFF9CA3AF),
    accent: Color(0xFF1F2937),
    accentWash: Color(0x1A1F2937),
    ctaFill: Color(0xFF1F2937),
    ctaForeground: Color(0xFFFFFFFF),
    heroFill: Color(0xFFFFFFFF),
    heroInk: Color(0xFF1F2937),
    heroGlow: Color(0x00000000),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF10B981),
    successWash: Color(0x1A10B981),
    warning: Color(0xFFF59E0B),
    warningWash: Color(0x1AF59E0B),
    danger: Color(0xFFEF4444),
    dangerWash: Color(0x1AEF4444),
    info: Color(0xFF3B82F6),
    radiusSm: 12,
    radiusMd: 14,
    radiusLg: 20,
    radiusHero: 20,
    radiusPedal: 14,
    radiusPill: 999,
    allowRadiusScaling: true,
    borderWidth: 1,
    smallBorderWidth: 1,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0x0F000000),
    cardShadows: [
      BoxShadow(
        color: Color(0x0F000000),
        blurRadius: 2,
        spreadRadius: -1,
        offset: Offset(0, 1),
      ),
      BoxShadow(
        color: Color(0x0A000000),
        blurRadius: 4,
        offset: Offset(0, 2),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w600,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 1,
    navStyle: DesignNavStyle.classicDocked,
    accentPalette: [
      Color(0xFF3B82F6),
      Color(0xFF10B981),
      Color(0xFFF59E0B),
      Color(0xFF7C5CD6),
      Color(0xFFEC4899),
    ],
  );

  static const DesignTokens _classicDark = DesignTokens(
    style: AppDesignStyle.classic,
    isDark: true,
    canvas: Color(0xFF121212),
    surface: Color(0xFF1E1E1E),
    clearSurface: Color(0xFF1E1E1E),
    well: Color(0xFF2A2A2A),
    hairline: Color(0xFF2A2A2A),
    rimTop: Color(0x8C000000),
    rimBottom: Color(0x8C000000),
    ink: Color(0xFFFFFFFF),
    inkSecondary: Color(0xFFBDBDBD),
    inkTertiary: Color(0xFF9E9E9E),
    accent: Color(0xFF1F2937),
    accentWash: Color(0x33FFFFFF),
    ctaFill: Color(0xFF1F2937),
    ctaForeground: Color(0xFFFFFFFF),
    heroFill: Color(0xFF1E1E1E),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0x00000000),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF34D399),
    successWash: Color(0x2634D399),
    warning: Color(0xFFFBBF24),
    warningWash: Color(0x26FBBF24),
    danger: Color(0xFFF87171),
    dangerWash: Color(0x26F87171),
    info: Color(0xFF60A5FA),
    radiusSm: 12,
    radiusMd: 14,
    radiusLg: 20,
    radiusHero: 20,
    radiusPedal: 14,
    radiusPill: 999,
    allowRadiusScaling: true,
    borderWidth: 1,
    smallBorderWidth: 1,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0x1AFFFFFF),
    cardShadows: [
      BoxShadow(
        color: Color(0x4D000000),
        blurRadius: 6,
        offset: Offset(0, 2),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w600,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 1,
    navStyle: DesignNavStyle.classicDocked,
    accentPalette: [
      Color(0xFF60A5FA),
      Color(0xFF34D399),
      Color(0xFFFBBF24),
      Color(0xFFA78BFA),
      Color(0xFFF472B6),
    ],
  );

  // ===========================================================================
  // 2. Native（iOS 26 Liquid Glass · 参考 0kzh/glisse 光学材质规范）
  // ===========================================================================
  static const DesignTokens _nativeLight = DesignTokens(
    style: AppDesignStyle.native,
    isDark: false,
    canvas: Color(0xFFEEF3FA),
    surface: Color(0x99FFFFFF), // glisse --lg-glass: rgb(255 255 255 / 0.6)
    clearSurface: Color(0x47FFFFFF), // clear refractive glass
    well: Color(0x1A000000), // glisse --lg-selection: rgb(0 0 0 / 0.1)
    hairline: Color(0x263C3C43), // glisse --lg-separator: rgb(60 60 67 / 0.15)
    rimTop: Color(0xF5FFFFFF),
    rimBottom: Color(0x59FFFFFF),
    ink: Color(0xE0000000), // glisse --lg-foreground: rgb(0 0 0 / 0.88)
    inkSecondary: Color(0xFF54596A), // glisse --lg-muted: rgb(60 60 67 / 0.6)
    inkTertiary: Color(0xFF606777),
    accent: Color(0xFF0088FF), // glisse --lg-fill: #0088ff
    accentWash: Color(0x240088FF),
    ctaFill: Color(0xFF0088FF),
    ctaForeground: Color(0xFF061829),
    heroFill: Color(0x47FFFFFF),
    heroInk: Color(0xE0000000),
    heroGlow: Color(0xFF56B4FF),
    mistTop: Color(0xFFC8E4FF),
    mistMid: Color(0xFFE5ECFF),
    warmGlow: Color(0xFFFFD89E),
    success: Color(0xFF34C759), // glisse --lg-on
    successWash: Color(0x2434C759),
    warning: Color(0xFFFF9F0A),
    warningWash: Color(0x26FF9F0A),
    danger: Color(0xFFFF383C), // glisse --lg-destructive
    dangerWash: Color(0x24FF383C),
    info: Color(0xFF0088FF),
    radiusSm: 10,
    radiusMd: 24, // tiles & single-row glass panels
    radiusLg: 26, // list glass panels
    radiusHero: 28, // hero refractive panels
    radiusPedal: 24,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0.75,
    smallBorderWidth: 0.5,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: true,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0xD9FFFFFF),
    cardShadows: [
      BoxShadow(
        color: Color(0x140E1B30),
        blurRadius: 28,
        spreadRadius: -2,
        offset: Offset(0, 10),
      ),
      BoxShadow(
        color: Color(0x0A0E1B30),
        blurRadius: 4,
        offset: Offset(0, 1),
      ),
    ],
    figureWeight: FontWeight.w500,
    titleWeight: FontWeight.w600,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: true,
    dividerIndent: 58,
    dividerThickness: 0.5,
    navStyle: DesignNavStyle.nativeFloatingGlass,
    accentPalette: [
      Color(0xFF0088FF),
      Color(0xFF34C759),
      Color(0xFF5856D6),
      Color(0xFFFF9F0A),
      Color(0xFFAF52DE),
    ],
  );

  static const DesignTokens _nativeDark = DesignTokens(
    style: AppDesignStyle.native,
    isDark: true,
    canvas: Color(0xFF080C15),
    surface: Color(0x9E262A35), // glisse dark --lg-glass (~62%)
    clearSurface: Color(0x42262C3C),
    well: Color(0x26FFFFFF), // glisse dark --lg-selection: rgb(255 255 255 / 0.145)
    hairline: Color(0x29EBEBF5), // glisse dark --lg-separator
    rimTop: Color(0x4DFFFFFF),
    rimBottom: Color(0x14FFFFFF),
    ink: Color(0xFFFFFFFF),
    inkSecondary: Color(0xFFBCC4D3),
    inkTertiary: Color(0xFFA6AFC2),
    accent: Color(0xFF0A94FF), // glisse dark --lg-fill
    accentWash: Color(0x330A94FF),
    ctaFill: Color(0xFF0A94FF),
    ctaForeground: Color(0xFF10141E),
    heroFill: Color(0x42262C3C),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFF1D4ED8),
    mistTop: Color(0xFF0F254A),
    mistMid: Color(0xFF19183E),
    warmGlow: Color(0xFF0EA5E9),
    success: Color(0xFF30D158), // glisse dark --lg-on
    successWash: Color(0x2630D158),
    warning: Color(0xFFFFB340),
    warningWash: Color(0x26FFB340),
    danger: Color(0xFFFF4245), // glisse dark --lg-destructive
    dangerWash: Color(0x26FF4245),
    info: Color(0xFF0A94FF),
    radiusSm: 10,
    radiusMd: 24,
    radiusLg: 26,
    radiusHero: 28,
    radiusPedal: 24,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0.75,
    smallBorderWidth: 0.5,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: true,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0x38FFFFFF),
    cardShadows: [
      BoxShadow(
        color: Color(0x52000000),
        blurRadius: 24,
        offset: Offset(0, 10),
      ),
    ],
    figureWeight: FontWeight.w500,
    titleWeight: FontWeight.w600,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: true,
    dividerIndent: 58,
    dividerThickness: 0.5,
    navStyle: DesignNavStyle.nativeFloatingGlass,
    accentPalette: [
      Color(0xFF0A94FF),
      Color(0xFF30D158),
      Color(0xFF7D7AFF),
      Color(0xFFFFB340),
      Color(0xFFBF5AF2),
    ],
  );

  // ===========================================================================
  // 3. Stompbox Gig（docs/design/styles/stompbox-gig.md）
  // ===========================================================================
  static const DesignTokens _stompboxLight = DesignTokens(
    style: AppDesignStyle.stompboxGig,
    isDark: false,
    canvas: Color(0xFFF4F0E4),
    surface: Color(0xFFFFFFFF),
    clearSurface: Color(0xFFFFFFFF),
    well: Color(0xFFD9D9D9),
    hairline: Color(0xFF111111),
    rimTop: Color(0xFF111111),
    rimBottom: Color(0xFF111111),
    ink: Color(0xFF111111),
    inkSecondary: Color(0xFF5A574F),
    inkTertiary: Color(0xFF5A574F),
    accent: Color(0xFF111111),
    accentWash: Color(0xFFFFD21F),
    ctaFill: Color(0xFF111111),
    ctaForeground: Color(0xFFFFD21F),
    heroFill: Color(0xFF2743E8),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFFFFD21F),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF16C27A),
    successWash: Color(0xFF16C27A),
    warning: Color(0xFFFFD21F),
    warningWash: Color(0xFFFFD21F),
    danger: Color(0xFFFF5A36),
    dangerWash: Color(0xFFFF5A36),
    info: Color(0xFF2743E8),
    radiusSm: 0,
    radiusMd: 0,
    radiusLg: 0,
    radiusHero: 0,
    radiusPedal: 10,
    radiusPill: 0,
    allowRadiusScaling: false, // Hard rule: boxes stay square
    borderWidth: 2.5,
    smallBorderWidth: 2.0,
    hasCardBorder: true,
    useHardShadow: true,
    hardShadowOffset: 4,
    posterShadowOffset: 6,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFF111111),
    cardShadows: [
      BoxShadow(
        color: Color(0xFF111111),
        offset: Offset(4, 4),
        blurRadius: 0,
        spreadRadius: 0,
      ),
    ],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w800,
    useAllCapsHeadlines: true,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 2.0,
    navStyle: DesignNavStyle.stompboxBrutalistSlab,
    accentPalette: [
      stompboxCobalt,
      stompboxTomato,
      stompboxYellow,
      stompboxPink,
      stompboxGreen,
    ],
  );

  /// Stompbox Gig 深色兜底（用户主动切深色模式时保持高对比粗野海报质感）。
  static const DesignTokens _stompboxDark = DesignTokens(
    style: AppDesignStyle.stompboxGig,
    isDark: true,
    canvas: Color(0xFF111111),
    surface: Color(0xFF1C1B18),
    clearSurface: Color(0xFF1C1B18),
    well: Color(0xFF2B2A25),
    hairline: Color(0xFFF4F0E4),
    rimTop: Color(0xFFF4F0E4),
    rimBottom: Color(0xFFF4F0E4),
    ink: Color(0xFFF4F0E4),
    inkSecondary: Color(0xFFC5C0B2),
    inkTertiary: Color(0xFF9C9789),
    accent: Color(0xFFFFD21F),
    accentWash: Color(0xFF2B2A25),
    ctaFill: Color(0xFFFFD21F),
    ctaForeground: Color(0xFF111111),
    heroFill: Color(0xFF2743E8),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFFFFD21F),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF16C27A),
    successWash: Color(0xFF16C27A),
    warning: Color(0xFFFFD21F),
    warningWash: Color(0xFFFFD21F),
    danger: Color(0xFFFF5A36),
    dangerWash: Color(0xFFFF5A36),
    info: Color(0xFF4F6BFF),
    radiusSm: 0,
    radiusMd: 0,
    radiusLg: 0,
    radiusHero: 0,
    radiusPedal: 10,
    radiusPill: 0,
    allowRadiusScaling: false,
    borderWidth: 2.5,
    smallBorderWidth: 2.0,
    hasCardBorder: true,
    useHardShadow: true,
    hardShadowOffset: 4,
    posterShadowOffset: 6,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFFF4F0E4),
    cardShadows: [
      BoxShadow(
        color: Color(0xFFF4F0E4),
        offset: Offset(4, 4),
        blurRadius: 0,
        spreadRadius: 0,
      ),
    ],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w800,
    useAllCapsHeadlines: true,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 2.0,
    navStyle: DesignNavStyle.stompboxBrutalistSlab,
    accentPalette: [
      stompboxCobalt,
      stompboxTomato,
      stompboxYellow,
      stompboxPink,
      stompboxGreen,
    ],
  );

  // ===========================================================================
  // 4. Even Keel（扎染拼接 · 柔和粉彩 × 鲜艳撞色）
  // ===========================================================================
  static const DesignTokens _evenKeelLight = DesignTokens(
    style: AppDesignStyle.evenKeel,
    isDark: false,
    canvas: Color(0xFFFDF8F0),
    surface: Color(0xFFFFFFFF),
    clearSurface: Color(0xFFFFFFFF),
    well: Color(0xFFF2EBFF),
    hairline: Color(0xFFE5DCF5),
    rimTop: Color(0x00000000),
    rimBottom: Color(0x00000000),
    ink: Color(0xFF171033),
    inkSecondary: Color(0xFF5D567A),
    inkTertiary: Color(0xFF6C6383),
    accent: Color(0xFF5B3DFF),
    accentWash: Color(0xFFEBE4FF),
    ctaFill: Color(0xFFFF2E88),
    ctaForeground: Color(0xFF200318),
    heroFill: Color(0xFF171033),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFFFF2E88),
    mistTop: Color(0xFFFFE1F0),
    mistMid: Color(0xFFD8F3FF),
    warmGlow: Color(0xFFFFBE1A),
    success: Color(0xFF0EDB94),
    successWash: Color(0xFFD6FAED),
    warning: Color(0xFFFF7324),
    warningWash: Color(0xFFFFE5D3),
    danger: Color(0xFFFF2E88),
    dangerWash: Color(0xFFFFE1F0),
    info: Color(0xFF00B8FF),
    radiusSm: 15, // icon-tile
    radiusMd: 26, // list-card
    radiusLg: 28, // card
    radiusHero: 32, // hero
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0,
    smallBorderWidth: 0.5,
    hasCardBorder: false,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0x00000000),
    cardShadows: [
      BoxShadow(
        color: Color(0x145B3DFF),
        blurRadius: 18,
        offset: Offset(0, 8),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: true,
    useBareIcons: false,
    dividerIndent: 70,
    dividerThickness: 0.5,
    navStyle: DesignNavStyle.evenKeelFloatingDock,
    accentPalette: [
      Color(0xFF5B3DFF),
      Color(0xFFFF2E88),
      Color(0xFF00B8FF),
      Color(0xFFFF7324),
      Color(0xFF0EDB94),
      Color(0xFFFFBE1A),
    ],
  );

  static const DesignTokens _evenKeelDark = DesignTokens(
    style: AppDesignStyle.evenKeel,
    isDark: true,
    canvas: Color(0xFF110D20),
    surface: Color(0xFF1C1633),
    clearSurface: Color(0xFF1C1633),
    well: Color(0xFF282046),
    hairline: Color(0xFF382F5C),
    rimTop: Color(0x00000000),
    rimBottom: Color(0x00000000),
    ink: Color(0xFFF6F3FF),
    inkSecondary: Color(0xFFB5AFD1),
    inkTertiary: Color(0xFFABA3CB),
    accent: Color(0xFF8C72FF),
    accentWash: Color(0xFF2C2358),
    ctaFill: Color(0xFFFF4699),
    ctaForeground: Color(0xFF22061B),
    heroFill: Color(0xFF171033),
    heroInk: Color(0xFFF6F3FF),
    heroGlow: Color(0xFFFF2E88),
    mistTop: Color(0xFF2B143D),
    mistMid: Color(0xFF122340),
    warmGlow: Color(0xFFFF7324),
    success: Color(0xFF2AE8A8),
    successWash: Color(0xFF15372B),
    warning: Color(0xFFFF8F4A),
    warningWash: Color(0x33FF7324),
    danger: Color(0xFFFF4F9B),
    dangerWash: Color(0xFF3F172A),
    info: Color(0xFF38CCFF),
    radiusSm: 15,
    radiusMd: 26,
    radiusLg: 28,
    radiusHero: 32,
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0,
    smallBorderWidth: 0.5,
    hasCardBorder: false,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0x00000000),
    cardShadows: [
      BoxShadow(
        color: Color(0x40000000),
        blurRadius: 20,
        offset: Offset(0, 8),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: true,
    useBareIcons: false,
    dividerIndent: 70,
    dividerThickness: 0.5,
    navStyle: DesignNavStyle.evenKeelFloatingDock,
    accentPalette: [
      Color(0xFF8C72FF),
      Color(0xFFFF4699),
      Color(0xFF38CCFF),
      Color(0xFFFF8F4A),
      Color(0xFF2AE8A8),
      Color(0xFFFFCE47),
    ],
  );
}
