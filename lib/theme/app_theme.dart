import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/ui_prefs.dart';
import '../widgets/liquid_chrome.dart';
import 'design_tokens.dart';
import 'page_tint.dart';

export 'design_tokens.dart';

class AppTheme {
  /// 全局界面风格和单独保存的 Native 材质。
  static final ValueNotifier<AppDesignStyle> styleNotifier =
      ValueNotifier<AppDesignStyle>(AppDesignStyle.classic);

  static final nativeFinishNotifier = ValueNotifier(NativeFinish.chrome);
  static final _airyClassic = ValueNotifier(false);
  static final appearance = Listenable.merge([
    styleNotifier,
    nativeFinishNotifier,
    _airyClassic,
  ]);

  /// 仅经典风格读取试用开关。离开经典时保留选择，不干预其他风格。
  static bool get isAiry => designStyle.isClassic && _airyClassic.value;
  static bool get _customClassic =>
      designStyle.isClassic && !_airyClassic.value;

  static void setAiryClassic(bool enabled) {
    if (_airyClassic.value == enabled) return;
    _lightCache = null;
    _darkCache = null;
    _airyClassic.value = enabled;
    refreshSystemOverlay();
  }

  static NativeFinish get nativeFinish => nativeFinishNotifier.value;

  static void setNativeFinish(NativeFinish finish) {
    if (nativeFinish == finish) return;
    _lightCache = null;
    _darkCache = null;
    nativeFinishNotifier.value = finish;
    refreshSystemOverlay();
  }

  static AppDesignStyle get designStyle => styleNotifier.value;

  static void setDesignStyle(AppDesignStyle style) {
    if (styleNotifier.value == style) return;
    _lightCache = null;
    _darkCache = null;
    styleNotifier.value = style;
    refreshSystemOverlay();
  }

  /// 当前设计风格在指定亮度下的完整令牌。
  static DesignTokens tokensFor(bool isDark) => DesignTokens.of(designStyle,
      isDark: isDark,
      nativeFinish: nativeFinish,
      airyClassic: _airyClassic.value);

  static bool get _effectiveIsDark {
    switch (modeNotifier.value) {
      case ThemeMode.dark:
        return true;
      case ThemeMode.light:
        return false;
      case ThemeMode.system:
        try {
          return WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark;
        } catch (_) {
          return false;
        }
    }
  }

  /// 默认主题色（墨黑）。
  static const Color defaultPrimary = Color(0xFF1F2937);

  /// 当前主题色（v1.8.0 支持自定义，见设置页「主题色 · 实验性」）。
  ///
  /// ⚠️ 这里从 `static const` 改成了 getter —— 因此**不能再用于 const 上下文**，
  ///    使用处若写了 `const` 需去掉（编译器会报错提示，不会静默出错）。
  static final ValueNotifier<Color> primaryNotifier =
      ValueNotifier<Color>(defaultPrimary);

  static Color get primaryColor => _customClassic
      ? primaryNotifier.value
      : tokensFor(_effectiveIsDark).accent;

  /// 带底色的控件按实际填色选择黑白前景，避免深色风格的亮黄底配白字。
  static Color foregroundOn(Color fill) =>
      fill.computeLuminance() > .179 ? Colors.black : Colors.white;

  static Color get onPrimaryColor => isAiry || designStyle == AppDesignStyle.stompboxGig
      ? tokensFor(_effectiveIsDark).ctaForeground
      : foregroundOn(primaryColor);

  /// 可选的预设主题色（设计取舍：均为足够深的色，可配白字，
  /// 保证导航选中态、按钮文字的可读性）。
  static const List<(String, Color)> primaryPresets = [
    ('墨黑', Color(0xFF1F2937)),   // 默认
    ('小鹿紫', Color(0xFF7C5CD6)), // 呼应吉祥物
    ('学院蓝', Color(0xFF185FA5)),
    ('松绿', Color(0xFF0F6E56)),
    ('暖橙', Color(0xFFB45309)),
    ('玫红', Color(0xFFBE185D)),
  ];

  static void setPrimary(Color c) {
    if (primaryNotifier.value != c) primaryNotifier.value = c;
  }

  /// 明暗各存一个渐变种子。RGB 表示色调，alpha 表示浓度，不能直接绘制。
  static final ValueNotifier<Color?> backgroundNotifier =
      ValueNotifier<Color?>(null);

  /// **深色模式**用的页面背景色（2026-11-03 新增）。null = 跟随 [scaffoldDark]。
  static final ValueNotifier<Color?> backgroundDarkNotifier =
      ValueNotifier<Color?>(null);

  static void setBackground(Color? c) {
    if (backgroundNotifier.value != c) {
      backgroundNotifier.value = c;
      // 系统手势条的颜色也跟着背景走，否则页面变了、底部还是老色带。
      refreshSystemOverlay();
    }
  }

  static void setBackgroundDark(Color? c) {
    if (backgroundDarkNotifier.value != c) {
      backgroundDarkNotifier.value = c;
      refreshSystemOverlay();
    }
  }

