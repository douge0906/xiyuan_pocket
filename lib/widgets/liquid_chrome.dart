import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../services/app_locale.dart';
import '../services/nav_prefs.dart';

/// 液态铬金属胶囊着色器加载器（对应 `shaders/liquid_chrome.frag`）。
///
/// 完整移植 `liquid-chrome-phase-pill.tsx` 的 SKSL 反射数学、液态相位周期与微颗粒质感，
/// 在 `flutter test` 或未支持着色器的环境下自动无缝回落为高光矢量液态铬绘制器。
class LiquidChromeShader {
  LiquidChromeShader._();

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;

  static ui.FragmentProgram? get program => _program;
  static bool get isReady => _program != null;

  static Future<void> ensureLoaded() {
    if (_program != null) return Future<void>.value();
    return _loading ??= () async {
      try {
        _program =
            await ui.FragmentProgram.fromAsset('shaders/liquid_chrome.frag');
      } catch (_) {
        _program = null;
      }
    }();
  }
}

/// 液态铬金属调色常量（严格对齐 `liquid-chrome-phase-pill.tsx` 98–105 行）。
class LiquidChromePalette {
  LiquidChromePalette._();

  static const Color cream = Color(0xFFCCC4BE);
  static const Color pearl = Color(0xFFE6E2DE);
  static const Color steel = Color(0xFF8599B8);
  static const Color slate = Color(0xFF4D596E);
  static const Color peach = Color(0xFFE0967A);
  static const Color voidBlack = Color(0xFF030406);
  static const Color studioLight = Color(0xFFECE8E4);
  static const Color studioDark = Color(0xFF07090E);
  static const Color rimBright = Color(0xFFF5F2F0);
}

