import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../services/haptics.dart';
import '../services/ui_prefs.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';
import '../theme/app_theme.dart';
import 'bisque_drip_chrome.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';

/// 侧边磁吸快捷灵动条（Edge Magnetic Quick-Access Island）。
///
/// 完整保留参考实现 `edge-magnetic-quick-island.tsx` 的物理参数、几何轮廓与缓动曲线：
///   · 240 Hz 子步半隐式欧拉弹簧积分（`isl: k=290 c=17`, `mag: k=320 c=26`,
///     `sheet: k=170 c=22`, `selGlow: k=300 c=30`）
///   · 右侧屏幕边缘凹-凸融合液态曲线（`rc = min(depth * 0.4, 26)`, `rv = min(depth * 0.6, 40)`）
///   · 手指磁吸高斯隆起（`σ = 50pt`, `pull = clamp((W - 33 - fx) * 0.55, 0, 36)`）
///   · 磁吸项高斯放大（`σ = 36pt`, `scale = 1 + 0.42 * m * gg`）与相邻推开（`σ = 80pt`, `15pt`）
///   · 抛物弧线飞入展开页（`sin(fly * pi) * -24 * (isSel ? 1.6 : 1)`）
///   · 零新增第三方依赖：纯 Flutter `Ticker` + `CustomPainter` + `HapticFeedback`。
///
/// 交互手势：
///   1. 在屏幕右缘按住并上下滑动 → 灵动条从右边缘液态流出，图标磁吸放大并左侧浮出页面名胶囊，松手即切页并回缩；
///   2. 按住右缘向左深拉（超过 `150pt`）→ 灵动条向左充气展开为快捷导航面板，点选任意页即切换；
///   3. 轻点右缘呼吸抓手条 → 弹出灵动条并保持展开，直接点选图标切页，点空白处或空闲 4 秒自动回缩。
class EdgeMagneticNavIsland extends StatefulWidget {
  const EdgeMagneticNavIsland({
    super.key,
    required this.visible,
    required this.current,
    required this.onSelect,
    this.enableIdleBreathing = true,
  });

  final List<NavPage> visible;
  final NavPage current;
  final ValueChanged<NavPage> onSelect;

  /// 是否在抓手出现时播放一次呼吸提示。跟随减弱动效设置。
  final bool enableIdleBreathing;

  @override
  State<EdgeMagneticNavIsland> createState() => _EdgeMagneticNavIslandState();
}

// -----------------------------------------------------------------------------
// 物理弹簧与几何常量（完整保留自参考实现）
// -----------------------------------------------------------------------------
const double _kSpacing = 52.0;
const double _kAvatarR = 19.0;
const double _kBaseDepth = 66.0;
const double _kRowH = 58.0;
const double _kRowGap = 10.0;
const double _kPadX = 26.0;
const List<double> _kShadowW = <double>[3, 6, 9.5, 13.5, 18, 23, 29, 36];

double _clamp(double v, double a, double b) => v < a ? a : (v > b ? b : v);
double _lerp(double a, double b, double t) => a + (b - a) * t;
double _smooth(double t) {
  final x = _clamp(t, 0, 1);
  return x * x * (3 - 2 * x);
}

class _Spring {
  _Spring(this.k, this.c);

  final double k;
  final double c;
  double x = 0;
  double v = 0;
  double target = 0;

  void step(double h) {
    final a = -k * (x - target) - c * v;
    v += a * h;
    x += v * h;
  }

  void snapToTarget() {
    x = target;
    v = 0;
  }

  bool get isSettled => (x - target).abs() < 0.0008 && v.abs() < 0.002;
}

class _Ripple {
  _Ripple(this.x, this.y, this.t);
  final double x;
  final double y;
  final double t;
}

class _Geo {
  const _Geo({
    required this.depth,
    required this.halfH,
    required this.bulge,
    required this.fy,
    required this.centerY,
  });

  final double depth;
  final double halfH;
  final double bulge;
  final double fy;
  final double centerY;

  double base(double e) {
    if (e <= 0 || depth <= 0) return 0;
    final rc = math.min(depth * 0.4, 26.0);
    final rv = math.min(depth * 0.6, 40.0);
    if (e < rc) {
      return rc - math.sqrt(math.max(0.0, rc * rc - e * e));
    }
    if (e < rc + rv) {
      final q = rv - (e - rc);
      return depth - rv + math.sqrt(math.max(0.0, rv * rv - q * q));
    }
    return depth;
  }

  double profile(double y) {
    final b = base(halfH - (y - centerY).abs());
    if (b <= 0) return 0;
    final dy = y - fy;
    return b +
        bulge * math.exp((-dy * dy) / (2 * 50 * 50)) * (b / math.max(depth, 1));
  }
}

class _ItemState {
  const _ItemState({
    required this.x,
    required this.y,
    required this.scale,
    required this.opacity,
    required this.ring,
  });

  final double x;
  final double y;
  final double scale;
  final double opacity;
  final double ring;
}

/// 导航岛在当前设计风格下的自适应材质与造型包。
@immutable
class _IslandPalette {
  const _IslandPalette({
    required this.style,
    required this.isDark,
    required this.islandFill,
    this.islandGradient,
    required this.borderColor,
    required this.borderWidth,
    required this.useHardShadow,
    required this.zeroShadow,
    required this.squareBadges,
    required this.showGlazeGloss,
    required this.showStitchSeam,
    required this.showDashedTear,
    required this.rimTop,
    required this.rimAccent,
    required this.accent,
    required this.activeDisc,
    required this.activeIcon,
    required this.idleIcon,
    required this.grabberFill,
    required this.grabberBorder,
    required this.labelFill,
    required this.labelText,
    required this.labelBorder,
    required this.rowFill,
    required this.rowText,
    required this.rowSubText,
    required this.shadowColor,
    required this.itemColors,
  });

  final AppDesignStyle style;
  final bool isDark;
  final Color islandFill;
  final List<Color>? islandGradient;
  final Color borderColor;
  final double borderWidth;
  final bool useHardShadow;
  final bool zeroShadow;
  final bool squareBadges;
  final bool showGlazeGloss;
  final bool showStitchSeam;
  final bool showDashedTear;
  final Color rimTop;
  final Color rimAccent;
  final Color accent;
  final Color activeDisc;
  final Color activeIcon;
  final Color idleIcon;
  final Color grabberFill;
  final Color grabberBorder;
  final Color labelFill;
  final Color labelText;
  final Color labelBorder;
  final Color rowFill;
  final Color rowText;
  final Color rowSubText;
  final Color shadowColor;
  final List<Color> itemColors;