  static Color? backgroundSeed(bool dark) =>
      (dark ? backgroundDarkNotifier : backgroundNotifier).value;

  /// 实色表面与手势条衔接渐变末端，绝不把半透明的种子色交给 Scaffold。
  static Color classicCanvas(bool dark) {
    if (isAiry) return tokensFor(dark).canvas;
    return PageTint.gradient(backgroundSeed(dark), dark)?.colors.last ??
        (dark ? scaffoldDark : backgroundColor);
  }

  static const Color backgroundColor = Color(0xFFFFFFFF);

  // ---------------------------------------------------------------------------
  // 语义色板（v1.0.0 收敛）
  //
  // 此前全工程散落 707 处 `0xFF......` 字面量 + 351 处 `Colors.grey.shade*`，
  // 同一个色值在几十个文件里各写一遍，改配色要全工程搜替换。
  // 这里把**经统计确认的高频色值**提升为具名常量，值与原字面量完全一致
  // （纯改名，不改任何视觉）。
  //
  // 明暗配对采用 `context.surfaceColor` 这类扩展一次性给出，
  // 替代 90 处重复的 `Theme.of(context).brightness == Brightness.dark` 三元式。
  // ---------------------------------------------------------------------------

  /// 暗色下的表面色（卡片 / 弹窗底色）。原 0xFF1E1E1E。
  static const Color surfaceDark = Color(0xFF1E1E1E);

  /// 暗色下的页面底色（比表面更深）。原 0xFF121212。
  static const Color scaffoldDark = Color(0xFF121212);

  /// 亮色下正文/标题色。原 0xFF1F2937。
  static const Color textPrimaryLight = Color(0xFF1F2937);

  /// 亮色下次级文字。原 0xFF6B7280。
  static const Color textSecondaryLight = Color(0xFF6B7280);

  /// 亮色下更弱的提示文字（占位符 / 箭头）。原 0xFF9CA3AF。
  static const Color textTertiaryLight = Color(0xFF9CA3AF);

  /// 亮色下正文（比标题浅一档）。原 0xFF374151。
  static const Color textBodyLight = Color(0xFF374151);

  /// 成功 / 已绑定 / 通过。原 0xFF10B981。
  static const Color success = Color(0xFF10B981);

  /// 警告 / 进行中 / 积分。原 0xFFF59E0B。
  static const Color warning = Color(0xFFF59E0B);

  /// 危险 / 删除 / 未读点。原 0xFFEF4444。
  static const Color danger = Color(0xFFEF4444);

  /// 信息 / 链接类强调。原 0xFF3B82F6。
  static const Color info = Color(0xFF3B82F6);

  /// 亮色下描边。原 0xFFE5E7EB。
  static const Color borderLight = Color(0xFFE5E7EB);

  /// 暗色下描边 / 次级背景。原 0xFF2A2A2A。
  /// 2026-12-08：在 #1E1E1E 卡片上几乎看不见，提到 0xFF3A3A3E。
  static const Color borderDark = Color(0xFF3A3A3E);

  /// 亮色下轻填充（输入框底 / 未选中态）。原 0xFFF3F4F6。
  static const Color fillLight = Color(0xFFF3F4F6);

  // ---------------------------------------------------------------------------
  // 设计令牌（v1.6.2 统一）：圆角 / 间距 / 字号
  //
  // 为什么要收敛：全工程原有 18 种圆角、19 种竖直间距、26 种字号 ——
  // 相近的数值（12/13/14、6/8/10）混用会让界面「差一点点整齐」，
  // 而这正是「看起来不正规」的根因。收敛后每类只保留 3~4 档语义。
  //
  // ⚠️ 收敛原则：**只统一「语义相同」的用法**。
  //    以下刻意保留不动：
  //    · 圆形头像、开关这类由尺寸决定的圆角（如 width/2）；
  //    · 进度条、Chrome 式 pill（999）等由形状决定的取值。
  // ---------------------------------------------------------------------------

  /// 圆角（Radius）：小控件 / 卡片 / 大容器 三档。
  ///
  /// - [radiusSm] 24 — 小控件：标签、chip、小按钮
  /// - [radiusMd] 14 — 常规卡片、输入框、弹窗条目（**最常用**）
  /// - [radiusLg] 20 — 大容器、底部弹层、强调卡
  // 🔴 2026-10-13：圆角改为**可全局缩放**（设置 → 外观 → 圆角）。
  //
  // 做法：三个基准值仍是 12/14/20，但乘一个全局缩放系数。所有用到圆角的地方
  // 统一走这三个 getter（脚本把 95 处 `BorderRadius.circular(12|14|20)` 字面量
  // 全部换成了 getter），改缩放系数 + 通知重建 = 全 App 圆角一起变。
  //
  // 为什么能用 getter 而不是 const：改之前已确认**没有任何一处**在 const 上下文
  // 里用这三个值（唯一一处 const BorderRadius.vertical 已一并去掉 const）。
  /// 默认圆角缩放。
  ///
  /// 2026-10-24 曾改为 0.55（「最小」—— 视觉上趋近直角）；
  /// **2026-11-02 按用户审批 D1 恢复为 1.0**，即三档回到设计稿原值
  /// （sm 12 / md 14 / lg 20）。想回到偏直角的观感，改这一个数即可。
  ///
  /// 未手动调过的用户一律用它；调过的用户以存盘值为准。
  static const double defaultRadiusScale = 1.0;