/// 交互式 60fps「液态铬金属胶囊相位仪」（Liquid Chrome Phase Pill）。
///
/// 完整保留参考实现参数：
///   · 5.0 s 无缝相位周期（`θ ∈ [0, 2π)`，全部谐波为整数倍）
///   · 横向拖拽实时擦洗相位（`dth = dx * -0.011`），松手惯性滑行（`vel *= exp(-dt * 2.6)`，夹紧 `[-14, 14]`）
///   · 按压凹陷阻尼平滑（`press += (target - press) * (1 - exp(-dt * 14))`）
///   · 轻点（`moved < 8`）落下铬液涟漪 + 轻触觉反馈
class LiquidChromePhasePill extends StatefulWidget {
  const LiquidChromePhasePill({
    super.key,
    required this.child,
    this.borderRadius = 28.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    this.showPhaseReadout = true,
    this.enableAutoLoop = true,
    this.onTap,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool showPhaseReadout;
  final bool enableAutoLoop;
  final VoidCallback? onTap;

  @override
  State<LiquidChromePhasePill> createState() => _LiquidChromePhasePillState();
}

class _LiquidChromePhasePillState extends State<LiquidChromePhasePill>
    with SingleTickerProviderStateMixin {
  static const double _kLoop = 5.0;
  static const double _kTau = math.pi * 2;

  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);

  Duration? _lastTick;
  double _time = 0.0;
  double _offset = 0.0;
  double _velocity = 0.0;
  bool _dragging = false;
  double _press = 0.0;
  double _pressTarget = 0.0;
  double _rippleX = 0.0;
  double _rippleY = 0.0;
  double _rippleStart = -100.0;
  double _touchX = 0.0;
  double _touchY = 0.0;
  double _lastX = 0.0;
  double _lastT = 0.0;
  double _moved = 0.0;

  @override
  void initState() {
    super.initState();
    LiquidChromeShader.ensureLoaded().then((_) {
      if (mounted) _repaint.value++;
    });
    _ticker = createTicker(_onTick);
    if (widget.enableAutoLoop) {
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant LiquidChromePhasePill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableAutoLoop != widget.enableAutoLoop) {
      if (widget.enableAutoLoop) {
        if (!_ticker.isActive) {
          _lastTick = null;
          _ticker.start();
        }
      } else if (!_dragging && _velocity == 0 && _press < 0.005) {
        _ticker.stop();
      }
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _ensureTick() {
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  double get _theta {
    final base = ((_time % _kLoop) / _kLoop) * _kTau;
    final th = (base + 0.05 + _offset) % _kTau;
    return th < 0 ? th + _kTau : th;
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTick == null
        ? 1 / 60
        : (elapsed - _lastTick!).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    if (dtRaw <= 0) return;

    final dt = math.min(dtRaw, 1 / 20);
    if (!_dragging && _velocity != 0) {
      _offset += _velocity * dt;
      _velocity *= math.exp(-dt * 2.6);
      if (_velocity.abs() < 0.0005) _velocity = 0;
    }
    _press += (_pressTarget - _press) * (1 - math.exp(-dt * 14));
    if (widget.enableAutoLoop || _dragging || _velocity != 0) {
      _time += dt;
    }
    _repaint.value++;

    if (!widget.enableAutoLoop &&
        !_dragging &&
        _velocity == 0 &&
        (_press - _pressTarget).abs() < 0.002 &&
        (_time - _rippleStart) > 3.0) {
      _ticker.stop();
    }
  }

  void _onPanDown(DragDownDetails d) {
    _dragging = true;
    _velocity = 0;
    _lastX = d.localPosition.dx;
    _moved = 0;
    _lastT = _time;
    _pressTarget = 1;
    _touchX = d.localPosition.dx;
    _touchY = d.localPosition.dy;
    _ensureTick();
  }

  void _onPanUpdate(DragUpdateDetails d) {
    final dx = d.localPosition.dx - _lastX;
    final dth = dx * -0.011;
    _offset += dth;
    final dt = math.max(_time - _lastT, 1 / 240);
    _velocity = _velocity * 0.6 + (dth / dt) * 0.4;
    _moved += dx.abs();
    _lastX = d.localPosition.dx;
    _lastT = _time;
    _touchX = d.localPosition.dx;
    _touchY = d.localPosition.dy;
    _ensureTick();
  }

  void _finishGesture() {
    if (!_dragging) return;
    _dragging = false;
    _pressTarget = 0;
    if (_moved < 8) {
      _velocity = 0;
      _rippleX = _touchX;
      _rippleY = _touchY;
      _rippleStart = _time;
      HapticFeedback.lightImpact();
      widget.onTap?.call();
    } else {
      _velocity = _velocity.clamp(-14.0, 14.0);
    }
    _ensureTick();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (reduceMotion && _ticker.isActive) {
      _ticker.stop();
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragDown: _onPanDown,
      onHorizontalDragUpdate: _onPanUpdate,
      onHorizontalDragEnd: (_) => _finishGesture(),
      onHorizontalDragCancel: _finishGesture,
      onTapUp: (d) {
        _touchX = d.localPosition.dx;
        _touchY = d.localPosition.dy;
        _rippleX = d.localPosition.dx;
        _rippleY = d.localPosition.dy;
        _rippleStart = _time;
        _pressTarget = 0;
        HapticFeedback.lightImpact();
        widget.onTap?.call();
        _ensureTick();
      },
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          boxShadow: [
            BoxShadow(
              color: (isDark ? Colors.black : const Color(0xFF1A2232))
                  .withValues(alpha: isDark ? 0.56 : 0.22),
              blurRadius: 24,
              spreadRadius: -2,
              offset: const Offset(0, 12),
            ),
            BoxShadow(
              color: LiquidChromePalette.steel
                  .withValues(alpha: isDark ? 0.16 : 0.14),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(widget.borderRadius),
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _repaint,
                  builder: (context, _) {
                    final th = reduceMotion ? 0.42 : _theta;
                    return CustomPaint(
                      painter: _LiquidChromePillPainter(
                        theta: th,
                        dpr: dpr,
                        cornerRadius: widget.borderRadius,
                        rippleX: _rippleX,
                        rippleY: _rippleY,
                        rippleAge: _time - _rippleStart,
                        press: _press,
                        touchX: _touchX,
                        touchY: _touchY,
                      ),
                    );
                  },
                ),
              ),
              // 顶部可读性柔雾保护层 + 真实产品内容
              Container(
                padding: widget.padding,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.14),
                      Colors.black.withValues(alpha: 0.28),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.showPhaseReadout)
                      AnimatedBuilder(
                        animation: _repaint,
                        builder: (context, _) {
                          final th = reduceMotion ? 0.42 : _theta;
                          var tanVal = math.tan(th);
                          if (tanVal.isNaN || tanVal.isInfinite) {
                            tanVal = 99.99;
                          }
                          tanVal = tanVal.clamp(-99.99, 99.99);
                          if (tanVal.abs() < 0.005) tanVal = 0.0;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: const BoxDecoration(
                                    color: LiquidChromePalette.rimBright,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  'CHROME PHASE · ${tanVal.toStringAsFixed(2)}',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.4,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: Colors.white.withValues(alpha: 0.90),
                                    shadows: const [
                                      Shadow(
                                        color: Color(0x66000000),
                                        blurRadius: 4,
                                        offset: Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '滑动调相',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white.withValues(alpha: 0.72),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    widget.child,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LiquidChromePillPainter extends CustomPainter {
  const _LiquidChromePillPainter({
    required this.theta,
    required this.dpr,
    required this.cornerRadius,
    required this.rippleX,
    required this.rippleY,
    required this.rippleAge,
    required this.press,
    required this.touchX,
    required this.touchY,
  });

  final double theta;
  final double dpr;
  final double cornerRadius;
  final double rippleX;
  final double rippleY;
  final double rippleAge;
  final double press;
  final double touchX;
  final double touchY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    final prog = LiquidChromeShader.program;
    if (prog != null) {
      try {
        final shader = prog.fragmentShader();
        // u_res: w, h, theta, dpr
        shader
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(2, theta)
          ..setFloat(3, dpr)
          // u_pill: cx, cy, halfW, halfH
          ..setFloat(4, size.width * 0.5)
          ..setFloat(5, size.height * 0.5)
          ..setFloat(6, size.width * 0.5)
          ..setFloat(7, size.height * 0.5)
          // u_touch: rippleX, rippleY, age, press
          ..setFloat(8, rippleX)
          ..setFloat(9, rippleY)
          ..setFloat(10, rippleAge)
          ..setFloat(11, press)
          // u_touch2: touchX, touchY, cornerRadius, mode=1 (clipped surface)
          ..setFloat(12, touchX)
          ..setFloat(13, touchY)
          ..setFloat(14, cornerRadius)
          ..setFloat(15, 1.0);
        canvas.drawRect(rect, Paint()..shader = shader);
        return;
      } catch (_) {
        // 回落矢量液态铬渲染
      }
    }

    // 矢量软件回落（供 flutter test / 不支持运行时着色器的环境使用）
    final shift = math.sin(theta) * 0.35;
    final dAmt = ((math.sin(theta) * math.sin(theta) - 0.32) / 0.64)
        .clamp(0.0, 1.0);
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1.0 + shift, -0.8),
        end: Alignment(1.0 + shift, 0.9),
        colors: [
          LiquidChromePalette.pearl,
          Color.lerp(LiquidChromePalette.cream, LiquidChromePalette.peach, 0.45)!,
          Color.lerp(LiquidChromePalette.steel, LiquidChromePalette.slate, dAmt)!,
          Color.lerp(LiquidChromePalette.slate, LiquidChromePalette.voidBlack,
              dAmt * 0.85)!,
          LiquidChromePalette.steel,
          LiquidChromePalette.pearl,
        ],
        stops: const [0.0, 0.22, 0.44, 0.62, 0.82, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // Fresnel 高光描边
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(cornerRadius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = LiquidChromePalette.rimBright.withValues(alpha: 0.72),
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidChromePillPainter oldDelegate) =>
      oldDelegate.theta != theta ||
      oldDelegate.press != press ||
      oldDelegate.rippleAge != rippleAge ||
      oldDelegate.cornerRadius != cornerRadius;
}

/// 轻量液态铬金属表面（用于普通卡片、按钮与列表项，零每帧重绘、120fps 丝滑滚动）。
class LiquidChromeSurface extends StatelessWidget {
  const LiquidChromeSurface({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.padding,
    this.margin,
    this.tint,
    this.elevated = false,
    this.clipBehavior = Clip.antiAlias,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;
  final bool elevated;
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final colors = isDark
        ? [
            const Color(0xFF232734),
            const Color(0xFF171A24),
            const Color(0xFF11141C),
          ]
        : [
            const Color(0xFFFAF7F4),
            const Color(0xFFF1ECE7),
            const Color(0xFFE7E2DC),
          ];

    final effectiveColors = tint == null
        ? colors
        : [
            for (final c in colors)
              Color.alphaBlend(tint!.withValues(alpha: isDark ? 0.30 : 0.24), c),
          ];

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: effectiveColors,
          stops: const [0.0, 0.55, 1.0],
        ),
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: isDark
              ? LiquidChromePalette.rimBright.withValues(alpha: 0.20)
              : Colors.white.withValues(alpha: 0.88),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF1C2333))
                .withValues(alpha: isDark ? 0.44 : (elevated ? 0.14 : 0.08)),
            blurRadius: elevated ? 22 : 14,
            spreadRadius: -2,
            offset: Offset(0, elevated ? 10 : 6),
          ),
          if (!isDark)
            BoxShadow(
              color: LiquidChromePalette.steel.withValues(alpha: 0.08),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        clipBehavior: clipBehavior,
        child: Stack(
          children: [
            // 顶部细铬液面高光线
            Positioned(
              top: 0,
              left: 14,
              right: 14,
              height: 1.2,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        (isDark
                                ? LiquidChromePalette.steel
                                : Colors.white)
                            .withValues(alpha: isDark ? 0.52 : 0.95),
                        LiquidChromePalette.peach
                            .withValues(alpha: isDark ? 0.30 : 0.38),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: padding ?? EdgeInsets.zero,
              child: child,
            ),
          ],
        ),
      ),
    );
  }
}

/// 液态铬金属画布氛围绘制器（拉丝珠光白 / 黑铬暗室 + 钢蓝与蜜桃反射光晕）。
class LiquidChromeBackdropPainter extends CustomPainter {
  const LiquidChromeBackdropPainter({
    required this.isDark,
    this.scenic = false,
  });

  final bool isDark;
  final bool scenic;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [
                Color(0xFF0A0D15),
                Color(0xFF07090F),
                Color(0xFF040509),
              ]
            : const [
                Color(0xFFF2EEEA),
                Color(0xFFEAE5E0),
                Color(0xFFE5E2E6),
              ],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    void orb(Offset c, double r, Color color, double alpha) {
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: alpha * 0.35),
              Colors.transparent,
            ],
            stops: const [0.0, 0.5, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final w = size.width;
    final h = size.height;
    // 钢蓝与蜜桃反光（与液态铬着色器色域完全同源）
    orb(
      Offset(w * 0.18, scenic ? 120 : 80),
      w * 0.68,
      LiquidChromePalette.steel,
      isDark ? 0.24 : 0.22,
    );
    orb(
      Offset(w * 0.86, scenic ? 180 : 120),
      w * 0.56,
      LiquidChromePalette.peach,
      isDark ? 0.16 : 0.26,
    );
    orb(
      Offset(w * 0.72, h * 0.84),
      w * 0.62,
      LiquidChromePalette.steel,
      isDark ? 0.18 : 0.18,
    );
  }

  @override
  bool shouldRepaint(covariant LiquidChromeBackdropPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.scenic != scenic;
}

/// 液态铬悬浮胶囊底栏（仅在用户切回底部导航栏模式时渲染）。
class LiquidChromeDock extends StatelessWidget {
  const LiquidChromeDock({
    super.key,
    required this.visible,
    required this.current,
    required this.onSelect,
  });

  final List<NavPage> visible;
  final NavPage current;
  final ValueChanged<NavPage> onSelect;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.of(context).padding.bottom;

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, bottomInset + 10),
        child: LiquidChromeSurface(
          borderRadius: 999,
          elevated: true,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                for (final p in visible)
                  Expanded(
                    flex: p == current ? 2 : 1,
                    child: GestureDetector(
                      onTap: () => onSelect(p),
                      behavior: HitTestBehavior.opaque,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        decoration: BoxDecoration(
                          gradient: p == current
                              ? LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: isDark
                                      ? const [
                                          LiquidChromePalette.pearl,
                                          LiquidChromePalette.steel,
                                        ]
                                      : const [
                                          Color(0xFF1A202E),
                                          LiquidChromePalette.voidBlack,
                                        ],
                                )
                              : null,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Center(
                          child: p == current
                              ? Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      p.activeIcon,
                                      size: 18,
                                      color: isDark
                                          ? LiquidChromePalette.voidBlack
                                          : LiquidChromePalette.rimBright,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        S.t('nav_${p.id}'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: isDark
                                              ? LiquidChromePalette.voidBlack
                                              : LiquidChromePalette.rimBright,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : Icon(
                                  p.icon,
                                  size: 20,
                                  color: isDark
                                      ? LiquidChromePalette.cream
                                          .withValues(alpha: 0.72)
                                      : LiquidChromePalette.slate,
                                ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