  static _IslandPalette of(DesignTokens t, Color primaryColor) {
    switch (t.style) {
      case AppDesignStyle.bisqueDrip:
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: BisqueGlaze.cobalt.base,
          islandGradient: [
            BisqueGlaze.cobalt.lite,
            BisqueGlaze.cobalt.base,
            BisqueGlaze.cobalt.deep,
          ],
          borderColor: DesignTokens.bisqueCream.withValues(alpha: 0.35),
          borderWidth: 1.0,
          useHardShadow: false,
          zeroShadow: false,
          squareBadges: false,
          showGlazeGloss: true,
          showStitchSeam: false,
          showDashedTear: false,
          rimTop: DesignTokens.bisqueCream.withValues(alpha: 0.45),
          rimAccent: DesignTokens.bisquePersimmon.withValues(alpha: 0.55),
          accent: DesignTokens.bisquePersimmon,
          activeDisc: DesignTokens.bisquePersimmon,
          activeIcon: DesignTokens.bisqueCream,
          idleIcon: DesignTokens.bisqueCream,
          grabberFill: DesignTokens.bisquePersimmon,
          grabberBorder: DesignTokens.bisqueCream.withValues(alpha: 0.72),
          labelFill: DesignTokens.bisqueInk,
          labelText: DesignTokens.bisqueCream,
          labelBorder: DesignTokens.bisqueHairline,
          rowFill: DesignTokens.bisqueCream.withValues(alpha: 0.14),
          rowText: DesignTokens.bisqueCream,
          rowSubText: DesignTokens.bisqueCream.withValues(alpha: 0.72),
          shadowColor: const Color(0xFF2A180D),
          itemColors: const [
            Color(0xFF57301F),
            Color(0xFFCC6328),
            Color(0xFF86B29B),
            Color(0xFFD9A441),
            Color(0xFF7A2E46),
          ],
        );
      case AppDesignStyle.stubClub:
        final paper =
            t.isDark ? const Color(0xFF26211C) : StubClubPalette.canvas;
        final stroke =
            t.isDark ? StubClubPalette.canvasDeep : StubClubPalette.ink;
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: paper,
          borderColor: stroke,
          borderWidth: 1.8,
          useHardShadow: false,
          zeroShadow: true, // Stub Club 规范：严格零阴影
          squareBadges: false,
          showGlazeGloss: false,
          showStitchSeam: false,
          showDashedTear: true, // 垂直虚线撕票纹
          rimTop: stroke,
          rimAccent: StubClubPalette.tomato,
          accent: StubClubPalette.tomato,
          activeDisc: StubClubPalette.mustard,
          activeIcon: StubClubPalette.ink,
          idleIcon: stroke,
          grabberFill: t.isDark ? StubClubPalette.mustard : StubClubPalette.ink,
          grabberBorder: StubClubPalette.tomato,
          labelFill: StubClubPalette.mustard,
          labelText: StubClubPalette.ink,
          labelBorder: StubClubPalette.ink,
          rowFill: stroke.withValues(alpha: 0.08),
          rowText: stroke,
          rowSubText: t.inkSecondary,
          shadowColor: Colors.transparent,
          itemColors: const [
            StubClubPalette.tomato,
            StubClubPalette.cobalt,
            StubClubPalette.mustard,
            StubClubPalette.moss,
            StubClubPalette.pink,
          ],
        );
      case AppDesignStyle.lilacBento:
        final stroke =
            t.isDark ? LilacBentoPalette.canvas : LilacBentoPalette.ink;
        final bg = t.isDark ? const Color(0xFF201A34) : LilacBentoPalette.cream;
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: bg,
          borderColor: stroke,
          borderWidth: 2.5,
          useHardShadow: true, // (4, 5) 零模糊硬影
          zeroShadow: false,
          squareBadges: false,
          showGlazeGloss: false,
          showStitchSeam: false,
          showDashedTear: false,
          rimTop: stroke,
          rimAccent: LilacBentoPalette.lime,
          accent: LilacBentoPalette.tomato,
          activeDisc: LilacBentoPalette.lime,
          activeIcon: LilacBentoPalette.ink,
          idleIcon: stroke,
          grabberFill: LilacBentoPalette.lime,
          grabberBorder: LilacBentoPalette.ink,
          labelFill: LilacBentoPalette.lime,
          labelText: LilacBentoPalette.ink,
          labelBorder: LilacBentoPalette.ink,
          rowFill: (t.isDark ? Colors.white : LilacBentoPalette.lilac)
              .withValues(alpha: t.isDark ? 0.10 : 0.34),
          rowText: stroke,
          rowSubText: t.inkSecondary,
          shadowColor:
              t.isDark ? const Color(0xFF07050E) : LilacBentoPalette.ink,
          itemColors: const [
            LilacBentoPalette.tomato,
            LilacBentoPalette.lilac,
            LilacBentoPalette.sky,
            LilacBentoPalette.lime,
            LilacBentoPalette.peach,
          ],
        );
      case AppDesignStyle.stompboxGig:
        final stroke =
            t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk;
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill:
              t.isDark ? const Color(0xFF1C1B18) : DesignTokens.stompboxCanvas,
          borderColor: stroke,
          borderWidth: 2.5,
          useHardShadow: true, // 零模糊硬黑投影
          zeroShadow: false,
          squareBadges: true, // 0px 硬朗方格图标
          showGlazeGloss: false,
          showStitchSeam: false,
          showDashedTear: false,
          rimTop: stroke,
          rimAccent: DesignTokens.stompboxYellow,
          accent: DesignTokens.stompboxYellow,
          activeDisc:
              t.isDark ? DesignTokens.stompboxYellow : DesignTokens.stompboxInk,
          activeIcon:
              t.isDark ? DesignTokens.stompboxInk : DesignTokens.stompboxYellow,
          idleIcon: stroke,
          grabberFill: DesignTokens.stompboxYellow,
          grabberBorder: DesignTokens.stompboxInk,
          labelFill: DesignTokens.stompboxInk,
          labelText: DesignTokens.stompboxYellow,
          labelBorder: stroke,
          rowFill: stroke.withValues(alpha: 0.08),
          rowText: stroke,
          rowSubText: t.inkSecondary,
          shadowColor: stroke,
          itemColors: const [
            DesignTokens.stompboxCobalt,
            DesignTokens.stompboxTomato,
            DesignTokens.stompboxGreen,
            DesignTokens.stompboxPink,
            DesignTokens.stompboxYellow,
          ],
        );
      case AppDesignStyle.evenKeel:
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: const Color(0xFF171033),
          islandGradient: const [
            TieDyePalette.deepIndigo,
            TieDyePalette.indigo,
            Color(0xFF7B1F6E),
            Color(0xFF103E66),
          ],
          borderColor: Colors.white.withValues(alpha: 0.35),
          borderWidth: 1.0,
          useHardShadow: false,
          zeroShadow: false,
          squareBadges: false,
          showGlazeGloss: false,
          showStitchSeam: true, // 扎染手工拼布虚缝线
          showDashedTear: false,
          rimTop: TieDyePalette.cerulean.withValues(alpha: 0.52),
          rimAccent: TieDyePalette.magenta.withValues(alpha: 0.60),
          accent: TieDyePalette.magenta,
          activeDisc: TieDyePalette.magenta,
          activeIcon: Colors.white,
          idleIcon: Colors.white,
          grabberFill: TieDyePalette.indigo,
          grabberBorder: Colors.white.withValues(alpha: 0.78),
          labelFill: const Color(0xFF171033),
          labelText: Colors.white,
          labelBorder: TieDyePalette.magenta,
          rowFill: Colors.white.withValues(alpha: 0.12),
          rowText: Colors.white,
          rowSubText: Colors.white.withValues(alpha: 0.68),
          shadowColor: const Color(0xFF1B0938),
          itemColors: const [
            TieDyePalette.indigo,
            TieDyePalette.magenta,
            TieDyePalette.cerulean,
            TieDyePalette.tangerine,
            TieDyePalette.mint,
          ],
        );
      case AppDesignStyle.native when t.isNativeGlass:
        return _IslandPalette(
          style: t.style, isDark: t.isDark,
          islandFill: t.solidSurface,
          islandGradient: [t.solidSurface, t.mistMid, t.solidSurface],
          borderColor: t.rimTop, borderWidth: 1,
          useHardShadow: false, zeroShadow: false, squareBadges: false,
          showGlazeGloss: true, showStitchSeam: false, showDashedTear: false,
          rimTop: t.rimTop, rimAccent: t.rimBottom,
          accent: t.accent, activeDisc: t.ctaFill, activeIcon: t.buttonInk,
          idleIcon: t.ink, grabberFill: t.actionInk, grabberBorder: t.rimTop,
          labelFill: t.solidSurface, labelText: t.ink, labelBorder: t.hairline,
          rowFill: t.well, rowText: t.ink, rowSubText: t.inkSecondary,
          shadowColor: Colors.black, itemColors: t.accentPalette,
        );
      case AppDesignStyle.native:
        // 液态铬金属胶囊相位仪风格：珠光/蜜桃/钢蓝/黑铬流动金属光泽 + 银白 Fresnel 轮廓
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: const Color(0xFF141821),
          islandGradient: t.isDark
              ? const [
                  Color(0xFF282E3D),
                  Color(0xFF4D596E),
                  Color(0xFF141821),
                  Color(0xFF06080E),
                  Color(0xFF39475E),
                ]
              : const [
                  LiquidChromePalette.pearl,
                  LiquidChromePalette.peach,
                  LiquidChromePalette.steel,
                  Color(0xFF1B2230),
                  LiquidChromePalette.steel,
                ],
          borderColor: LiquidChromePalette.rimBright.withValues(alpha: 0.85),
          borderWidth: 1.5,
          useHardShadow: false,
          zeroShadow: false,
          squareBadges: false,
          showGlazeGloss: true,
          showStitchSeam: false,
          showDashedTear: false,
          rimTop: LiquidChromePalette.rimBright.withValues(alpha: 0.88),
          rimAccent: LiquidChromePalette.peach.withValues(alpha: 0.55),
          accent: LiquidChromePalette.steel,
          activeDisc: t.isDark
              ? LiquidChromePalette.pearl
              : LiquidChromePalette.voidBlack,
          activeIcon: t.isDark
              ? LiquidChromePalette.voidBlack
              : LiquidChromePalette.rimBright,
          idleIcon: Colors.white,
          grabberFill:
              t.isDark ? LiquidChromePalette.pearl : const Color(0xFF242B3A),
          grabberBorder: LiquidChromePalette.rimBright,
          labelFill: const Color(0xFF0E121A),
          labelText: LiquidChromePalette.rimBright,
          labelBorder: LiquidChromePalette.steel.withValues(alpha: 0.72),
          rowFill: Colors.white.withValues(alpha: 0.12),
          rowText: Colors.white,
          rowSubText: Colors.white.withValues(alpha: 0.68),
          shadowColor: const Color(0xFF0B1324),
          itemColors: const [
            LiquidChromePalette.steel,
            LiquidChromePalette.peach,
            LiquidChromePalette.slate,
            LiquidChromePalette.cream,
            Color(0xFF6B84B0),
          ],
        );
      case AppDesignStyle.classic:
        final bg = t.isDark ? const Color(0xFF1C1E26) : Colors.white;
        final ink = t.isDark ? Colors.white : const Color(0xFF1F2937);
        return _IslandPalette(
          style: t.style,
          isDark: t.isDark,
          islandFill: bg,
          borderColor: t.isDark
              ? Colors.white.withValues(alpha: 0.14)
              : const Color(0xFFE5E7EB),
          borderWidth: 1.0,
          useHardShadow: false,
          zeroShadow: false,
          squareBadges: false,
          showGlazeGloss: false,
          showStitchSeam: false,
          showDashedTear: false,
          rimTop: t.isDark
              ? Colors.white.withValues(alpha: 0.24)
              : const Color(0xFFD1D5DB),
          rimAccent: primaryColor.withValues(alpha: 0.35),
          accent: primaryColor,
          activeDisc: primaryColor,
          activeIcon: Colors.white,
          idleIcon: ink,
          grabberFill: primaryColor.withValues(alpha: 0.85),
          grabberBorder: bg,
          labelFill: ink,
          labelText: bg,
          labelBorder: Colors.transparent,
          rowFill: ink.withValues(alpha: 0.06),
          rowText: ink,
          rowSubText: t.inkSecondary,
          shadowColor: const Color(0xFF111827),
          itemColors: [
            primaryColor,
            const Color(0xFF10B981),
            const Color(0xFF3B82F6),
            const Color(0xFFF59E0B),
            const Color(0xFF8B5CF6),
          ],
        );
    }
  }
}