  /// 滑杆可调范围：0.2（趋近直角）~ 1.6（很圆润）。
  static const double minRadiusScale = 0.2;
  static const double maxRadiusScale = 1.6;

  static double _radiusScale = defaultRadiusScale;

  /// 全局圆角缩放。
  static double get radiusScale => _radiusScale;

  /// 圆角缩放变化通知：main.dart 监听它做整树重建（与 [modeNotifier] 同一套路）。
  static final ValueNotifier<double> radiusNotifier =
      ValueNotifier<double>(defaultRadiusScale);

  static void setRadiusScale(double s) {
    final v = s.clamp(minRadiusScale, maxRadiusScale);
    if ((v - _radiusScale).abs() < 0.001) return;
    _radiusScale = v;
    // 🔴 v1.0.9：主题缓存必须一起失效。
    //    `_buildTheme` 里 5 处用了 `radiusMd`（SnackBar / ElevatedButton / 输入框描边），
    //    但缓存 key 只含 主色 ^ 背景 ^ 字体 → 拖圆角滑杆后卡片（widget 层直接读
    //    getter）立刻变圆，按钮/输入框/SnackBar 却纹丝不动，直到重启。
    _lightCache = null;
    _darkCache = null;
    radiusNotifier.value = v;
  }

  static double radiusSmRaw = 12;
  static double radiusMdRaw = 14;
  static double radiusLgRaw = 20;

  static double get radiusSm {
    if (designStyle.isClassic) {
      return (radiusSmRaw * _radiusScale).roundToDouble();
    }
    final t = tokensFor(_effectiveIsDark);
    return t.allowRadiusScaling
        ? (t.radiusSm * _radiusScale).roundToDouble()
        : t.radiusSm;
  }

  static double get radiusMd {
    if (designStyle.isClassic) {
      return (radiusMdRaw * _radiusScale).roundToDouble();
    }
    final t = tokensFor(_effectiveIsDark);
    return t.allowRadiusScaling
        ? (t.radiusMd * _radiusScale).roundToDouble()
        : t.radiusMd;
  }

  static double get radiusLg {
    if (designStyle.isClassic) {
      return (radiusLgRaw * _radiusScale).roundToDouble();
    }
    final t = tokensFor(_effectiveIsDark);
    return t.allowRadiusScaling
        ? (t.radiusLg * _radiusScale).roundToDouble()
        : t.radiusLg;
  }

  /// 常用圆角对象（省去每次 `BorderRadius.circular(...)`）。
  static BorderRadius get radiusSmAll => BorderRadius.all(Radius.circular(radiusSm));
  static BorderRadius get radiusMdAll => BorderRadius.all(Radius.circular(radiusMd));
  static BorderRadius get radiusLgAll => BorderRadius.all(Radius.circular(radiusLg));

  /// 间距（Gap）：4 的倍数，四档。
  ///
  /// - [gapXs] 4  — 紧邻元素（图标与文字之间）
  /// - [gapSm] 8  — 同组元素
  /// - [gapMd] 12 — 组与组之间（**最常用**）
  /// - [gapLg] 16 — 区块之间
  /// - [gapXl] 24 — 大分区之间
  static const double gapXs = 4;
  static const double gapSm = 8;
  static const double gapMd = 12;
  static const double gapLg = 16;
  static const double gapXl = 24;

  /// 字号（FontSize）：六档语义层级。
  ///
  /// - [fontCaption] 11 — 角标、辅助说明
  /// - [fontSmall] 12.5 — 次要信息
  /// - [fontBody] 14 — 正文（**最常用**）
  /// - [fontTitle] 16 — 小标题 / 列表主标题
  /// - [fontHeading] 18 — 区块标题
  /// - [fontDisplay] 24 — 页面大标题
  static const double fontCaption = 11;
  static const double fontSmall = 12.5;
  static const double fontBody = 14;
  static const double fontTitle = 16;
  static const double fontHeading = 18;
  static const double fontDisplay = 24;

  /// 特大标题（2026-11-03 新增，UI P0）。
  ///
  /// 首页「掌上锡院」31px 原本是三处硬编码里最突出的一处。它不是任一层级，
  /// 是**展示性大字**（一个页面只出现一次），故单独给一档，不与 fontDisplay(24) 混。
  /// 补这一档之后，「改字号」才真正不需要再动页面文件。
  static const double fontHero = 31;

