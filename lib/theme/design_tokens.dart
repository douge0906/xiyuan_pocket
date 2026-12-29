import 'package:flutter/material.dart';

// 风格套件来源 LikeGitYYDS / xiyuan_pocket-forked- v1.1.0 (GPL-3.0)
// https://github.com/LikeGitYYDS/xiyuan_pocket-forked-/tree/4c66894643167a12cc17d0e0a18514e96b98006b
/// Native 下的材质选项。独立保存，原有七套风格的 ID 和顺序不变。
enum NativeFinish {
  glass('glass', '液态玻璃'),
  chrome('chrome', '液态铬');

  const NativeFinish(this.id, this.label);
  final String id;
  final String label;

  static NativeFinish fromId(Object? raw) =>
      raw == glass.id ? glass : chrome;
}

/// 全局 UI 设计风格枚举。
///
/// 除默认经典风格外，内置六套完整 Stringers 移动端设计规范（见根目录 `DESIGN.md`
/// 与 `docs/design/styles/`）：
///   · [classic]      —— 掌上锡院原版简约风格（默认，100% 兼容既有习惯与回归测试）
///   · [native]       —— Native 液态玻璃 / 液态铬，共用原有导航和功能入口
///   · [stompboxGig]  —— Stompbox Gig：报刊底纸 + 2.5pt 粗黑边框 + 零模糊硬投影 + 贴纸/效果器风
///   · [evenKeel]     —— Even Keel：扎染拼接画布 + 撞色拼接卡 + 拼布缝线
///   · [bisqueDrip]   —— Bisque Drip：粗陶斑点画布 + 釉汁垂滴顶沿 + 凹印圆章
///   · [stubClub]     —— Stub Club：暖白报刊纸 + 1.5pt 细墨描边票根打孔卡 + 零投影平涂
///   · [lilacBento]   —— Lilac Bento：淡丁香画布 + 26pt 大圆角 2.5pt 粗黑框便当块 + (4,5) 实黑硬影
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
    tagline: '液态铬按钮 · 磨砂玻璃板',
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
  ),
  bisqueDrip(
    id: 'bisque-drip',
    label: 'Bisque Drip',
    englishLabel: 'Bisque Drip',
    tagline: '粗陶釉滴 · 凹印圆章',
  ),
  stubClub(
    id: 'stub-club',
    label: 'Stub Club',
    englishLabel: 'Stub Club',
    tagline: '纸拼票根 · 打孔撕线',
  ),
  lilacBento(
    id: 'lilac-bento',
    label: 'Lilac Bento',
    englishLabel: 'Lilac Bento',
    tagline: '丁香便当 · 粗框硬影',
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

/// 底部导航栏的形态枚举（当用户在导航设置中切回底部导航栏时按风格选用）。
enum DesignNavStyle {
  /// 经典贴底白条 + 轻弹性滑块。
  classicDocked,

  /// Native 悬浮磨砂玻璃胶囊 + 抬升折射透镜。
  nativeFloatingGlass,

  /// Stompbox Gig 50pt 粗野主义方格：选中拉宽为黑底黄字块，其余为黑框白方格。
  stompboxBrutalistSlab,

  /// Even Keel 悬浮扎染拼接胶囊 + 撞色高亮。
  evenKeelFloatingDock,

  /// Bisque Drip 悬浮素陶胶囊 + 铁墨选中胶囊 + 柿红釉色点缀。
  bisqueDripFloatingPill,

  /// Stub Club 悬浮纯墨纸板底栏 + 芥末黄选中胶囊。
  stubClubInkSlab,

  /// Lilac Bento 悬浮深墨胶囊 + 46pt 柠檬绿选中圆盘。
  lilacBentoInkCapsule,
}

/// 统一设计令牌快照（按风格 + 明暗亮度解析）。
///
/// 所有色值、圆角、描边宽度、投影、排版特征与导航形态均以本类作为唯一真相源，
/// 避免各页面散落硬编码十六进制色值。
@immutable
class DesignTokens {
  const DesignTokens({
    required this.style,
    this.isNativeGlass = false,
    this.isAiry = false,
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
  final bool isNativeGlass;
  final bool isAiry;
  bool get isNativeChrome => style == AppDesignStyle.native && !isNativeGlass;
  final bool isDark;

  // ---- 画布与表面 ----
  final Color canvas;
  final Color surface;
  /// 独立弹窗、输入框和普通卡片始终有自己的不透明底色。
  Color get solidSurface => Color.alphaBlend(surface, canvas);

  // 普通页面的小字号提示和按钮用可读的前景色。保留原套件画布和装饰用色。
  Color get hintInk => switch (style) {
    AppDesignStyle.native when isNativeGlass => inkTertiary,
    AppDesignStyle.native => isDark ? const Color(0xFF909AAF) : const Color(0xFF686F7C),
    AppDesignStyle.bisqueDrip => isDark ? const Color(0xFF9F917E) : const Color(0xFF776959),
    AppDesignStyle.stubClub => isDark ? const Color(0xFFA0927F) : inkTertiary,
    AppDesignStyle.lilacBento => isDark ? inkTertiary : const Color(0xFF71697E),
    _ => inkTertiary,
  };
  Color get buttonInk => style == AppDesignStyle.lilacBento ? lilacInk : ctaForeground;

  Color get actionInk => switch (style) {
    AppDesignStyle.classic when isAiry =>
      isDark ? const Color(0xFFC5B4FF) : const Color(0xFF623DCD),
    AppDesignStyle.native => isDark ? const Color(0xFF70BCFF) : const Color(0xFF0064C5),
    AppDesignStyle.evenKeel => isDark ? const Color(0xFFB7A6FF) : accent,
    AppDesignStyle.bisqueDrip => isDark ? accent : const Color(0xFFA44816),
    AppDesignStyle.stubClub => isDark ? const Color(0xFFF26449) : const Color(0xFFD03D22),
    AppDesignStyle.lilacBento => isDark ? accent : const Color(0xFFBF3821),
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

  // ---- Bisque Drip 素陶与 7 种陶瓷釉色常量 ----
  static const Color bisqueCanvas = Color(0xFFE7DCCB);
  static const Color bisqueTile = Color(0xFFF4EDE1);
  static const Color bisqueClayDeep = Color(0xFFD3C3AC);
  static const Color bisqueHairline = Color(0xFFC9B9A2);
  static const Color bisqueSpeck = Color(0xFF4A382A);
  static const Color bisqueInk = Color(0xFF2A211B);
  static const Color bisqueCream = Color(0xFFFBF5E9);
  static const Color bisqueCobalt = Color(0xFF2D4B88);
  static const Color bisqueTenmoku = Color(0xFF57301F);
  static const Color bisqueCeladon = Color(0xFF86B29B);
  static const Color bisquePersimmon = Color(0xFFCC6328);
  static const Color bisquePlum = Color(0xFF7A2E46);
  static const Color bisqueHoney = Color(0xFFD9A441);
  static const Color bisqueMatcha = Color(0xFF8A9F45);

  // ---- Stub Club 票根俱乐部纸墨与票色常量 ----
  static const Color stubCanvas = Color(0xFFF3ECDD);
  static const Color stubCanvasDeep = Color(0xFFE8DEC8);
  static const Color stubInk = Color(0xFF1D1A16);
  static const Color stubSecondary = Color(0xFF7A6F5F);
  static const Color stubTomato = Color(0xFFE4472B);
  static const Color stubMustard = Color(0xFFF2B632);
  static const Color stubCobalt = Color(0xFF2947C8);
  static const Color stubMoss = Color(0xFF2F6B4F);
  static const Color stubPink = Color(0xFFF4A9B8);

  // ---- Lilac Bento 丁香便当盒色块常量 ----
  static const Color lilacCanvas = Color(0xFFEEE8FF);
  static const Color lilacSurface = Color(0xFFFFFDF8);
  static const Color lilacInk = Color(0xFF161320);
  static const Color lilacTomato = Color(0xFFFF5A3C);
  static const Color lilacPeach = Color(0xFFFFB199);
  static const Color lilacLime = Color(0xFFD7F25A);
  static const Color lilacPurple = Color(0xFFB79CFF);
  static const Color lilacSky = Color(0xFF8FD3FF);

  /// 底部栏形态下是否采用悬浮底栏（需要底部内容留白 + extendBody）。
  bool get usesFloatingBottomDock =>
      navStyle == DesignNavStyle.nativeFloatingGlass ||
      navStyle == DesignNavStyle.evenKeelFloatingDock ||
      navStyle == DesignNavStyle.bisqueDripFloatingPill ||
      navStyle == DesignNavStyle.stubClubInkSlab ||
      navStyle == DesignNavStyle.lilacBentoInkCapsule;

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
      AppDesignStyle.stubClub => radiusLg,
      AppDesignStyle.lilacBento => isHero ? radiusHero : (isPedal ? radiusSm : radiusLg),
      AppDesignStyle.bisqueDrip => isHero ? radiusHero : radius,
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

    if (style == AppDesignStyle.lilacBento) {
      final borderColor = cardStrokeColor;
      final shadowColor = isDark ? const Color(0xFF07050E) : lilacInk;
      return BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: const Offset(4, 5),
            blurRadius: 0,
            spreadRadius: 0,
          ),
        ],
      );
    }

    if (style == AppDesignStyle.stubClub) {
      return BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: Border.all(color: cardStrokeColor, width: borderWidth),
        // Stub Club 规范：绝对零阴影、零渐变
        boxShadow: const [],
      );
    }

    if (style == AppDesignStyle.bisqueDrip) {
      return BoxDecoration(
        color: color ?? surface,
        borderRadius: BorderRadius.circular(effectiveRadius),
        border: Border.all(color: cardStrokeColor, width: borderWidth),
        boxShadow: cardShadows,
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
  static DesignTokens of(AppDesignStyle style,
      {required bool isDark,
      NativeFinish nativeFinish = NativeFinish.chrome,
      bool airyClassic = false}) {
    if (style.isClassic && airyClassic) {
      return isDark ? _airyDark : _airyLight;
    }
    return switch (style) {
      AppDesignStyle.classic => isDark ? _classicDark : _classicLight,
      AppDesignStyle.native when nativeFinish == NativeFinish.glass =>
        isDark ? _glassDark : _glassLight,
      AppDesignStyle.native => isDark ? _nativeDark : _nativeLight,
      AppDesignStyle.stompboxGig => isDark ? _stompboxDark : _stompboxLight,
      AppDesignStyle.evenKeel => isDark ? _evenKeelDark : _evenKeelLight,
      AppDesignStyle.bisqueDrip => isDark ? _bisqueDripDark : _bisqueDripLight,
      AppDesignStyle.stubClub => isDark ? _stubClubDark : _stubClubLight,
      AppDesignStyle.lilacBento => isDark ? _lilacBentoDark : _lilacBentoLight,
    };
  }

  // ===========================================================================
  // 1. Classic（原版掌上锡院）
  // ===========================================================================
  // 轻盈紫与默认经典共用尺寸、导航和圆角设置。每种亮度只创建一次。
  static final _airyLight = _airyClassic(false);
  static final _airyDark = _airyClassic(true);

  static DesignTokens _airyClassic(bool dark) {
    final base = dark ? _classicDark : _classicLight;
    Color pair(int light, int night) => Color(dark ? night : light);
    final paper = pair(0xFFFFFFFF, 0xFF202231);
    final ink = pair(0xFF202238, 0xFFF2F2FB);
    final purple = pair(0xFF7047EB, 0xFFBBA6FF);
    final line = pair(0xFFE7E8F0, 0xFF343648);
    final green = pair(0xFF08755E, 0xFF64DDBE);
    final amber = pair(0xFF995311, 0xFFFFBE7D);
    final rose = pair(0xFFB23A5C, 0xFFFF98B0);
    final blue = pair(0xFF2F65AD, 0xFF89BDFC);
    Color wash(Color c) =>
        Color.alphaBlend(c.withValues(alpha: dark ? .16 : .09), paper);
    return DesignTokens(
      style: AppDesignStyle.classic,
      isAiry: true,
      isDark: dark,
      canvas: pair(0xFFF7F7FC, 0xFF131420),
      surface: paper,
      clearSurface: paper,
      well: pair(0xFFF2F3F8, 0xFF2B2E40),
      hairline: line,
      rimTop: line,
      rimBottom: line,
      ink: ink,
      inkSecondary: pair(0xFF62677D, 0xFFB8BDD3),
      inkTertiary: pair(0xFF687087, 0xFFA6ABC2),
      accent: purple,
      accentWash: pair(0xFFEEE9FF, 0xFF3C315F),
      ctaFill: purple,
      ctaForeground: pair(0xFFFFFFFF, 0xFF251649),
      heroFill: pair(0xFFEDE9FF, 0xFF30294E),
      heroInk: ink,
      heroGlow: pair(0xFFE7EAFF, 0xFF28294D),
      mistTop: base.mistTop,
      mistMid: base.mistMid,
      warmGlow: base.warmGlow,
      success: green,
      successWash: wash(green),
      warning: amber,
      warningWash: wash(amber),
      danger: rose,
      dangerWash: wash(rose),
      info: blue,
      radiusSm: base.radiusSm,
      radiusMd: base.radiusMd,
      radiusLg: base.radiusLg,
      radiusHero: base.radiusHero,
      radiusPedal: base.radiusPedal,
      radiusPill: base.radiusPill,
      allowRadiusScaling: base.allowRadiusScaling,
      borderWidth: base.borderWidth,
      smallBorderWidth: base.smallBorderWidth,
      hasCardBorder: base.hasCardBorder,
      useHardShadow: base.useHardShadow,
      hardShadowOffset: base.hardShadowOffset,
      posterShadowOffset: base.posterShadowOffset,
      usesGlassPanels: base.usesGlassPanels,
      hasAtmosphereBackdrop: base.hasAtmosphereBackdrop,
      cardStrokeColor: dark ? const Color(0x0AFFFFFF) : const Color(0x06282059),
      cardShadows: dark
          ? const []
          : const [
              BoxShadow(
                color: Color(0x0B302C67),
                blurRadius: 14,
                spreadRadius: -6,
                offset: Offset(0, 4),
              ),
            ],
      figureWeight: base.figureWeight,
      titleWeight: base.titleWeight,
      useAllCapsHeadlines: base.useAllCapsHeadlines,
      useMonoMetadata: base.useMonoMetadata,
      splitDecimals: base.splitDecimals,
      useBareIcons: base.useBareIcons,
      dividerIndent: base.dividerIndent,
      dividerThickness: base.dividerThickness,
      navStyle: base.navStyle,
      accentPalette: [purple, green, blue, amber, rose],
    );
  }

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
  static const DesignTokens _glassLight = DesignTokens(
    style: AppDesignStyle.native,
    isNativeGlass: true,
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

  static const DesignTokens _glassDark = DesignTokens(
    style: AppDesignStyle.native,
    isNativeGlass: true,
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

  // 2. Native（液态铬金属胶囊相位仪 · Liquid Chrome Phase Pill）
  // ===========================================================================
  static const DesignTokens _nativeLight = DesignTokens(
    style: AppDesignStyle.native,
    isDark: false,
    canvas: Color(0xFFECE8E4), // frosted pearl-cream chrome studio
    surface: Color(0xBFFAF7F4), // translucent Gaussian frosted glass panel
    clearSurface: Color(0x99FFFFFF), // luminous clear frosted glass
    well: Color(0xB8E2DDD8), // frosted silver glass recess
    hairline: Color(0x334D596E), // slate chrome hairline
    rimTop: Color(0xF5FFFFFF), // Fresnel bright hairline rim
    rimBottom: Color(0x668599B8), // steel blue bounce rim
    ink: Color(0xFF141821), // obsidian chrome ink
    inkSecondary: Color(0xFF4D596E), // slate chrome
    inkTertiary: Color(0xFF7B8596),
    accent: Color(0xFF4E6890), // steel chrome blue
    accentWash: Color(0x268599B8),
    ctaFill: Color(0xFF0E121A), // obsidian void capsule
    ctaForeground: Color(0xFFF5F2F0), // bright pearl rim text
    heroFill: Color(0xFF141821),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFFE0967A), // peach chrome bounce light
    mistTop: Color(0xFF8599B8),
    mistMid: Color(0xFFCCC4BE),
    warmGlow: Color(0xFFE0967A),
    success: Color(0xFF34A876),
    successWash: Color(0x2434A876),
    warning: Color(0xFFE0967A),
    warningWash: Color(0x2EE0967A),
    danger: Color(0xFFD9534F),
    dangerWash: Color(0x24D9534F),
    info: Color(0xFF5D7AA6),
    radiusSm: 12,
    radiusMd: 22,
    radiusLg: 26,
    radiusHero: 28,
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 1.0,
    smallBorderWidth: 0.75,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: true,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0xE0FFFFFF),
    cardShadows: [
      BoxShadow(
        color: Color(0x18141C2B),
        blurRadius: 22,
        spreadRadius: -2,
        offset: Offset(0, 10),
      ),
      BoxShadow(
        color: Color(0x148599B8),
        blurRadius: 6,
        offset: Offset(0, 2),
      ),
    ],
    figureWeight: FontWeight.w600,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: true,
    dividerIndent: 58,
    dividerThickness: 0.6,
    navStyle: DesignNavStyle.nativeFloatingGlass,
    accentPalette: [
      Color(0xFF8599B8), // steel
      Color(0xFFE0967A), // peach
      Color(0xFF4D596E), // slate
      Color(0xFFCCC4BE), // cream chrome
      Color(0xFF5E78A3), // deep steel
    ],
  );

  static const DesignTokens _nativeDark = DesignTokens(
    style: AppDesignStyle.native,
    isDark: true,
    canvas: Color(0xFF07090E), // black chrome void studio
    surface: Color(0xBD191E2C), // translucent smoked obsidian glass panel
    clearSurface: Color(0x99242B3D), // frosted obsidian glass
    well: Color(0xB3222838),
    hairline: Color(0x338599B8),
    rimTop: Color(0x52F5F2F0), // silver Fresnel rim
    rimBottom: Color(0x248599B8),
    ink: Color(0xFFF5F2F0), // pearl white ink
    inkSecondary: Color(0xFFB6BCC9),
    inkTertiary: Color(0xFF7B8596),
    accent: Color(0xFF8599B8), // steel chrome
    accentWash: Color(0x338599B8),
    ctaFill: Color(0xFFE6E2DE), // pearl chrome capsule
    ctaForeground: Color(0xFF0A0D14),
    heroFill: Color(0xFF030406),
    heroInk: Color(0xFFFFFFFF),
    heroGlow: Color(0xFFE0967A),
    mistTop: Color(0xFF4D596E),
    mistMid: Color(0xFF161923),
    warmGlow: Color(0xFFE0967A),
    success: Color(0xFF52C79A),
    successWash: Color(0x2652C79A),
    warning: Color(0xFFE0967A),
    warningWash: Color(0x2EE0967A),
    danger: Color(0xFFFF6B6B),
    dangerWash: Color(0x26FF6B6B),
    info: Color(0xFF8599B8),
    radiusSm: 12,
    radiusMd: 22,
    radiusLg: 26,
    radiusHero: 28,
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 1.0,
    smallBorderWidth: 0.75,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: true,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0x38F5F2F0),
    cardShadows: [
      BoxShadow(
        color: Color(0x66000000),
        blurRadius: 24,
        offset: Offset(0, 10),
      ),
    ],
    figureWeight: FontWeight.w600,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: true,
    dividerIndent: 58,
    dividerThickness: 0.6,
    navStyle: DesignNavStyle.nativeFloatingGlass,
    accentPalette: [
      Color(0xFF8599B8),
      Color(0xFFE0967A),
      Color(0xFFCCC4BE),
      Color(0xFF6B84B0),
      Color(0xFF9EA8BA),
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

  // ===========================================================================
  // 5. Bisque Drip（docs/design/styles/bisque-drip.md · 粗陶釉滴）
  // ===========================================================================
  static const DesignTokens _bisqueDripLight = DesignTokens(
    style: AppDesignStyle.bisqueDrip,
    isDark: false,
    canvas: Color(0xFFE7DCCB),
    surface: Color(0xFFF4EDE1),
    clearSurface: Color(0xFFF4EDE1),
    well: Color(0xFFD3C3AC),
    hairline: Color(0xFFC9B9A2),
    rimTop: Color(0xA6FFFFFF),
    rimBottom: Color(0xFFC9B9A2),
    ink: Color(0xFF2A211B),
    inkSecondary: Color(0xFF716355),
    inkTertiary: Color(0xFF9C8D7C),
    accent: Color(0xFFCC6328), // Persimmon glaze
    accentWash: Color(0x26CC6328),
    ctaFill: Color(0xFF2A211B), // Ink capsule
    ctaForeground: Color(0xFFFBF5E9), // Cream
    heroFill: Color(0xFF2D4B88), // Cobalt brand pour
    heroInk: Color(0xFFFBF5E9),
    heroGlow: Color(0xFFCC6328),
    mistTop: Color(0xFFE7DCCB),
    mistMid: Color(0xFFD3C3AC),
    warmGlow: Color(0xFFCC6328),
    success: Color(0xFF8A9F45), // Matcha
    successWash: Color(0x298A9F45),
    warning: Color(0xFFD9A441), // Honey
    warningWash: Color(0x29D9A441),
    danger: Color(0xFF7A2E46), // Plum
    dangerWash: Color(0x267A2E46),
    info: Color(0xFF2D4B88), // Cobalt
    radiusSm: 18, // param-tile
    radiusMd: 22,
    radiusLg: 24, // card
    radiusHero: 24,
    radiusPedal: 18,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0.75,
    smallBorderWidth: 0.75,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: true, // Speckled bisque clay canvas
    cardStrokeColor: Color(0xFFC9B9A2),
    cardShadows: [
      BoxShadow(
        color: Color(0x295B4632), // #5B4632 16% / r12 / y7
        blurRadius: 12,
        offset: Offset(0, 7),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 18,
    dividerThickness: 0.75,
    navStyle: DesignNavStyle.bisqueDripFloatingPill,
    accentPalette: [
      bisqueCobalt,
      bisquePersimmon,
      bisqueCeladon,
      bisqueHoney,
      bisquePlum,
      bisqueMatcha,
      bisqueTenmoku,
    ],
  );

  static const DesignTokens _bisqueDripDark = DesignTokens(
    style: AppDesignStyle.bisqueDrip,
    isDark: true,
    canvas: Color(0xFF1F1915),
    surface: Color(0xFF2A231D),
    clearSurface: Color(0xFF2A231D),
    well: Color(0xFF15110E),
    hairline: Color(0xFF3D332A),
    rimTop: Color(0x33F2EADC),
    rimBottom: Color(0xFF3D332A),
    ink: Color(0xFFF2EADC),
    inkSecondary: Color(0xFFB3A593),
    inkTertiary: Color(0xFF7F7263),
    accent: Color(0xFFE5854A), // Persimmon lite
    accentWash: Color(0x33E5854A),
    ctaFill: Color(0xFFF2EADC),
    ctaForeground: Color(0xFF1F1915),
    heroFill: Color(0xFF2D4B88),
    heroInk: Color(0xFFFBF5E9),
    heroGlow: Color(0xFFE5854A),
    mistTop: Color(0xFF1F1915),
    mistMid: Color(0xFF15110E),
    warmGlow: Color(0xFFE5854A),
    success: Color(0xFFA9BC62),
    successWash: Color(0x2E8A9F45),
    warning: Color(0xFFEBC267),
    warningWash: Color(0x2ED9A441),
    danger: Color(0xFF9A4861),
    dangerWash: Color(0x337A2E46),
    info: Color(0xFF4668AE),
    radiusSm: 18,
    radiusMd: 22,
    radiusLg: 24,
    radiusHero: 24,
    radiusPedal: 18,
    radiusPill: 9999,
    allowRadiusScaling: true,
    borderWidth: 0.75,
    smallBorderWidth: 0.75,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: true,
    cardStrokeColor: Color(0xFF3D332A),
    cardShadows: [
      BoxShadow(
        color: Color(0x4D0D0906),
        blurRadius: 14,
        offset: Offset(0, 7),
      ),
    ],
    figureWeight: FontWeight.w700,
    titleWeight: FontWeight.w700,
    useAllCapsHeadlines: false,
    useMonoMetadata: false,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 18,
    dividerThickness: 0.75,
    navStyle: DesignNavStyle.bisqueDripFloatingPill,
    accentPalette: [
      Color(0xFF4668AE),
      Color(0xFFE5854A),
      Color(0xFFA9CDB8),
      Color(0xFFEBC267),
      Color(0xFF9A4861),
      Color(0xFFA9BC62),
      Color(0xFF7B4530),
    ],
  );

  // ===========================================================================
  // 6. Stub Club（docs/design/styles/stub-club.md · 票根俱乐部）
  // ===========================================================================
  static const DesignTokens _stubClubLight = DesignTokens(
    style: AppDesignStyle.stubClub,
    isDark: false,
    canvas: Color(0xFFF3ECDD),
    surface: Color(0xFFFFFFFF),
    clearSurface: Color(0xFFF3ECDD),
    well: Color(0xFFE8DEC8),
    hairline: Color(0xFF1D1A16),
    rimTop: Color(0xFF1D1A16),
    rimBottom: Color(0xFF1D1A16),
    ink: Color(0xFF1D1A16),
    inkSecondary: Color(0xFF7A6F5F),
    inkTertiary: Color(0xFF7A6F5F),
    accent: Color(0xFFE4472B), // Tomato
    accentWash: Color(0xFFF2B632), // Mustard
    ctaFill: Color(0xFF1D1A16), // Ink (never full-width tomato per spec)
    ctaForeground: Color(0xFFF3ECDD),
    heroFill: Color(0xFFE4472B),
    heroInk: Color(0xFFF3ECDD),
    heroGlow: Color(0xFFF2B632),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF2F6B4F), // Moss
    successWash: Color(0x262F6B4F),
    warning: Color(0xFFF2B632), // Mustard
    warningWash: Color(0x33F2B632),
    danger: Color(0xFFE4472B), // Tomato
    dangerWash: Color(0x24E4472B),
    info: Color(0xFF2947C8), // Cobalt
    radiusSm: 10, // badge
    radiusMd: 14, // tile
    radiusLg: 14, // ticket
    radiusHero: 14,
    radiusPedal: 14,
    radiusPill: 9999,
    allowRadiusScaling: false, // Ticket notches & outlines stay locked
    borderWidth: 1.5,
    smallBorderWidth: 1.5,
    hasCardBorder: true,
    useHardShadow: false, // Zero shadow per spec
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFF1D1A16),
    cardShadows: [],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w900,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 1.5,
    navStyle: DesignNavStyle.stubClubInkSlab,
    accentPalette: [
      stubTomato,
      stubMustard,
      stubCobalt,
      stubMoss,
      stubPink,
    ],
  );

  static const DesignTokens _stubClubDark = DesignTokens(
    style: AppDesignStyle.stubClub,
    isDark: true,
    canvas: Color(0xFF1A1714),
    surface: Color(0xFF26211C),
    clearSurface: Color(0xFF26211C),
    well: Color(0xFF332C25),
    hairline: Color(0xFFE8DEC8),
    rimTop: Color(0xFFE8DEC8),
    rimBottom: Color(0xFFE8DEC8),
    ink: Color(0xFFF3ECDD),
    inkSecondary: Color(0xFFB8AA96),
    inkTertiary: Color(0xFF8F8270),
    accent: Color(0xFFE4472B),
    accentWash: Color(0xFFF2B632),
    ctaFill: Color(0xFFF2B632),
    ctaForeground: Color(0xFF1D1A16),
    heroFill: Color(0xFFE4472B),
    heroInk: Color(0xFFF3ECDD),
    heroGlow: Color(0xFFF2B632),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFF3D8A66),
    successWash: Color(0x333D8A66),
    warning: Color(0xFFF2B632),
    warningWash: Color(0x33F2B632),
    danger: Color(0xFFE4472B),
    dangerWash: Color(0x33E4472B),
    info: Color(0xFF4C6BE8),
    radiusSm: 10,
    radiusMd: 14,
    radiusLg: 14,
    radiusHero: 14,
    radiusPedal: 14,
    radiusPill: 9999,
    allowRadiusScaling: false,
    borderWidth: 1.5,
    smallBorderWidth: 1.5,
    hasCardBorder: true,
    useHardShadow: false,
    hardShadowOffset: 0,
    posterShadowOffset: 0,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFFE8DEC8),
    cardShadows: [],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w900,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 1.5,
    navStyle: DesignNavStyle.stubClubInkSlab,
    accentPalette: [
      stubTomato,
      stubMustard,
      stubCobalt,
      stubMoss,
      stubPink,
    ],
  );

  // ===========================================================================
  // 7. Lilac Bento（docs/design/styles/lilac-bento.md · 丁香便当盒）
  // ===========================================================================
  static const DesignTokens _lilacBentoLight = DesignTokens(
    style: AppDesignStyle.lilacBento,
    isDark: false,
    canvas: Color(0xFFEEE8FF),
    surface: Color(0xFFFFFDF8),
    clearSurface: Color(0xFFFFFDF8),
    well: Color(0xFFE2D9FF),
    hairline: Color(0xFF161320),
    rimTop: Color(0xFF161320),
    rimBottom: Color(0xFF161320),
    ink: Color(0xFF161320),
    inkSecondary: Color(0xB3161320), // Ink at 70%
    inkTertiary: Color(0x8C161320),
    accent: Color(0xFFFF5A3C), // Tomato
    accentWash: Color(0xFFD7F25A), // Lime selected fill
    ctaFill: Color(0xFFFF5A3C),
    ctaForeground: Color(0xFFFFFDF8),
    heroFill: Color(0xFFFF5A3C),
    heroInk: Color(0xFFFFFDF8),
    heroGlow: Color(0xFFD7F25A),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFFD7F25A), // Lime
    successWash: Color(0xFFD7F25A),
    warning: Color(0xFFFFB199), // Peach
    warningWash: Color(0xFFFFB199),
    danger: Color(0xFFFF5A3C), // Tomato
    dangerWash: Color(0xFFFF5A3C),
    info: Color(0xFF8FD3FF), // Sky
    radiusSm: 22, // tile-small
    radiusMd: 22,
    radiusLg: 26, // tile
    radiusHero: 26,
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: false, // 26pt chunky bricks stay uniform
    borderWidth: 2.5,
    smallBorderWidth: 2.0,
    hasCardBorder: true,
    useHardShadow: true,
    hardShadowOffset: 4, // x=4, y=5 in cardDecoration
    posterShadowOffset: 5,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFF161320),
    cardShadows: [
      BoxShadow(
        color: Color(0xFF161320),
        offset: Offset(4, 5),
        blurRadius: 0,
        spreadRadius: 0,
      ),
    ],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w800,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 2.0,
    navStyle: DesignNavStyle.lilacBentoInkCapsule,
    accentPalette: [
      lilacTomato,
      lilacLime,
      lilacPurple,
      lilacSky,
      lilacPeach,
    ],
  );

  static const DesignTokens _lilacBentoDark = DesignTokens(
    style: AppDesignStyle.lilacBento,
    isDark: true,
    canvas: Color(0xFF141022),
    surface: Color(0xFF201A34),
    clearSurface: Color(0xFF201A34),
    well: Color(0xFF2C2446),
    hairline: Color(0xFFEEE8FF),
    rimTop: Color(0xFFEEE8FF),
    rimBottom: Color(0xFFEEE8FF),
    ink: Color(0xFFFFFDF8),
    inkSecondary: Color(0xFFC8BFE6),
    inkTertiary: Color(0xFF958AB8),
    accent: Color(0xFFFF5A3C),
    accentWash: Color(0xFFD7F25A),
    ctaFill: Color(0xFFFF5A3C),
    ctaForeground: Color(0xFFFFFDF8),
    heroFill: Color(0xFFFF5A3C),
    heroInk: Color(0xFFFFFDF8),
    heroGlow: Color(0xFFD7F25A),
    mistTop: Color(0x00000000),
    mistMid: Color(0x00000000),
    warmGlow: Color(0x00000000),
    success: Color(0xFFD7F25A),
    successWash: Color(0xFFD7F25A),
    warning: Color(0xFFFFB199),
    warningWash: Color(0xFFFFB199),
    danger: Color(0xFFFF5A3C),
    dangerWash: Color(0xFFFF5A3C),
    info: Color(0xFF8FD3FF),
    radiusSm: 22,
    radiusMd: 22,
    radiusLg: 26,
    radiusHero: 26,
    radiusPedal: 22,
    radiusPill: 9999,
    allowRadiusScaling: false,
    borderWidth: 2.5,
    smallBorderWidth: 2.0,
    hasCardBorder: true,
    useHardShadow: true,
    hardShadowOffset: 4,
    posterShadowOffset: 5,
    usesGlassPanels: false,
    hasAtmosphereBackdrop: false,
    cardStrokeColor: Color(0xFFEEE8FF),
    cardShadows: [
      BoxShadow(
        color: Color(0xFF07050E),
        offset: Offset(4, 5),
        blurRadius: 0,
        spreadRadius: 0,
      ),
    ],
    figureWeight: FontWeight.w900,
    titleWeight: FontWeight.w800,
    useAllCapsHeadlines: false,
    useMonoMetadata: true,
    splitDecimals: false,
    useBareIcons: false,
    dividerIndent: 0,
    dividerThickness: 2.0,
    navStyle: DesignNavStyle.lilacBentoInkCapsule,
    accentPalette: [
      lilacTomato,
      lilacLime,
      lilacPurple,
      lilacSky,
      lilacPeach,
    ],
  );
}