class _EdgeMagneticNavIslandState extends State<EdgeMagneticNavIsland>
    with TickerProviderStateMixin {
  // 严格保留参考实现的弹簧参数 (k, c)
  final _Spring _isl = _Spring(290, 17);
  final _Spring _mag = _Spring(320, 26);
  final _Spring _sheet = _Spring(170, 22);
  final _Spring _selGlow = _Spring(300, 30);

  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  final List<_Ripple> _ripples = <_Ripple>[];

  late final Ticker _ticker;
  late final AnimationController _breathCtrl;
  Timer? _idleTimer;

  Duration? _lastTick;
  double _clock = 0;

  Size _viewport = Size.zero;
  double _centerY = 0;
  double _fy = 0;
  double _fx = 0;
  double _touchStartX = 0;
  double _touchStartY = 0;
  bool _grabbed = false;
  bool _touching = false;
  bool _isOpenOverlay = false;

  int _selIndex = 0;

  int get _count => widget.visible.length;

  double get _defCY => _viewport.height * 0.56;

  double _listTop(double topInset) => topInset + 72.0;

  double _rowMidY(int i, double topInset) =>
      _listTop(topInset) + i * (_kRowH + _kRowGap) + _kRowH / 2;

  @override
  void initState() {
    super.initState();
    _selIndex = _indexOfCurrent();
    _ticker = createTicker(_onTick);
    // 呼吸周期对应参考实现 sin(clock * 3.4) -> 2π/3.4 ≈ 1848ms
    _breathCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1850),
    );
  }

  // 仅在首次出现或收起面板时提示一次，静止时不持续唤醒 GPU。
  bool _hintEnabled = false;
  void _syncHint() {
    final active = widget.enableIdleBreathing && !_reduceMotion && !_isOpenOverlay;
    if (active == _hintEnabled) return;
    _hintEnabled = active;
    if (active) {
      _breathCtrl.forward(from: 0);
    } else {
      _breathCtrl.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncHint();
  }

  @override
  void didUpdateWidget(covariant EdgeMagneticNavIsland oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.visible, widget.visible)) {
      _pointer = null;
      _closeAll();
      _selIndex = _indexOfCurrent();
    } else if (oldWidget.current != widget.current && !_grabbed) {
      _selIndex = _indexOfCurrent();
    }
    _syncHint();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _ticker.dispose();
    _breathCtrl.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  int _indexOfCurrent() {
    final idx = widget.visible.indexOf(widget.current);
    return idx < 0 ? 0 : idx;
  }

  bool get _reduceMotion =>
      UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context);

  void _ensureTickerRunning() {
    if (_reduceMotion) {
      _isl.snapToTarget();
      _mag.snapToTarget();
      _sheet.snapToTarget();
      _selGlow.snapToTarget();
      _ripples.clear();
      _syncOverlayFlag();
      _paintTick.value++;
      return;
    }
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _syncOverlayFlag() {
    final open = _isl.target > 0.5 ||
        _sheet.target > 0.5 ||
        _isl.x > 0.04 ||
        _sheet.x > 0.04;
    if (open != _isOpenOverlay) {
      setState(() => _isOpenOverlay = open);
    }
    _syncHint();
  }

  void _scheduleAutoClose() {
    _idleTimer?.cancel();
    if (_isl.target > 0.5 && _sheet.target < 0.5 && !_touching) {
      _idleTimer = Timer(const Duration(milliseconds: 4200), () {
        if (!mounted || _touching) return;
        _closeAll();
      });
    }
  }

  void _closeAll() {
    _idleTimer?.cancel();
    _isl.target = 0;
    _mag.target = 0;
    _sheet.target = 0;
    _selGlow.target = 0;
    _grabbed = false;
    _touching = false;
    _ensureTickerRunning();
  }

  void _addRipple(double x, double y) {
    if (_reduceMotion) return;
    _ripples.add(_Ripple(x, y, _clock));
  }

  int _nearestIndex(double y) {
    if (_count <= 1) return 0;
    final f = (y - _centerY) / _kSpacing + (_count - 1) / 2;
    return f.round().clamp(0, _count - 1);
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTick == null
        ? 1 / 60
        : (elapsed - _lastTick!).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    if (dtRaw <= 0) return;

    final dt = math.min(dtRaw, 1 / 20);
    _clock += dt;

    // 与参考实现一致：240 Hz 子步半隐式欧拉积分
    final sub = math.max(1, (dt * 240 - 1e-6).ceil());
    final h = dt / sub;
    for (var i = 0; i < sub; i++) {
      _isl.step(h);
      _mag.step(h);
      _sheet.step(h);
      _selGlow.step(h);
    }

    while (_ripples.isNotEmpty && _clock - _ripples.first.t > 0.6) {
      _ripples.removeAt(0);
    }

    _syncOverlayFlag();
    _paintTick.value++;

    final allSettled = !_touching &&
        _ripples.isEmpty &&
        _isl.isSettled &&
        _mag.isSettled &&
        _sheet.isSettled &&
        _selGlow.isSettled;
    if (allSettled) {
      _isl.snapToTarget();
      _mag.snapToTarget();
      _sheet.snapToTarget();
      _selGlow.snapToTarget();
      _syncOverlayFlag();
      _ticker.stop();
    }
  }

  bool _startedClosed = false;
  int? _pointer;

  // 两层热区统一追踪首个触点，系统取消手势时只收起，避免误切页。
  Widget _hitArea(Size size, double topInset, Offset origin) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (_pointer != null || _count == 0) return;
          _pointer = e.pointer;
          _startedClosed = _isl.target < .5;
          _onPointerStart(origin + e.localPosition, size);
        },
        onPointerMove: (e) {
          if (_pointer == e.pointer) _onPointerMove(origin + e.localPosition);
        },
        onPointerUp: (e) {
          if (_pointer != e.pointer) return;
          _pointer = null;
          final position = origin + e.localPosition;
          _onPointerMove(position);
          _onPointerEnd(position, size, topInset);
        },
        onPointerCancel: (e) {
          if (_pointer != e.pointer) return;
          _pointer = null;
          _closeAll();
        },
      );

  void _onPointerStart(Offset globalPos, Size size) {
    final w = size.width;
    final h = size.height;
    final px = globalPos.dx;
    final py = globalPos.dy;

    _idleTimer?.cancel();
    _touching = true;
    _touchStartX = px;
    _touchStartY = py;
    _grabbed = false;
    _addRipple(px, py);

    if (_sheet.target < 0.5) {
      final islandOpen = _isl.target > 0.5;
      final nearIsland = islandOpen &&
          px > w - 120 &&
          (py - _centerY).abs() < math.max(140.0, _count * 38.0);
      if ((!islandOpen && px > w - 60) || nearIsland) {
        if (!islandOpen && _isl.x < 0.15) {
          final margin = math.min(210.0, h * 0.28);
          _centerY = _clamp(py, margin, math.max(margin, h - margin));
        }
        _isl.target = 1;
        _mag.target = 1;
        _grabbed = true;
        _fx = px;
        _fy = py;
        final n = _nearestIndex(py);
        _selIndex = n;
        Haptics.tap();
      }
    }

    _syncOverlayFlag();
    _ensureTickerRunning();
  }

  void _onPointerMove(Offset pos) {
    if (!_touching) return;
    final px = pos.dx;
    final py = pos.dy;
    if (_grabbed) {
      _fx = px;
      _fy = py;
      final n = _nearestIndex(py);
      if (n != _selIndex) {
        _selIndex = n;
        Haptics.tap();
      }
      _ensureTickerRunning();
    }
  }

  void _onPointerEnd(Offset pos, Size size, double topInset) {
    if (!_touching) return;
    final w = size.width;
    final px = pos.dx;
    final py = pos.dy;
    _touching = false;

    final moved = math.sqrt(
      math.pow(px - _touchStartX, 2) + math.pow(py - _touchStartY, 2),
    );

    if (_sheet.target > 0.5) {
      // 展开页内：检查是否点中某一行导航项
      int? hitRow;
      if (px >= _kPadX && px <= w - _kPadX) {
        for (var i = 0; i < _count; i++) {
          final mid = _rowMidY(i, topInset);
          if ((py - mid).abs() <= _kRowH / 2 + 4) {
            hitRow = i;
            break;
          }
        }
      }
      if (hitRow != null) {
        _selIndex = hitRow;
        Haptics.tap();
        widget.onSelect(widget.visible[hitRow]);
      }
      _closeAll();
      return;
    }

    if (_grabbed) {
      _mag.target = 0;
      final wasTapOnClosedGrabber = moved < 12 && _startedClosed && px > w - 56;
      if (wasTapOnClosedGrabber) {
        // 轻点右缘呼吸抓手 → 弹出保持展开，方便直接点击图标
        _centerY = _defCY;
        _fy = _centerY;
        _fx = w;
        _isl.target = 1;
        _grabbed = false;
        Haptics.tap();
        _scheduleAutoClose();
        _ensureTickerRunning();
        return;
      }

      if (px < w - 150) {
        // 向左深拉 → 充气展开完整快捷面板
        _sheet.target = 1;
        _selGlow.target = 1;
        _grabbed = false;
        Haptics.tap();
        _addRipple(px, py);
        _ensureTickerRunning();
        return;
      }

      // 磁吸滑动松手（或展开状态下点击图标）→ 立即切换至当前吸附页并丝滑回缩
      final picked = widget.visible[_selIndex.clamp(0, _count - 1)];
      Haptics.tap();
      _addRipple(px, py);
      widget.onSelect(picked);
      _closeAll();
      return;
    }

    // 非抓取态：点击岛外空白区立即收起
    if (moved < 16 && _isl.target > 0.5) {
      _closeAll();
    }
    _grabbed = false;
  }

  _Geo _makeGeo(Size size) {
    final w = size.width;
    final h = size.height;
    final sE = math.max(0.0, _sheet.x);
    final pull = _clamp((w - 33 - _fx) * 0.55, 0, 36);
    final baseHalf = math.max(96.0, (_count - 1) * (_kSpacing / 2) + 46.0);
    return _Geo(
      depth: math.max(0.0, _isl.x) * _kBaseDepth +
          _smooth(sE) * (w + 30) +
          math.max(0.0, _sheet.x - 1) * 60,
      halfH:
          baseHalf + 34 * _clamp(_isl.x, 0, 1.3) + 10 * _mag.x + sE * h * 1.7,
      bulge: math.max(0.0, _mag.x) * (8 + pull) * math.max(0.0, 1 - sE * 1.5),
      fy: _fy,
      centerY: _centerY,
    );
  }

  _ItemState _itemState(_Geo g, int i, double w, double topInset) {
    final sE = math.max(0.0, _sheet.x);
    final sS = _smooth(sE);
    const tx = _kPadX + 32;
    final ty = _rowMidY(i, topInset);
    final m = _clamp(_mag.x, 0, 1.2);
    final midIdx = (_count - 1) / 2.0;
    final by = _centerY + (i - midIdx) * _kSpacing;
    final dy = by - _fy;
    final gg = math.exp((-dy * dy) / (2 * 36 * 36));
    final push =
        m * 15 * (dy / _kSpacing) * math.exp((-dy * dy) / (2 * 80 * 80));
    final iy = by + push;
    final prof = math.min(g.profile(iy), 130.0);
    final ix = w - prof + 33 + m * gg * 4;
    final appear = _smooth((_isl.x - 0.2 - (i - midIdx).abs() * 0.08) / 0.5);
    final vis = math.max(appear, sS);
    final fly = _smooth((sE - 0.05) / 0.85);
    final arc = math.sin(fly * math.pi) * -24 * (i == _selIndex ? 1.6 : 1.0);
    final scale = _lerp((1 + 0.42 * m * gg) * (0.4 + 0.6 * vis), 1, fly);
    final focus = math.max(gg * m, math.max(1 - m * 0.55, fly));
    return _ItemState(
      x: _lerp(ix, tx, fly),
      y: _lerp(iy, ty, fly) + arc,
      scale: scale,
      opacity: _clamp(vis * (0.45 + 0.55 * focus), 0, 1),
      ring: _clamp(m * gg * (1 - fly * 2), 0, 1),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final topInset = MediaQuery.of(context).padding.top;
    final palette = _IslandPalette.of(t, AppTheme.primaryColor);
    final labels = [
      for (final p in widget.visible) S.t('nav_${p.id}'),
    ];
    final subtitles = [
      for (final p in widget.visible) _subtitleFor(p),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.width > 1 && size.height > 1) {
          final firstLayout = _viewport == Size.zero;
          _viewport = size;
          if (firstLayout || (!_touching && _isl.x < 0.01 && _sheet.x < 0.01)) {
            _centerY = _defCY;
            _fy = _centerY;
            _fx = size.width;
          }
        }

        final hitTop = _clamp(_centerY - 96, topInset + 40,
            math.max(topInset + 40, size.height - 220));

        return Stack(
          fit: StackFit.expand,
          children: [
            // 1. 展开态全屏手势层（位于绘制层下方、主页面上方；收起态通过 IgnorePointer 完全放行点击滚动）
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_isOpenOverlay,
                child: _hitArea(size, topInset, Offset.zero),
              ),
            ),

            // 2. 右边缘常驻磁吸热区（宽 36pt 贴右缘；常驻挂载避免拖拽中途被卸载断手势，
            //    仅在完整展开页覆盖全屏时忽略事件）
            Positioned(
              right: 0,
              top: hitTop,
              width: 36,
              height: 192,
              child: IgnorePointer(
                ignoring: _sheet.target > 0.5,
                child: Semantics(
                  label: '侧边快捷导航条',
                  hint: '按住上下滑动或轻点切换页面',
                  button: true,
                  child:
                      _hitArea(size, topInset, Offset(size.width - 36, hitTop)),
                ),
              ),
            ),

            // 3. 全屏灵动条与展开页矢量渲染层（纯绘制，不拦截任何手势）
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: Listenable.merge([_paintTick, _breathCtrl]),
                  builder: (context, _) {
                    final breath = _reduceMotion || !widget.enableIdleBreathing
                        ? 0.0
                        : math.sin(_breathCtrl.value * math.pi * 2);
                    final g = _makeGeo(size);
                    final items = [
                      for (var i = 0; i < _count; i++)
                        _itemState(g, i, size.width, topInset),
                    ];
                    final paintLayer = CustomPaint(
                      size: size,
                      painter: _EdgeIslandPainter(
                        pages: widget.visible,
                        labels: labels,
                        subtitles: subtitles,
                        currentIndex: _indexOfCurrent(),
                        selectedIndex:
                            _selIndex.clamp(0, math.max(0, _count - 1)),
                        geo: g,
                        items: items,
                        islX: _isl.x,
                        magX: _mag.x,
                        sheetX: _sheet.x,
                        selGlowX: _selGlow.x,
                        clock: _clock,
                        breath: breath,
                        defCY: _defCY,
                        topInset: topInset,
                        ripples: List<_Ripple>.of(_ripples),
                        palette: palette,
                      ),
                    );
                    final blurSigma = (palette.style == AppDesignStyle.native &&
                            _sheet.x > 0.02)
                        ? (_smooth(_sheet.x) * 18.0)
                        : 0.0;
                    if (blurSigma > 0.4) {
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          BackdropFilter(
                            filter: ui.ImageFilter.blur(
                              sigmaX: blurSigma,
                              sigmaY: blurSigma,
                              tileMode: TileMode.clamp,
                            ),
                            child: const SizedBox.expand(),
                          ),
                          paintLayer,
                        ],
                      );
                    }
                    return paintLayer;
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  static String _subtitleFor(NavPage page) {
    return switch (page) {
      NavPage.home => '今日课程 · 待办与日程概览',
      NavPage.message => '校园通知 · 系统动态与提醒',
      NavPage.course => '周课表 · 节次时间与教室',
      NavPage.service => '一卡通 · 电费 · 校园实用工具',
      NavPage.user => '个人主页 · 外观风格与设置',
    };
  }
}