  /// 行高（2026-11-03 新增，UI P0）。
  ///
  /// 中文正文行高比西文需要更松：1.5 是正文，1.2 是标题，1.0 是单行大字。
  /// 散写 1.15 / 1.3 / 1.4 会让「同一段话在不同位置看起来疏密不一样」。
  static const double lineBody = 1.5;
  static const double lineTitle = 1.2;
  static const double lineTight = 1.0;

  // ---------------------------------------------------------------------------
  // 动效令牌（2026-11-03 新增，UI P0，来自 docs/UI_POLISH_PLAN.md 4.3）
  //
  // 原来散写 Duration(milliseconds: 180) / 220 / 250 / 300 共 28 处，
  // 同一个「淡入」在三个页面是三档速度 —— 用户感受不到差别，但会觉得「有点不齐」。
  // ---------------------------------------------------------------------------

  /// 快速反馈：按钮按下、勾选、开关。
  static const Duration durFast = Duration(milliseconds: 120);

  /// 常规过渡：内容淡入淡出、卡片展开。
  static const Duration durBase = Duration(milliseconds: 200);

  /// 较慢过渡：页面内大块内容切换。
  static const Duration durSlow = Duration(milliseconds: 320);

  /// 标准缓动：进入用 easeOutCubic（快出慢收），符合「东西飞过来减速停下」的直觉。
  static const Curve curveStandard = Curves.easeOutCubic;

  // 可观察主题模式，用于运行时切换
  static final ValueNotifier<ThemeMode> modeNotifier = ValueNotifier<ThemeMode>(ThemeMode.light);

  static ThemeMode get currentMode => modeNotifier.value;

  static void setMode(ThemeMode mode) {
    if (modeNotifier.value != mode) {
      modeNotifier.value = mode;
      _setSystemOverlay(mode);
    }
  }

  static void _setSystemOverlay(ThemeMode mode) {
    // 「跟随系统」时按系统当前亮度算状态栏图标颜色。
    final brightness = switch (mode) {
      ThemeMode.dark => Brightness.dark,
      ThemeMode.light => Brightness.light,
      ThemeMode.system => WidgetsBinding.instance.platformDispatcher
              .platformBrightness ==
          Brightness.dark
          ? Brightness.dark
          : Brightness.light,
    };
    final isDark = brightness == Brightness.dark;
    final navBar = designStyle.isClassic
        ? classicCanvas(isDark)
        : tokensFor(isDark).canvas;
    SystemChrome.setSystemUIOverlayStyle(_systemBars(isDark, navBar));
  }

  // Android 上 AppBar 也可能提供底部系统栏样式，避免默认黑底覆盖浅色主题。
  static SystemUiOverlayStyle _systemBars(bool dark, Color canvas) {
    final icons = dark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: icons,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: canvas,
      systemNavigationBarIconBrightness: icons,
    );
  }

  /// 背景色变更后重算系统栏配色（背景与明暗是两条独立的通知线）。
  static void refreshSystemOverlay() => _setSystemOverlay(modeNotifier.value);

  // 主题缓存（v1.9.1 性能修复）
  //
  // ⚠️ 原来这两个是**纯 getter**，每次访问都重新构造整个 ThemeData
  //    （含 ColorScheme.fromSeed —— 要做色彩算法推导，很贵）。
  //    MaterialApp 每次 build 都会取它，于是「相同主题也生成新对象」，
  //    新对象会让整棵依赖主题的组件树重建 —— 这是「进 App 变慢」的主因之一。
  // 现改为：仅当主题色变化时才重建，其余时候复用同一个实例。
  static ThemeData? _lightCache;
  static ThemeData? _darkCache;
  static int _lightKey = -1;
  static int _darkKey = -1;

  /// 字体族进缓存 key 的低位扰动（2026-11-03）。
  ///
  /// 换字体必须让 `_buildTheme` 重跑，否则缓存命中会返回旧字体，
  /// 用户会以为「字体设置没生效」。
  static int get _fontKey => UiPrefs.fontFamily.hashCode & 0xFFFF;

  static ThemeData get lightTheme {
    // 缓存 key 同时含主题色、背景色、字体与 UI 设计风格
    final bg = backgroundNotifier.value?.toARGB32() ?? -1;
    final bgDark = backgroundDarkNotifier.value?.toARGB32() ?? -1;
    final styleKey = designStyle.index * 7919;
    final key =
        primaryColor.toARGB32() ^ (bg * 97) ^ (bgDark * 31) ^ _fontKey ^ styleKey;
    if (_lightCache == null || _lightKey != key) {
      _lightKey = key;
      _lightCache = _buildTheme(Brightness.light);
    }
    return _lightCache!;
  }

  static ThemeData get darkTheme {
    final styleKey = designStyle.index * 7919;
    final key = primaryColor.toARGB32() ^
        (backgroundDarkNotifier.value?.toARGB32() ?? -1) * 31 ^
        _fontKey ^
        styleKey;
    if (_darkCache == null || _darkKey != key) {
      _darkKey = key;
      _darkCache = _buildTheme(Brightness.dark);
    }
    return _darkCache!;
  }

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final style = designStyle;
    final t = tokensFor(isDark);
    final customClassic = _customClassic;
    final activePrimary = customClassic ? primaryNotifier.value : t.accent;
    final onPrimary = t.isAiry || style == AppDesignStyle.stompboxGig
        ? t.ctaForeground
        : foregroundOn(activePrimary);
    final action =
        customClassic ? (isDark ? t.ink : activePrimary) : t.actionInk;
    final ctaBg = customClassic ? activePrimary : t.ctaFill;
    final ctaFg = customClassic ? Colors.white : t.buttonInk;
    final buttonRadius = switch (style) {
      AppDesignStyle.classic => radiusMd,
      AppDesignStyle.native => t.radiusPill,
      AppDesignStyle.stompboxGig => 0.0,
      AppDesignStyle.evenKeel => t.radiusPill,
      AppDesignStyle.bisqueDrip => t.radiusPill,
      AppDesignStyle.stubClub => 18.0,
      AppDesignStyle.lilacBento => t.radiusPill,
    };
    final isNativeChrome = t.isNativeChrome;
    final dialogBg = t.isNativeGlass
        ? (isDark ? const Color(0xFF1F1F23) : const Color(0xFFFBFBFA))
        : isNativeChrome
        ? (isDark ? const Color(0xE8171C2A) : const Color(0xE8F8F5F2))
        : (customClassic
            ? (isDark ? const Color(0xFF1E1E1E) : Colors.white)
            : t.surface);
    final hasHardBorder = style == AppDesignStyle.stompboxGig ||
        style == AppDesignStyle.stubClub ||
        style == AppDesignStyle.lilacBento;
    final dialogRadius = switch (style) {
      AppDesignStyle.stompboxGig => 0.0,
      AppDesignStyle.stubClub => 14.0,
      AppDesignStyle.lilacBento => 26.0,
      AppDesignStyle.bisqueDrip => 24.0,
      AppDesignStyle.native => t.isNativeGlass ? radiusLg : 26.0,
      _ => radiusLg,
    };
    final snackBg = switch (style) {
      AppDesignStyle.stompboxGig => DesignTokens.stompboxInk,
      AppDesignStyle.bisqueDrip => DesignTokens.bisqueInk,
      AppDesignStyle.stubClub => DesignTokens.stubInk,
      AppDesignStyle.lilacBento => DesignTokens.lilacInk,
      AppDesignStyle.native when isNativeChrome => const Color(0xEA121723),
      _ => isDark ? const Color(0xFF2C2C2C) : t.ink,
    };
    final snackFg = switch (style) {
      AppDesignStyle.stompboxGig => DesignTokens.stompboxYellow,
      AppDesignStyle.bisqueDrip => DesignTokens.bisqueCream,
      AppDesignStyle.stubClub => DesignTokens.stubCanvas,
      AppDesignStyle.lilacBento => DesignTokens.lilacLime,
      AppDesignStyle.native when isNativeChrome => LiquidChromePalette.rimBright,
      _ => Colors.white,
    };
    final scaffoldBg = customClassic ? classicCanvas(isDark) : t.canvas;
    // 2026-11-03：全局字体族。空串 = 跟随系统默认中文字体。
    final family = UiPrefs.fontFamily;
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: family.isEmpty ? null : family,
      colorScheme: ColorScheme.fromSeed(
        seedColor: activePrimary,
        brightness: brightness,
      ).copyWith(
        primary: activePrimary,
        onPrimary: onPrimary,
        primaryContainer: activePrimary,
        onPrimaryContainer: onPrimary,
        surface: customClassic
            ? (isDark ? surfaceDark : Colors.white)
            : t.solidSurface,
        onSurface: t.ink,
        outline: t.hairline,
        secondaryContainer: customClassic
            ? (isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF2F2F5))
            : t.well,
        onSecondaryContainer: customClassic
            ? (isDark ? const Color(0xFFEDEDED) : const Color(0xFF1F2937))
            : t.ink,
      ),
      scaffoldBackgroundColor: scaffoldBg,
      switchTheme: SwitchThemeData(
        trackColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? action : t.well),
        thumbColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected)
                ? foregroundOn(action)
                : t.inkSecondary),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.selected) ? Colors.transparent : t.hairline),
      ),
      dividerTheme: DividerThemeData(
        color: t.hairline,
        thickness: t.dividerThickness,
        space: 1,
      ),
      // 2026-10-20：选择类弹窗统一底色（M3 默认会叠一层 surfaceTint，看起来发灰）
      dialogTheme: DialogTheme(
        backgroundColor: dialogBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(dialogRadius),
          side: hasHardBorder
              ? BorderSide(color: t.cardStrokeColor, width: t.borderWidth)
              : (style == AppDesignStyle.bisqueDrip
                  ? BorderSide(color: t.cardStrokeColor, width: t.borderWidth)
                  : (isNativeChrome
                      ? BorderSide(
                          color: isDark
                              ? LiquidChromePalette.rimBright
                                  .withValues(alpha: 0.24)
                              : Colors.white.withValues(alpha: 0.90),
                          width: 1.1,
                        )
                      : (t.isAiry
                          ? BorderSide(color: t.hairline)
                          : BorderSide.none))),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: dialogBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(
              style == AppDesignStyle.stompboxGig ? 0 : (isNativeChrome ? 28 : radiusLg),
            ),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: dialogBg,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig ? 0 : (isNativeChrome ? 18 : radiusMd),
          ),
          side: isNativeChrome
              ? BorderSide(
                  color: isDark
                      ? LiquidChromePalette.rimBright.withValues(alpha: 0.22)
                      : Colors.white.withValues(alpha: 0.88),
                  width: 1.0,
                )
              : BorderSide.none,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: snackBg,
        contentTextStyle: TextStyle(
          fontSize: fontBody,
          height: lineBody,
          fontWeight: hasHardBorder ? FontWeight.w800 : FontWeight.w400,
          color: snackFg,
        ),
        actionTextColor: snackFg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig
                ? 0
                : (isNativeChrome ? 18 : radiusMd),
          ),
          side: style == AppDesignStyle.stompboxGig
              ? const BorderSide(color: DesignTokens.stompboxYellow, width: 2)
              : (style == AppDesignStyle.lilacBento
                  ? const BorderSide(color: DesignTokens.lilacLime, width: 2)
                  : (isNativeChrome
                      ? BorderSide(
                          color: LiquidChromePalette.steel.withValues(alpha: 0.55),
                          width: 1.0,
                        )
                      : BorderSide.none)),
        ),
        insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        elevation: hasHardBorder ? 0 : 4,
        showCloseIcon: false,
      ),
      appBarTheme: AppBarTheme(
        centerTitle: true,
        elevation: 0,
        backgroundColor: customClassic
            ? (isDark ? const Color(0xFF1E1E1E) : Colors.transparent)
            : Colors.transparent,
        systemOverlayStyle: t.isAiry
            ? _systemBars(isDark, t.canvas)
            : (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark),
        foregroundColor: customClassic
            ? (isDark ? Colors.white : activePrimary)
            : t.ink,
        surfaceTintColor: Colors.transparent,
        shadowColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: isNativeChrome ? Colors.transparent : ctaBg,
          foregroundColor: isNativeChrome ? LiquidChromePalette.rimBright : ctaFg,
          elevation: 0,
          shadowColor: Colors.transparent,
          side: hasHardBorder
              ? BorderSide(color: t.cardStrokeColor, width: t.borderWidth)
              : BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
          textStyle: TextStyle(
            fontSize: t.isNativeGlass ? 16 : (isNativeChrome ? 15 : 14),
            fontWeight: hasHardBorder ? FontWeight.w900 : FontWeight.w600,
          ),
        ).copyWith(
          backgroundBuilder: isNativeChrome
              ? (ctx, states, child) => liquidChromeButtonBackgroundBuilder(
                    ctx,
                    states,
                    child,
                    tone: LiquidChromeMetalTone.solid,
                    borderRadius: buttonRadius,
                  )
              : null,
        ),
      ),
      outlinedButtonTheme: isNativeChrome
          ? OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: t.ink,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(buttonRadius),
                ),
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                textStyle: const TextStyle(
                  inherit: false,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ).copyWith(
                backgroundBuilder: (ctx, states, child) =>
                    liquidChromeButtonBackgroundBuilder(
                  ctx,
                  states,
                  child,
                  tone: LiquidChromeMetalTone.silver,
                  borderRadius: buttonRadius,
                ),
              ),
            )
          : null,
      textButtonTheme: isNativeChrome
          ? TextButtonThemeData(
              style: TextButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: t.ink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(buttonRadius),
                ),
                padding:
                    const EdgeInsets.symmetric(vertical: 9, horizontal: 14),
                textStyle: const TextStyle(
                  inherit: false,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ).copyWith(
                backgroundBuilder: (ctx, states, child) =>
                    liquidChromeButtonBackgroundBuilder(
                  ctx,
                  states,
                  child,
                  tone: LiquidChromeMetalTone.silver,
                  borderRadius: buttonRadius,
                ),
              ),
            )
          : TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: action)),
      iconButtonTheme: isNativeChrome
          ? IconButtonThemeData(
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: t.ink,
                shape: const CircleBorder(),
              ).copyWith(
                backgroundBuilder: (ctx, states, child) =>
                    liquidChromeButtonBackgroundBuilder(
                  ctx,
                  states,
                  child,
                  tone: LiquidChromeMetalTone.silver,
                  borderRadius: 999,
                ),
              ),
            )
          : null,
      floatingActionButtonTheme: isNativeChrome
          ? FloatingActionButtonThemeData(
              backgroundColor: const Color(0xFF1A2232),
              foregroundColor: LiquidChromePalette.rimBright,
              elevation: 4,
              shape: CircleBorder(
                side: BorderSide(
                  color: LiquidChromePalette.rimBright.withValues(alpha: 0.72),
                  width: 1.2,
                ),
              ),
            )
          : null,
      chipTheme: ChipThemeData(
        backgroundColor: customClassic
            ? (isDark ? const Color(0xFF1A1A1A) : Colors.white)
            : (style == AppDesignStyle.stompboxGig ? t.surface : t.well),
        selectedColor: customClassic
            ? (isDark
                ? Colors.white.withValues(alpha: 0.16)
                : activePrimary.withValues(alpha: 0.10))
            : (style == AppDesignStyle.stompboxGig
                ? t.ctaFill
                : t.accentWash),
        // Flutter 的 ChoiceChip 用 secondaryLabelStyle 绘制选中标签。
        // 海报方案日夜反转底色时，文字要一起反转。
        secondaryLabelStyle: customClassic
            ? null
            : TextStyle(
                color: style == AppDesignStyle.stompboxGig
                    ? t.ctaForeground
                    : t.ink,
                fontWeight: FontWeight.w600,
              ),
        disabledColor: customClassic
            ? (isDark ? const Color(0xFF1A1A1A) : Colors.white)
            : t.well,
        side: style == AppDesignStyle.evenKeel
            ? BorderSide.none
            : BorderSide(
                color: isNativeChrome ? t.rimTop : t.hairline,
                width: style == AppDesignStyle.stompboxGig
                    ? t.smallBorderWidth
                    : 1,
              ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig
                ? 0
                : (style.isClassic ? radiusLg : t.radiusPill),
          ),
        ),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: isNativeChrome ? Colors.transparent : ctaBg,
          foregroundColor: isNativeChrome ? LiquidChromePalette.rimBright : ctaFg,
          disabledBackgroundColor:
              isNativeChrome ? Colors.transparent : ctaBg.withValues(alpha: 0.35),
          disabledForegroundColor:
              (isNativeChrome ? LiquidChromePalette.rimBright : ctaFg)
                  .withValues(alpha: 0.7),
          side: hasHardBorder
              ? BorderSide(color: t.cardStrokeColor, width: t.borderWidth)
              : BorderSide.none,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(buttonRadius),
          ),
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 18),
          textStyle: TextStyle(
            fontSize: t.isNativeGlass ? 16 : (isNativeChrome ? 15 : 14),
            fontWeight: hasHardBorder ? FontWeight.w900 : FontWeight.w600,
          ),
        ).copyWith(
          backgroundBuilder: isNativeChrome
              ? (ctx, states, child) => liquidChromeButtonBackgroundBuilder(
                    ctx,
                    states,
                    child,
                    tone: LiquidChromeMetalTone.solid,
                    borderRadius: buttonRadius,
                  )
              : null,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: customClassic
            ? (isDark ? const Color(0xFF2C2C2C) : Colors.white)
            : (isNativeChrome
                ? (isDark
                    ? const Color(0x9E191F2E)
                    : const Color(0xB8FFFFFF))
                : (style == AppDesignStyle.evenKeel ? t.well : t.surface)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig ? 0 : radiusMd,
          ),
          borderSide: BorderSide(
            color: isNativeChrome ? t.rimTop : t.hairline,
            width: style == AppDesignStyle.stompboxGig ? t.smallBorderWidth : 1,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig ? 0 : radiusMd,
          ),
          borderSide: BorderSide(
            color: style == AppDesignStyle.evenKeel
                ? Colors.transparent
                : (isNativeChrome ? t.rimTop : t.hairline),
            width: style == AppDesignStyle.stompboxGig ? t.smallBorderWidth : 1,
          ),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(
            style == AppDesignStyle.stompboxGig ? 0 : radiusMd,
          ),
          borderSide: BorderSide(
            color: activePrimary,
            width: style == AppDesignStyle.stompboxGig ? t.borderWidth : 1.5,
          ),
        ),
        hintStyle: TextStyle(color: t.hintInk),
      ),
      cardColor: t.solidSurface,
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: customClassic
            ? (isDark ? const Color(0xFF1E1E1E) : Colors.white)
            : t.surface,
        selectedItemColor: activePrimary,
        unselectedItemColor: t.hintInk,
      ),
    );
  }

  /// 卡片阴影（2026-11-03 改多层，替代 1px 硬边框）。
  ///
  /// 🔴 **为什么要改**：原来是单层 `alpha 0.04 / blur 20` —— 在浅色背景上
  /// 几乎不可见，等于「没有纵深」；而 `AppCard` 同时又画了 1px
  /// `borderColor`（浅色 `#E5E7EB`），那是一道硬线，等于「不轻盈」。
  /// 两个都想占，结果两头不占：卡片既没有浮起来的层次，又有生硬的框。
  ///
  /// 现在按「隐形描边 + 双层纵深」来：
  /// 1. `spreadRadius: 1 / blur 0` 做 6% 黑的一圈「隐形描边」，替代硬边框
  ///    —— 它比 `Border.all` 柔和，且随圆角走，不会在深色下变脏。
  /// 2. `0 1 2 -1` 贴边微影，负责「卡片有一点点厚度」。
  /// 3. `0 2 4` 柔和外扩，负责「离开背景」。
  ///
  /// 深色模式下黑色阴影天然不可见，所以改用更深的黑 + 更大 blur，
  /// 靠 `cardShadowFor(context.isDark)` 区分。
  static List<BoxShadow> get cardShadow => cardShadowFor(false);

  /// 🔴 2026-11-03 修「多处边框出现消失部分边线」：描边必须画在**内侧**。
  ///
  /// 上一版把「隐形描边」做成了 `BoxShadow(blurRadius: 0, spreadRadius: 1)`,
  /// 也就是**盒子外侧扩 1px 的黑圈**。它有两个必坏场景：
  /// 1. 父级有裁剪（`ListView` 默认 `clipBehavior: Clip.hardEdge`、
  ///    `ClipRRect`、`Clip.hardEdge`）：外扩那 1px 直接被切掉 ——
  ///    于是卡片「上边有、下边没」「左边有、右边没」，正是用户看到的样子。
  /// 2. 相邻卡片贴得近时，两圈外扩阴影互相覆盖，中间那道边时有时无。
  ///
  /// `Border.all` 画在盒子**内侧**，无论父级怎么裁剪都不会丢。
  /// 所以：**轮廓回退到 `Border.all`，阴影只负责纵深**。
  /// 颜色不用 `borderColor`（那道硬线太脏），改用 6% 黑 / 深色 10% 白，
  /// 观感与上一版想要的「隐形描边」一致，但永远不丢边。
  static Color cardStrokeColor(bool isDark) => tokensFor(isDark).cardStrokeColor;

  /// 按明暗与当前设计风格返回卡片阴影。
  static List<BoxShadow> cardShadowFor(bool isDark) =>
      tokensFor(isDark).cardShadows;
}