class _EdgeIslandPainter extends CustomPainter {
  const _EdgeIslandPainter({
    required this.pages,
    required this.labels,
    required this.subtitles,
    required this.currentIndex,
    required this.selectedIndex,
    required this.geo,
    required this.items,
    required this.islX,
    required this.magX,
    required this.sheetX,
    required this.selGlowX,
    required this.clock,
    required this.breath,
    required this.defCY,
    required this.topInset,
    required this.ripples,
    required this.palette,
  });

  final List<NavPage> pages;
  final List<String> labels;
  final List<String> subtitles;
  final int currentIndex;
  final int selectedIndex;
  final _Geo geo;
  final List<_ItemState> items;
  final double islX;
  final double magX;
  final double sheetX;
  final double selGlowX;
  final double clock;
  final double breath;
  final double defCY;
  final double topInset;
  final List<_Ripple> ripples;
  final _IslandPalette palette;

  Path? _buildIslandPath(double w, double h) {
    if (geo.depth <= 0.3) return null;
    final y0 = math.max(-20.0, geo.centerY - geo.halfH);
    final y1 = math.min(h + 20.0, geo.centerY + geo.halfH);
    if (y1 <= y0) return null;

    final path = Path()..moveTo(w + 6, y0);
    final step = geo.halfH > 420 ? 3.0 : 1.0;
    var y = y0;
    while (y < y1) {
      path.lineTo(w - geo.profile(y), y);
      y += step;
    }
    path
      ..lineTo(w - geo.profile(y1), y1)
      ..lineTo(w + 6, y1)
      ..close();
    return path;
  }

  void _drawIcon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
        canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  TextPainter _layoutText(
    String text, {
    required double size,
    required FontWeight weight,
    required Color color,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final sE = math.max(0.0, sheetX);
    final sS = _smooth(sE);
    final fill = Paint()..isAntiAlias = true;
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 1. 收起态右侧呼吸抓手条（保留参考实现 46 ± 5 * br 尺寸）
    final grabberA = _clamp(1 - islX * 3, 0, 1) * (1 - _smooth(sE * 4));
    if (grabberA > 0.005) {
      final gh = 46.0 + 5.0 * breath;
      final gx = w - 8.5;
      final gy = defCY - gh / 2;
      final rrect = RRect.fromRectAndRadius(
        Rect.fromLTWH(gx, gy, 5.5, gh),
        const Radius.circular(3),
      );
      // 外微光描边确保浅/深背景下始终清晰可辨
      stroke
        ..strokeWidth = 1.2
        ..color = palette.grabberBorder.withValues(alpha: 0.45 * grabberA);
      canvas.drawRRect(rrect, stroke);
      fill.color = palette.grabberFill
          .withValues(alpha: (0.72 + 0.16 * breath) * grabberA);
      canvas.drawRRect(rrect, fill);
    }

    // 2. 液态磁吸灵动条轮廓（按当前 UI 风格切换阴影、填充材质与描边工艺）
    final path = _buildIslandPath(w, h);
    if (path != null) {
      final shadowA = 0.5 * _clamp(geo.depth / 40, 0, 1) * (1 - sS);
      if (shadowA > 0.005 && !palette.zeroShadow) {
        if (palette.useHardShadow) {
          // Stompbox Gig / Lilac Bento：零模糊实黑偏移硬影
          canvas.save();
          canvas.translate(-4.5, 5.0);
          fill.color = palette.shadowColor;
          canvas.drawPath(path, fill);
          canvas.restore();
        } else {
          canvas.save();
          canvas.translate(-6, 8);
          final per = 1 - math.pow(1 - 0.5 * shadowA, 1 / _kShadowW.length);
          stroke.color = palette.shadowColor.withValues(alpha: per.toDouble());
          for (final sw in _kShadowW) {
            stroke.strokeWidth = sw;
            canvas.drawPath(path, stroke);
          }
          canvas.restore();
        }
      }

      if (palette.islandGradient != null) {
        final gradPaint = Paint()
          ..isAntiAlias = true
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.islandGradient!,
          ).createShader(
            Rect.fromLTRB(
              math.max(0, w - math.max(geo.depth, 70)),
              math.max(0, geo.centerY - geo.halfH),
              w,
              math.min(h, geo.centerY + geo.halfH),
            ),
          );
        canvas.drawPath(path, gradPaint);
      } else {
        fill.color = palette.islandFill;
        canvas.drawPath(path, fill);
      }

      // 风格专属外廓描边 / 高光
      final so = 1 - sS;
      if (so > 0.005) {
        if (palette.useHardShadow || palette.zeroShadow) {
          stroke
            ..strokeWidth = palette.borderWidth
            ..color = palette.borderColor;
          canvas.drawPath(path, stroke);
        } else {
          final rimPaint = Paint()
            ..isAntiAlias = true
            ..style = PaintingStyle.stroke
            ..strokeWidth = palette.borderWidth
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                palette.rimTop.withValues(alpha: palette.rimTop.a * so),
                palette.rimAccent.withValues(alpha: palette.rimAccent.a * so),
                Colors.transparent,
              ],
            ).createShader(
              Rect.fromLTRB(
                  w - 140, geo.centerY - geo.halfH, w, geo.centerY + geo.halfH),
            );
          canvas.drawPath(path, rimPaint);
        }
      }

      // 3. 裁剪内容：风格肌理修饰 + 展开快捷导航列表 + 磁吸图标球
      canvas.save();
      canvas.clipPath(path);

      // 风格专属内部细部：釉面高光条 / 扎染缝线 / 票根撕线
      if (so > 0.15 && geo.depth > 20) {
        if (palette.showGlazeGloss) {
          final glossX = w - geo.depth * 0.72;
          final glossRect = RRect.fromRectAndRadius(
            Rect.fromLTWH(
              glossX,
              geo.centerY - geo.halfH * 0.45,
              3.5,
              geo.halfH * 0.62,
            ),
            const Radius.circular(3),
          );
          fill.color = Colors.white.withValues(alpha: 0.28 * so);
          canvas.drawRRect(glossRect, fill);
        } else if (palette.showStitchSeam || palette.showDashedTear) {
          final seamX = w - geo.depth * 0.84;
          final seamPaint = Paint()
            ..color = (palette.showStitchSeam
                    ? Colors.white.withValues(alpha: 0.46)
                    : palette.borderColor.withValues(alpha: 0.42))
                .withValues(alpha: 0.45 * so)
            ..strokeWidth = 1.4
            ..strokeCap = StrokeCap.round;
          var yy = geo.centerY - geo.halfH + 28;
          final endY = geo.centerY + geo.halfH - 28;
          while (yy < endY) {
            canvas.drawLine(
              Offset(seamX, yy),
              Offset(seamX, math.min(yy + 4.5, endY)),
              seamPaint,
            );
            yy += 9.5;
          }
        }
      }

      if (sE > 0.02) {
        final ta = _smooth((sE - 0.5) / 0.4);
        final glow = _clamp(selGlowX, 0, 1);
        final listTop = topInset + 72.0;
        final rowRadius = palette.squareBadges ? 0.0 : 18.0;

        if (ta > 0.005) {
          final titleTp = _layoutText(
            '快捷导航',
            size: 25,
            weight: FontWeight.w800,
            color: palette.rowText.withValues(alpha: ta),
          );
          titleTp.paint(
            canvas,
            Offset(_kPadX + 2 + (1 - ta) * 30, topInset + 22),
          );
        }

        for (var i = 0; i < pages.length; i++) {
          final a = _smooth((sE - 0.42 - i * 0.035) / 0.38);
          if (a < 0.005) continue;
          final isSel = i == selectedIndex;
          final ox = (1 - a) * 46;
          final mid = listTop + i * (_kRowH + _kRowGap) + _kRowH / 2;
          final box = RRect.fromRectAndRadius(
            Rect.fromLTWH(
                _kPadX + ox, mid - _kRowH / 2, w - _kPadX * 2, _kRowH),
            Radius.circular(rowRadius),
          );

          fill.color = palette.rowFill.withValues(
            alpha: (isSel
                    ? math.min(1.0, palette.rowFill.a * 1.7)
                    : palette.rowFill.a) *
                a,
          );
          canvas.drawRRect(box, fill);

          if ((isSel && glow > 0.005) ||
              palette.useHardShadow ||
              palette.zeroShadow) {
            stroke
              ..strokeWidth = (isSel && glow > 0.005) ? 1.8 : 1.3
              ..color = (isSel && glow > 0.005)
                  ? palette.accent.withValues(alpha: 0.9 * glow * a)
                  : palette.borderColor.withValues(alpha: 0.55 * a);
            canvas.drawRRect(box, stroke);
          }

          final tx = _kPadX + 62 + ox;
          final nameTp = _layoutText(
            labels[i],
            size: 16,
            weight: FontWeight.w700,
            color: palette.rowText.withValues(alpha: a),
          );
          nameTp.paint(canvas, Offset(tx, mid - 18));

          final subTp = _layoutText(
            subtitles[i],
            size: 12,
            weight: FontWeight.w500,
            color: palette.rowSubText.withValues(alpha: a),
          );
          subTp.paint(canvas, Offset(tx, mid + 3));

          final cx = w - 52 + ox;
          if (i == currentIndex) {
            fill.color = palette.activeDisc.withValues(alpha: a);
            if (palette.squareBadges) {
              canvas.drawRect(
                Rect.fromCenter(center: Offset(cx, mid), width: 20, height: 20),
                fill,
              );
            } else {
              canvas.drawCircle(Offset(cx, mid), 10, fill);
            }
            stroke
              ..strokeWidth = 2.0
              ..color = palette.activeIcon.withValues(alpha: a);
            canvas.drawLine(Offset(cx - 4.2, mid + 0.4),
                Offset(cx - 1.2, mid + 3.4), stroke);
            canvas.drawLine(Offset(cx - 1.2, mid + 3.4),
                Offset(cx + 4.4, mid - 3.2), stroke);
          } else {
            stroke
              ..strokeWidth = 2.0
              ..color = palette.rowText.withValues(alpha: 0.30 * a);
            canvas.drawLine(
                Offset(cx - 2, mid - 4.5), Offset(cx + 2.5, mid), stroke);
            canvas.drawLine(
                Offset(cx + 2.5, mid), Offset(cx - 2, mid + 4.5), stroke);
          }
        }
      }