/// 主题便捷读取（v1.0.0；多风格扩展）。
///
/// 替代全工程重复的 `Theme.of(context).brightness == Brightness.dark` 三元式，
/// 并自动对齐当前选中的 [AppDesignStyle]。
extension AppThemeContext on BuildContext {
  /// 当前是否深色模式。
  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// 当前激活的 UI 设计风格。
  AppDesignStyle get designStyle => AppTheme.designStyle;

  /// 当前激活风格 + 明暗亮度下的设计令牌。
  DesignTokens get tokens => AppTheme.tokensFor(isDark);

  /// 表面色（卡片 / 弹窗底）。
  Color get surfaceColor => AppTheme._customClassic
      ? (isDark ? AppTheme.surfaceDark : Colors.white)
      : tokens.solidSurface;

  /// 卡片底色：语义上等同 [surfaceColor]。
  Color get cardColor => surfaceColor;

  /// 文字和线性图标绘制在页面底色上，不能沿用经典深色按钮的填色。
  Color get actionColor => AppTheme._customClassic
      ? (isDark ? textPrimary : AppTheme.primaryColor)
      : tokens.actionInk;

  /// 页面底色：经典模式下支持用户自选背景色，设计风格下采用对应画布色。
  Color get scaffoldColor =>
      designStyle.isClassic ? AppTheme.classicCanvas(isDark) : tokens.canvas;