      // 磁吸页面图标徽章（按当前风格自动切换圆形 / 粗野方格 / 墨框贴片 / 釉印）
      for (var i = 0; i < pages.length; i++) {
        final st = items[i];
        if (st.opacity <= 0.005) continue;

        final isCurrent = i == currentIndex;
        final isFocused = i == selectedIndex && magX > 0.2;
        final r = _kAvatarR * st.scale;
        final itemFill = palette.itemColors[i % palette.itemColors.length];

        if (st.ring > 0.005) {
          stroke
            ..strokeWidth = 1.6 * st.scale
            ..color = palette.accent.withValues(alpha: st.ring * 0.95);
          if (palette.squareBadges) {
            canvas.drawRect(
              Rect.fromCenter(
                center: Offset(st.x, st.y),
                width: (r + 3.5) * 2,
                height: (r + 3.5) * 2,
              ),
              stroke,
            );
          } else {
            canvas.drawCircle(
              Offset(st.x, st.y),
              (_kAvatarR + 3.2) * st.scale,
              stroke,
            );
          }
        }

        final bool highContrastIdle =
            palette.style == AppDesignStyle.stubClub ||
                palette.style == AppDesignStyle.lilacBento ||
                palette.style == AppDesignStyle.stompboxGig;
        final discColor = (isCurrent || isFocused)
            ? palette.activeDisc
            : (highContrastIdle ? itemFill : itemFill.withValues(alpha: 0.28));

        fill.color = discColor.withValues(alpha: discColor.a * st.opacity);
        if (palette.squareBadges) {
          final rect = Rect.fromCenter(
              center: Offset(st.x, st.y), width: r * 1.9, height: r * 1.9);
          canvas.drawRect(rect, fill);
          stroke
            ..strokeWidth = 1.8
            ..color = palette.borderColor.withValues(alpha: st.opacity);
          canvas.drawRect(rect, stroke);
        } else {
          canvas.drawCircle(Offset(st.x, st.y), r, fill);
          if (highContrastIdle || palette.style == AppDesignStyle.native) {
            stroke
              ..strokeWidth = palette.style == AppDesignStyle.native ? 1.0 : 1.7
              ..color = (palette.style == AppDesignStyle.native
                      ? LiquidChromePalette.rimBright.withValues(alpha: 0.65)
                      : palette.borderColor)
                  .withValues(alpha: st.opacity);
            canvas.drawCircle(Offset(st.x, st.y), r, stroke);
          }
        }

        final Color iconColor;
        if (isCurrent || isFocused) {
          iconColor = palette.activeIcon;
        } else if (highContrastIdle) {
          iconColor = discColor.computeLuminance() > 0.42
              ? const Color(0xFF161320)
              : Colors.white;
        } else {
          iconColor = palette.idleIcon;
        }

        _drawIcon(
          canvas,
          (isCurrent || isFocused) ? pages[i].activeIcon : pages[i].icon,
          Offset(st.x, st.y),
          19.0 * st.scale,
          iconColor.withValues(alpha: st.opacity),
        );
      }

      canvas.restore();
    }

    // 4. 左侧悬浮页面名称胶囊（同步匹配当前 UI 风格的圆角、边框与硬/软影）
    final la = _clamp(magX, 0, 1) * (1 - _smooth(sE * 3));
    if (la > 0.005 && selectedIndex >= 0 && selectedIndex < items.length) {
      final st = items[selectedIndex];
      final r = _kAvatarR * st.scale;
      final edge = w - geo.profile(st.y);
      final right = math.min(edge, st.x - r) - 12 + (1 - la) * 16;
      final tp = _layoutText(
        labels[selectedIndex],
        size: 14,
        weight: FontWeight.w800,
        color: palette.labelText.withValues(alpha: la),
      );
      final lw = tp.width + 26;
      final rect = Rect.fromLTWH(right - lw, st.y - 17, lw, 34);
      final labelRadius = palette.squareBadges ? 0.0 : 17.0;

      if (!palette.zeroShadow) {
        if (palette.useHardShadow) {
          fill.color = palette.shadowColor.withValues(alpha: la);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                rect.shift(const Offset(3, 3.5)), Radius.circular(labelRadius)),
            fill,
          );
        } else {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
                rect.shift(const Offset(0, 5)), Radius.circular(labelRadius)),
            Paint()
              ..color = palette.shadowColor.withValues(alpha: 0.32 * la)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
          );
        }
      }
      fill.color = palette.labelFill.withValues(alpha: la);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(labelRadius)),
        fill,
      );
      if (palette.labelBorder.a > 0) {
        stroke
          ..strokeWidth = palette.useHardShadow ? 2.0 : 1.3
          ..color = palette.labelBorder.withValues(alpha: la);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(labelRadius)),
          stroke,
        );
      }
      tp.paint(
        canvas,
        Offset(rect.left + 13, rect.top + (rect.height - tp.height) / 2),
      );
    }

    // 5. 触控扩散涟漪（0.55s cubic out）
    for (final rp in ripples) {
      final u = _clamp((clock - rp.t) / 0.55, 0, 1);
      final rr = 16 + 34 * (1 - math.pow(1 - u, 3).toDouble());
      stroke
        ..strokeWidth = 2.0
        ..color = palette.accent.withValues(alpha: (1 - u) * 0.55);
      canvas.drawCircle(Offset(rp.x, rp.y), rr, stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgeIslandPainter oldDelegate) => true;
}

// =============================================================================
// 常驻底部磁吸灵动导航栏（BottomMagneticNavDock）
//
// 完整复刻「侧边磁吸快捷灵动条」的 240 Hz 弹簧物理、凹-凸液态边缘轮廓、
// 向上高斯隆起（σ = 50pt）、磁吸图标放大（σ = 36pt，1.42x）、相邻磁斥推开
// （σ = 80pt，15pt）、上方悬浮页名胶囊与触控涟漪，但保持底部常驻显示、无需先点开。
// =============================================================================

const double _kBottomBarContentH = 48.0;
const double _kBottomAvatarR = 12.0;
const List<double> _kBottomShadowW = <double>[2.0, 4.5, 8.0, 12.0];

class _BottomGeo {
  const _BottomGeo({
    required this.depth,
    required this.halfW,
    required this.bulge,
    required this.fx,
    required this.centerX,
  });

  final double depth;
  final double halfW;
  final double bulge;
  final double fx;
  final double centerX;

  double base(double e) {
    if (e <= 0 || depth <= 0) return 0;
    final rc = math.min(depth * 0.20, 10.0);
    final rv = math.min(depth * 0.30, 14.0);
    if (e < rc) {
      return rc - math.sqrt(math.max(0.0, rc * rc - e * e));
    }
    if (e < rc + rv) {
      final q = rv - (e - rc);
      return depth - rv + math.sqrt(math.max(0.0, rv * rv - q * q));
    }
    return depth;
  }

  double profile(double x) {
    final b = base(halfW - (x - centerX).abs());
    if (b <= 0) return 0;
    final dx = x - fx;
    return b +
        bulge * math.exp((-dx * dx) / (2 * 50 * 50)) * (b / math.max(depth, 1));
  }
}

/// 常驻底部磁吸灵动导航栏（随 7 套 UI 风格自动同步材质、边框、阴影与装饰纹饰）。
class BottomMagneticNavDock extends StatefulWidget {
  const BottomMagneticNavDock({
    super.key,
    required this.visible,
    required this.current,
    required this.onSelect,
    this.translucentBackdrop = false,
  });

  final List<NavPage> visible;
  final NavPage current;
  final ValueChanged<NavPage> onSelect;

  /// 课表页带自定义全屏背景图/背景色时，经典风格允许柔和透底。
  final bool translucentBackdrop;

  @override
  State<BottomMagneticNavDock> createState() => _BottomMagneticNavDockState();
}