  /// 主文字色。
  Color get textPrimary => AppTheme._customClassic
      ? (isDark ? Colors.white : AppTheme.textPrimaryLight)
      : tokens.ink;

  /// 次级文字色。
  Color get textSecondary => AppTheme._customClassic
      ? (isDark ? Colors.grey.shade400 : AppTheme.textSecondaryLight)
      : tokens.inkSecondary;

  /// 更弱的提示文字。
  Color get textTertiary => AppTheme._customClassic
      ? (isDark ? Colors.grey.shade500 : AppTheme.textTertiaryLight)
      : tokens.hintInk;

  /// 描边 / 分隔线色。
  Color get borderColor => AppTheme._customClassic
      ? (isDark ? AppTheme.borderDark : AppTheme.borderLight)
      : tokens.hairline;

  Color get successColor => AppTheme._customClassic
      ? (isDark ? const Color(0xFF34D399) : AppTheme.success)
      : tokens.success;

  Color get warningColor => AppTheme._customClassic
      ? (isDark ? const Color(0xFFFBBF24) : AppTheme.warning)
      : tokens.warning;

  Color get dangerColor => AppTheme._customClassic
      ? (isDark ? const Color(0xFFF87171) : AppTheme.danger)
      : tokens.danger;

  Color get infoColor => AppTheme._customClassic
      ? (isDark ? const Color(0xFF60A5FA) : AppTheme.info)
      : tokens.info;

  /// 服务/工具图标底。
  Color get iconTintBg => AppTheme._customClassic
      ? AppTheme.primaryColor.withValues(alpha: isDark ? 0.20 : 0.10)
      : tokens.accentWash;

  /// 卡片/弹窗里第二层的浅底色（槽 / 轨道 / 未选中底）。
  Color get subtleFill => AppTheme._customClassic
      ? (isDark ? AppTheme.borderDark : AppTheme.fillLight)
      : tokens.well;
}