class _BottomMagneticNavDockState extends State<BottomMagneticNavDock>
    with SingleTickerProviderStateMixin {
  final _Spring _mag = _Spring(320, 26);
  late final Ticker _ticker;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);
  final List<_Ripple> _ripples = <_Ripple>[];

  Duration? _lastTick;
  double _clock = 0;
  bool _touching = false;
  int? _pointer;
  NavPage? _lastEmitted;
  double _fx = 0;
  double _fy = _kBottomBarContentH * 0.5;
  int _selIndex = 0;

  int get _count => widget.visible.length;

  int _indexOfCurrent() {
    final idx = widget.visible.indexOf(widget.current);
    return idx < 0 ? 0 : idx;
  }

  bool get _reduceMotion =>
      UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _selIndex = _indexOfCurrent();
    _ticker = createTicker(_onTick);
  }

  @override
  void didUpdateWidget(covariant BottomMagneticNavDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.visible, widget.visible) ||
        oldWidget.current != widget.current) {
      if (!_touching) {
        _selIndex = _indexOfCurrent();
      } else if (_selIndex >= _count) {
        _selIndex = math.max(0, _count - 1);
      }
      _paintTick.value++;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _paintTick.dispose();
    super.dispose();
  }

  void _ensureTickerRunning() {
    if (_reduceMotion) {
      _mag.snapToTarget();
      _ripples.clear();
      _paintTick.value++;
      return;
    }
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTick == null
        ? 1 / 60
        : (elapsed - _lastTick!).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    if (dtRaw <= 0) return;

    final dt = math.min(dtRaw, 0.05);
    _clock += dt;

    const subDt = 1 / 240;
    final steps = math.max(1, (dt / subDt).ceil());
    final h = dt / steps;
    for (var i = 0; i < steps; i++) {
      _mag.step(h);
    }

    _ripples.removeWhere((r) => _clock - r.t >= 0.55);
    _paintTick.value++;

    if (!_touching && _mag.isSettled && _ripples.isEmpty) {
      _mag.snapToTarget();
      _ticker.stop();
    }
  }

  void _addRipple(double x, double y) {
    if (_reduceMotion) return;
    _ripples.add(_Ripple(x, y, _clock));
    if (_ripples.length > 6) _ripples.removeAt(0);
  }

  double _spacingFor(double w) {
    if (_count <= 1) return 0;
    return _clamp((w - 64.0) / _count, 44.0, 62.0);
  }

  double _baseX(int i, double w) {
    final midIdx = (_count - 1) / 2.0;
    return w * 0.5 + (i - midIdx) * _spacingFor(w);
  }

  int _nearestIndex(double px, double w) {
    if (_count <= 1) return 0;
    var best = 0;
    var bestD = double.infinity;
    for (var i = 0; i < _count; i++) {
      final d = (_baseX(i, w) - px).abs();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  void _emitIndex(int index, double w, {required bool withRipple}) {
    if (index < 0 || index >= _count) return;
    _selIndex = index;
    final page = widget.visible[index];
    if (_lastEmitted != page) {
      _lastEmitted = page;
      Haptics.tap();
      if (withRipple) {
        _addRipple(_baseX(index, w), _kBottomBarContentH * 0.42);
      }
      widget.onSelect(page);
    }
  }

  void _onPointerDown(PointerDownEvent e, double w) {
    if (_pointer != null || _count == 0 || w <= 0) return;
    _pointer = e.pointer;
    _touching = true;
    _lastEmitted = null;
    _fx = e.localPosition.dx;
    _fy = e.localPosition.dy;
    _mag.target = 1.0;
    final idx = _nearestIndex(_fx, w);
    _emitIndex(idx, w, withRipple: true);
    _ensureTickerRunning();
  }

  void _onPointerMove(PointerMoveEvent e, double w) {
    if (_pointer != e.pointer || _count == 0 || w <= 0) return;
    _fx = e.localPosition.dx;
    _fy = e.localPosition.dy;
    final idx = _nearestIndex(_fx, w);
    if (idx != _selIndex) {
      _emitIndex(idx, w, withRipple: true);
    }
    _ensureTickerRunning();
  }

  void _onPointerUp(PointerUpEvent e, double w) {
    if (_pointer != e.pointer) return;
    _pointer = null;
    _touching = false;
    _lastEmitted = null;
    _mag.target = 0.0;
    _addRipple(e.localPosition.dx, e.localPosition.dy);
    _ensureTickerRunning();
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (_pointer != e.pointer) return;
    _pointer = null;
    _touching = false;
    _lastEmitted = null;
    _mag.target = 0.0;
    _ensureTickerRunning();
  }

  _BottomGeo _makeGeo(double w, double totalH) {
    final itemsSpan = math.max(0, _count - 1) * _spacingFor(w);
    final halfW = _clamp(itemsSpan * 0.5 + 36.0, 88.0, math.max(88.0, w * 0.5 - 12.0));
    final pull = _clamp((_kBottomBarContentH * 0.5 - _fy) * 0.36, 0.0, 18.0);
    return _BottomGeo(
      depth: totalH,
      halfW: halfW,
      bulge: math.max(0.0, _mag.x) * (6.0 + pull),
      fx: _fx,
      centerX: w * 0.5,
    );
  }

  _ItemState _itemState(_BottomGeo g, int i, double w, double totalH) {
    final bx = _baseX(i, w);
    final dx = bx - _fx;
    final m = _clamp(_mag.x, 0.0, 1.0);
    final gg = math.exp((-dx * dx) / (2 * 34 * 34));
    final push = dx == 0
        ? 0.0
        : (dx > 0 ? 1.0 : -1.0) * 9.0 * m * math.exp((-dx * dx) / (2 * 76 * 76));
    final ix = _clamp(bx + push, 22.0, math.max(22.0, w - 22.0));
    final prof = math.min(g.profile(ix), totalH + 26.0);
    final crestLift = math.max(0.0, prof - totalH);
    const baseY = 18.5;
    final iy = baseY - m * gg * 7.5 - crestLift * 0.30;
    final scale = 1.0 + 0.26 * m * gg;
    return _ItemState(
      x: ix,
      y: iy,
      scale: scale,
      opacity: 1.0,
      ring: gg * m,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    final t = context.tokens;
    final palette = _IslandPalette.of(t, AppTheme.primaryColor);
    final bottomInset = MediaQuery.of(context).padding.bottom;
    // 全面屏手势条（<=32dp）收紧底部死区，三键导航（>32dp）完整避让系统栏。
    final effectiveBottom = bottomInset > 32.0
        ? bottomInset
        : math.max(0.0, bottomInset - 12.0);
    final totalH = _kBottomBarContentH + effectiveBottom;
    final labels = [
      for (final p in widget.visible) S.t('nav_${p.id}'),
    ];
    final currentIndex = _indexOfCurrent();

    return SizedBox(
      height: totalH,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final size = Size(w, totalH);
          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => _onPointerDown(e, w),
            onPointerMove: (e) => _onPointerMove(e, w),
            onPointerUp: (e) => _onPointerUp(e, w),
            onPointerCancel: _onPointerCancel,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _paintTick,
                    builder: (context, _) {
                      final g = _makeGeo(w, totalH);
                      final items = [
                        for (var i = 0; i < _count; i++)
                          _itemState(g, i, w, totalH),
                      ];
                      return CustomPaint(
                        size: size,
                        painter: _BottomMagneticDockPainter(
                          pages: widget.visible,
                          labels: labels,
                          currentIndex: currentIndex,
                          selectedIndex:
                              _selIndex.clamp(0, math.max(0, _count - 1)),
                          geo: g,
                          items: items,
                          magX: _mag.x,
                          clock: _clock,
                          ripples: List<_Ripple>.of(_ripples),
                          palette: palette,
                          translucentBackdrop: widget.translucentBackdrop &&
                              palette.style == AppDesignStyle.classic,
                        ),
                      );
                    },
                  ),
                ),
                // 无障碍语义热区（保留完整屏幕阅读器与语义查找兼容）
                Padding(
                  padding: EdgeInsets.only(bottom: effectiveBottom),
                  child: Row(
                    children: [
                      for (final p in widget.visible)
                        Expanded(
                          child: Semantics(
                            button: true,
                            selected: p == widget.current,
                            label: S.t('nav_${p.id}'),
                            excludeSemantics: true,
                            onTap: () => widget.onSelect(p),
                            child: const SizedBox.expand(),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BottomMagneticDockPainter extends CustomPainter {
  const _BottomMagneticDockPainter({
    required this.pages,
    required this.labels,
    required this.currentIndex,
    required this.selectedIndex,
    required this.geo,
    required this.items,
    required this.magX,
    required this.clock,
    required this.ripples,
    required this.palette,
    required this.translucentBackdrop,
  });

  final List<NavPage> pages;
  final List<String> labels;
  final int currentIndex;
  final int selectedIndex;
  final _BottomGeo geo;
  final List<_ItemState> items;
  final double magX;
  final double clock;
  final List<_Ripple> ripples;
  final _IslandPalette palette;
  final bool translucentBackdrop;

  Path? _buildDockPath(double w, double h) {
    if (geo.depth <= 0.3 || w <= 0) return null;
    final x0 = math.max(-8.0, geo.centerX - geo.halfW);
    final x1 = math.min(w + 8.0, geo.centerX + geo.halfW);
    if (x1 <= x0) return null;

    final path = Path()..moveTo(x0, h + 6);
    const step = 1.5;
    var x = x0;
    while (x < x1) {
      path.lineTo(x, h - geo.profile(x));
      x += step;
    }
    path
      ..lineTo(x1, h - geo.profile(x1))
      ..lineTo(x1, h + 6)
      ..close();
    return path;
  }

  void _drawIcon(
    Canvas canvas,
    IconData icon,
    Offset center,
    double size,
    Color color,
  ) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(center.dx - tp.width / 2, center.dy - tp.height / 2));
  }

  TextPainter _layoutText(
    String text, {
    required double size,
    required FontWeight weight,
    required Color color,
  }) {
    return TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: 1.1,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final m = _clamp(magX, 0.0, 1.0);
    final fill = Paint()..isAntiAlias = true;
    final stroke = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 1. 液态磁吸底栏轮廓（阴影 + 风格材质填充 + 轮廓描边）
    final path = _buildDockPath(w, h);
    if (path != null) {
      if (!palette.zeroShadow && !translucentBackdrop) {
        if (palette.useHardShadow) {
          canvas.save();
          canvas.translate(0, -3.0);
          fill.color = palette.shadowColor;
          canvas.drawPath(path, fill);
          canvas.restore();
        } else {
          canvas.save();
          canvas.translate(0, -1.5);
          final per = 1 - math.pow(1 - 0.14, 1 / _kBottomShadowW.length);
          stroke.color = palette.shadowColor.withValues(alpha: per.toDouble());
          for (final sw in _kBottomShadowW) {
            stroke.strokeWidth = sw;
            canvas.drawPath(path, stroke);
          }
          canvas.restore();
        }
      }

      if (translucentBackdrop) {
        fill.color = palette.islandFill.withValues(alpha: 0.78);
        canvas.drawPath(path, fill);
      } else if (palette.islandGradient != null) {
        final gradPaint = Paint()
          ..isAntiAlias = true
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: palette.islandGradient!,
          ).createShader(
            Rect.fromLTRB(
              math.max(0, geo.centerX - geo.halfW),
              math.min(0, -geo.bulge),
              math.min(w, geo.centerX + geo.halfW),
              h,
            ),
          );
        canvas.drawPath(path, gradPaint);
      } else {
        fill.color = palette.islandFill;
        canvas.drawPath(path, fill);
      }

      // 顶沿高光 / 硬描边
      if (palette.useHardShadow || palette.zeroShadow) {
        stroke
          ..strokeWidth = palette.borderWidth
          ..color = palette.borderColor;
        canvas.drawPath(path, stroke);
      } else {
        final rimPaint = Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = palette.borderWidth
          ..shader = LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.transparent,
              palette.rimTop,
              palette.rimAccent,
              palette.rimTop,
              Colors.transparent,
            ],
          ).createShader(Rect.fromLTRB(0, -geo.bulge, w, h));
        canvas.drawPath(path, rimPaint);
      }

      // 2. 裁剪内部纹饰（液态铬柔雾护目层 / 釉面高光条 / 扎染缝线 / 票根虚线）
      canvas.save();
      canvas.clipPath(path);

      if (palette.style == AppDesignStyle.native && !palette.isDark) {
        final veil = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.18),
              Colors.black.withValues(alpha: 0.34),
            ],
          ).createShader(Rect.fromLTRB(0, -geo.bulge, w, h));
        canvas.drawRect(Rect.fromLTRB(0, -geo.bulge, w, h), veil);
      }

      if (palette.showGlazeGloss) {
        final glossRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(
            geo.centerX - geo.halfW * 0.52,
            1.8,
            geo.halfW * 1.04,
            1.6,
          ),
          const Radius.circular(1.2),
        );
        fill.color = Colors.white.withValues(alpha: 0.18);
        canvas.drawRRect(glossRect, fill);
      } else if (palette.showStitchSeam || palette.showDashedTear) {
        const seamY = _kBottomBarContentH - 3.5;
        stroke
          ..strokeWidth = palette.showDashedTear ? 1.2 : 1.0
          ..color = (palette.showDashedTear
                  ? palette.borderColor
                  : Colors.white)
              .withValues(alpha: 0.35);
        var sx = math.max(16.0, geo.centerX - geo.halfW + 24);
        final endX = math.min(w - 16.0, geo.centerX + geo.halfW - 24);
        while (sx < endX) {
          canvas.drawLine(
            Offset(sx, seamY),
            Offset(math.min(sx + 5, endX), seamY),
            stroke,
          );
          sx += 10;
        }
      }

      // 触控扩散涟漪（裁在液态轮廓内，呈现液面波纹）
      for (final rp in ripples) {
        final u = _clamp((clock - rp.t) / 0.55, 0.0, 1.0);
        final rr = 14 + 34 * (1 - math.pow(1 - u, 3).toDouble());
        stroke
          ..strokeWidth = 2.0
          ..color = palette.accent.withValues(alpha: (1 - u) * 0.52);
        canvas.drawCircle(Offset(rp.x, rp.y), rr, stroke);
      }

      canvas.restore();
    }

    // 3. 磁吸图标球与常驻小标签（按住拖动时图标放大上浮、相邻推开）
    final restLabelOpacity = _clamp(1.0 - m * 1.6, 0.0, 1.0);
    for (var i = 0; i < items.length; i++) {
      final st = items[i];
      final r = _kBottomAvatarR * st.scale;
      final isCurrent = i == currentIndex;
      final isFocused = m > 0.15 && i == selectedIndex;

      // 聚焦外光环
      if (st.ring > 0.01) {
        stroke
          ..strokeWidth = 2.2
          ..color = palette.accent.withValues(alpha: st.ring * 0.78);
        if (palette.squareBadges) {
          canvas.drawRect(
            Rect.fromCenter(
              center: Offset(st.x, st.y),
              width: (r + 3.5) * 2,
              height: (r + 3.5) * 2,
            ),
            stroke,
          );
        } else {
          canvas.drawCircle(Offset(st.x, st.y), r + 3.5, stroke);
        }
      }

      final itemFill = palette.itemColors[i % palette.itemColors.length];
      final highContrastIdle = palette.style == AppDesignStyle.lilacBento ||
          palette.style == AppDesignStyle.stubClub ||
          palette.style == AppDesignStyle.stompboxGig;
      final discColor = (isCurrent || isFocused)
          ? palette.activeDisc
          : (highContrastIdle
              ? itemFill
              : itemFill.withValues(alpha: 0.22));

      fill.color = discColor;
      if (palette.squareBadges) {
        final rect = Rect.fromCenter(
          center: Offset(st.x, st.y),
          width: r * 1.9,
          height: r * 1.9,
        );
        canvas.drawRect(rect, fill);
        stroke
          ..strokeWidth = 1.8
          ..color = palette.borderColor;
        canvas.drawRect(rect, stroke);
      } else {
        canvas.drawCircle(Offset(st.x, st.y), r, fill);
        if (palette.style == AppDesignStyle.lilacBento ||
            palette.style == AppDesignStyle.stubClub) {
          stroke
            ..strokeWidth = palette.style == AppDesignStyle.lilacBento ? 1.8 : 1.3
            ..color = palette.borderColor;
          canvas.drawCircle(Offset(st.x, st.y), r, stroke);
        }
      }

      final Color iconColor;
      if (isCurrent || isFocused) {
        iconColor = palette.activeIcon;
      } else if (highContrastIdle) {
        iconColor = discColor.computeLuminance() > 0.42
            ? const Color(0xFF161320)
            : Colors.white;
      } else {
        iconColor = palette.idleIcon;
      }

      _drawIcon(
        canvas,
        (isCurrent || isFocused) ? pages[i].activeIcon : pages[i].icon,
        Offset(st.x, st.y),
        14.0 * st.scale,
        iconColor,
      );

      // 静止态常驻页名标签（拖动磁吸浮起时渐隐让位给上方大胶囊）
      if (restLabelOpacity > 0.04) {
        final labelColor = (isCurrent
                ? (palette.style == AppDesignStyle.classic
                    ? palette.accent
                    : palette.rowText)
                : palette.rowSubText)
            .withValues(alpha: restLabelOpacity);
        final tp = _layoutText(
          labels[i],
          size: 9.5,
          weight: isCurrent ? FontWeight.w700 : FontWeight.w500,
          color: labelColor,
        );
        tp.paint(
          canvas,
          Offset(st.x - tp.width / 2, 33.0),
        );
      }
    }

    // 4. 上方悬浮页面名称胶囊（按住滑动时从图标上方液态弹起）
    if (m > 0.02 && selectedIndex >= 0 && selectedIndex < items.length) {
      final st = items[selectedIndex];
      final r = _kBottomAvatarR * st.scale;
      final tp = _layoutText(
        labels[selectedIndex],
        size: 12.0,
        weight: FontWeight.w800,
        color: palette.labelText.withValues(alpha: m),
      );
      final lw = tp.width + 18;
      const lh = 25.0;
      final cx = _clamp(
        st.x,
        lw / 2 + 12.0,
        math.max(lw / 2 + 12.0, w - lw / 2 - 12.0),
      );
      final crestY = h - geo.profile(st.x);
      final bottomY = math.min(crestY, st.y - r) - 8.0 + (1 - m) * 10.0;
      final rect = Rect.fromLTWH(cx - lw / 2, bottomY - lh, lw, lh);
      final labelRadius = palette.squareBadges ? 0.0 : 12.5;

      if (!palette.zeroShadow) {
        if (palette.useHardShadow) {
          fill.color = palette.shadowColor.withValues(alpha: m);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect.shift(const Offset(3, 3.5)),
              Radius.circular(labelRadius),
            ),
            fill,
          );
        } else {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              rect.shift(const Offset(0, 5)),
              Radius.circular(labelRadius),
            ),
            Paint()
              ..color = palette.shadowColor.withValues(alpha: 0.30 * m)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
          );
        }
      }
      fill.color = palette.labelFill.withValues(alpha: m);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(labelRadius)),
        fill,
      );
      if (palette.labelBorder.a > 0) {
        stroke
          ..strokeWidth = palette.useHardShadow ? 2.0 : 1.3
          ..color = palette.labelBorder.withValues(alpha: m);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(labelRadius)),
          stroke,
        );
      }
      tp.paint(
        canvas,
        Offset(rect.left + 9, rect.top + (rect.height - tp.height) / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BottomMagneticDockPainter oldDelegate) => true;
}
