import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import '../services/ui_prefs.dart';
import 'native_atmosphere_cache.dart';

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
  // 进场播放一轮。静置后停止调度帧，按压、惯性和涟漪单独唤醒。
  double _autoRemaining = 0.0;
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
      _autoRemaining = _kLoop;
      _ticker.start();
    }
  }

  @override
  void didUpdateWidget(covariant LiquidChromePhasePill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enableAutoLoop != widget.enableAutoLoop) {
      _autoRemaining = widget.enableAutoLoop ? _kLoop : 0;
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _ensureTick() {
    if (UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context)) return;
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
    if (_autoRemaining > 0 ||
        _dragging ||
        _velocity != 0 ||
        _time - _rippleStart <= 3.0) {
      _time += _dragging || _velocity != 0 ? dt : dtRaw;
      _autoRemaining = math.max(0, _autoRemaining - dtRaw);
    }
    _repaint.value++;

    if (_autoRemaining <= 0 &&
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
    } else {
      _velocity = _velocity.clamp(-14.0, 14.0);
    }
    _ensureTick();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion =
        UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    if (reduceMotion && _ticker.isActive) {
      _ticker.stop();
    } else if (!reduceMotion && _autoRemaining > 0 && !_ticker.isActive) {
      _ensureTick();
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
                                Expanded(
                                    child: FittedBox(
                                        alignment: Alignment.centerLeft,
                                        fit: BoxFit.scaleDown,
                                        child: Text(
                                          'CHROME PHASE · ${tanVal.toStringAsFixed(2)}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: 1.4,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                            color: Colors.white
                                                .withValues(alpha: 0.90),
                                            shadows: const [
                                              Shadow(
                                                color: Color(0x66000000),
                                                blurRadius: 4,
                                                offset: Offset(0, 1),
                                              ),
                                            ],
                                          ),
                                        ))),
                                const SizedBox(width: 4),
                                Text(
                                  S.tr('滑动调相'),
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
      ui.FragmentShader? shader;
      try {
        shader = prog.fragmentShader();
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
      } finally {
        shader?.dispose();
      }
    }

    // 矢量软件回落（供 flutter test / 不支持运行时着色器的环境使用）
    final shift = math.sin(theta) * 0.35;
    final dAmt =
        ((math.sin(theta) * math.sin(theta) - 0.32) / 0.64).clamp(0.0, 1.0);
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment(-1.0 + shift, -0.8),
        end: Alignment(1.0 + shift, 0.9),
        colors: [
          LiquidChromePalette.pearl,
          Color.lerp(
              LiquidChromePalette.cream, LiquidChromePalette.peach, 0.45)!,
          Color.lerp(
              LiquidChromePalette.steel, LiquidChromePalette.slate, dAmt)!,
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

/// 液态铬金属按钮的材质明暗档位。
///
/// 利用 `shaders/liquid_chrome.frag` 同一套光学相位数学：
///   · [solid]  —— 深邃流光铬金属（高 `dAmt` 黑铬/钢蓝/蜜桃反射，配亮白文字与图标，用于主按钮与激活胶囊）
///   · [silver] —— 拉丝珠光液态银铬（低 `dAmt` 珠光/奶油/浅蜜桃/钢蓝反光，在亮暗模式下自适应清晰文字，用于次级/图标/边框/文字按钮）
enum LiquidChromeMetalTone {
  solid,
  silver,
}

/// 静态/轻交互液态铬金属表面（供按钮背景、激活胶囊、标签及全局 Theme `backgroundBuilder` 使用）。
///
/// 优先走真机 Impeller GLSL 着色器 `shaders/liquid_chrome.frag`；
/// 在 `flutter test` 或无着色器环境下自动平滑回落为多段液态铬金属高光渐变 + Fresnel 描边。
class LiquidChromeMetalBox extends StatelessWidget {
  const LiquidChromeMetalBox({
    super.key,
    required this.child,
    this.tone = LiquidChromeMetalTone.solid,
    this.borderRadius = 999.0,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.pressed = false,
    this.disabled = false,
    this.phaseOffset = 0.0,
    this.elevated = true,
  });

  final Widget child;
  final LiquidChromeMetalTone tone;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final bool pressed;
  final bool disabled;
  final double phaseOffset;
  final bool elevated;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final radiusObj = BorderRadius.circular(borderRadius);
    final effectiveOpacity = disabled ? 0.45 : 1.0;

    Widget content =
        padding != null ? Padding(padding: padding!, child: child) : child;
    if (width != null || height != null) {
      content = SizedBox(width: width, height: height, child: content);
    }

    return Opacity(
      opacity: effectiveOpacity,
      child: Container(
        margin: margin,
        decoration: BoxDecoration(
          borderRadius: radiusObj,
          boxShadow: elevated
              ? [
                  BoxShadow(
                    color: (isDark ? Colors.black : const Color(0xFF141C2B))
                        .withValues(
                      alpha: tone == LiquidChromeMetalTone.solid
                          ? (isDark ? 0.54 : 0.24)
                          : (isDark ? 0.40 : 0.14),
                    ),
                    blurRadius: pressed
                        ? 8
                        : (tone == LiquidChromeMetalTone.solid ? 16 : 12),
                    spreadRadius: -2,
                    offset: Offset(
                        0,
                        pressed
                            ? 2
                            : (tone == LiquidChromeMetalTone.solid ? 7 : 4)),
                  ),
                  BoxShadow(
                    color: LiquidChromePalette.steel.withValues(
                      alpha: isDark ? 0.16 : 0.14,
                    ),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ]
              : null,
        ),
        child: ClipRRect(
          borderRadius: radiusObj,
          child: CustomPaint(
            painter: _LiquidChromeMetalPainter(
              tone: tone,
              isDark: isDark,
              dpr: dpr,
              cornerRadius: borderRadius,
              theta: _thetaFor(tone, isDark, pressed) + phaseOffset,
              press: pressed ? 0.85 : 0.0,
              rippleX: 0,
              rippleY: 0,
              rippleAge: -1,
              touchX: 0,
              touchY: 0,
            ),
            child: content,
          ),
        ),
      ),
    );
  }

  static double _thetaFor(
    LiquidChromeMetalTone tone,
    bool isDark,
    bool pressed,
  ) {
    final shift = pressed ? 0.28 : 0.0;
    if (tone == LiquidChromeMetalTone.solid) {
      // 深邃黑铬 + 钢蓝双反射 + 蜜桃回光
      return (isDark ? 1.46 : 1.54) + shift;
    }
    // silver：亮色下珠光银铬（dAmt≈0），暗色下深钛钢蓝银铬
    return (isDark ? 1.06 : 0.26) + shift;
  }
}

/// 交互式「液态铬金属按钮」：按压产生金属凹陷、抬起触发液态铬涟漪与轻触觉，零空转 Ticker。
class LiquidChromeMetalButton extends StatefulWidget {
  const LiquidChromeMetalButton({
    super.key,
    required this.child,
    required this.onTap,
    this.tone = LiquidChromeMetalTone.solid,
    this.borderRadius = 999.0,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    this.width,
    this.height,
    this.tooltip,
    this.elevated = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final LiquidChromeMetalTone tone;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final double? width;
  final double? height;
  final String? tooltip;
  final bool elevated;

  @override
  State<LiquidChromeMetalButton> createState() =>
      _LiquidChromeMetalButtonState();
}

class _LiquidChromeMetalButtonState extends State<LiquidChromeMetalButton>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(0);
  Duration? _lastTick;
  double _clock = 0.0;
  double _press = 0.0;
  double _pressTarget = 0.0;
  double _phaseShift = 0.0;
  double _touchX = 0.0;
  double _touchY = 0.0;
  double _rippleX = 0.0;
  double _rippleY = 0.0;
  double _rippleStart = -100.0;

  @override
  void initState() {
    super.initState();
    LiquidChromeShader.ensureLoaded().then((_) {
      if (mounted) _repaint.value++;
    });
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _repaint.dispose();
    super.dispose();
  }

  void _ensureTick() {
    if (UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context)) return;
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
    final dt = math.min(dtRaw, 1 / 20);
    _clock += dt;
    _press += (_pressTarget - _press) * (1 - math.exp(-dt * 16));
    _phaseShift +=
        (_pressTarget * 0.34 - _phaseShift) * (1 - math.exp(-dt * 10));
    _repaint.value++;

    final rippleDone = (_clock - _rippleStart) > 1.4;
    if (_pressTarget == 0 &&
        _press < 0.004 &&
        _phaseShift.abs() < 0.004 &&
        rippleDone) {
      _press = 0;
      _phaseShift = 0;
      _ticker.stop();
    }
  }

  void _onTapDown(TapDownDetails d) {
    if (widget.onTap == null) return;
    _touchX = d.localPosition.dx;
    _touchY = d.localPosition.dy;
    _pressTarget = 1.0;
    _ensureTick();
  }

  void _onTapUp(TapUpDetails d) {
    if (widget.onTap == null) return;
    _touchX = d.localPosition.dx;
    _touchY = d.localPosition.dy;
    _rippleX = d.localPosition.dx;
    _rippleY = d.localPosition.dy;
    _rippleStart = _clock;
    _pressTarget = 0.0;
    _ensureTick();
    widget.onTap?.call();
  }

  void _onTapCancel() {
    _pressTarget = 0.0;
    _ensureTick();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final disabled = widget.onTap == null;
    final radiusObj = BorderRadius.circular(widget.borderRadius);
    final baseTheta =
        LiquidChromeMetalBox._thetaFor(widget.tone, isDark, false);

    Widget inner = Padding(padding: widget.padding, child: widget.child);
    if (widget.width != null || widget.height != null) {
      inner = SizedBox(
        width: widget.width,
        height: widget.height,
        child: Center(child: inner),
      );
    }

    Widget body = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: disabled ? null : _onTapDown,
      onTapUp: disabled ? null : _onTapUp,
      onTapCancel: disabled ? null : _onTapCancel,
      child: Opacity(
        opacity: disabled ? 0.45 : 1.0,
        child: AnimatedBuilder(
          animation: _repaint,
          builder: (context, child) {
            final scale = 1.0 - 0.032 * _press;
            return Transform.scale(
              scale: scale,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: radiusObj,
                  boxShadow: widget.elevated
                      ? [
                          BoxShadow(
                            color: (isDark
                                    ? Colors.black
                                    : const Color(0xFF141C2B))
                                .withValues(
                              alpha: widget.tone == LiquidChromeMetalTone.solid
                                  ? (isDark ? 0.54 : 0.24)
                                  : (isDark ? 0.38 : 0.14),
                            ),
                            blurRadius: 14 - 5 * _press,
                            spreadRadius: -2,
                            offset: Offset(0, 6 - 3 * _press),
                          ),
                          BoxShadow(
                            color: LiquidChromePalette.steel.withValues(
                              alpha: isDark ? 0.18 : 0.14,
                            ),
                            blurRadius: 6,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: ClipRRect(
                  borderRadius: radiusObj,
                  child: CustomPaint(
                    painter: _LiquidChromeMetalPainter(
                      tone: widget.tone,
                      isDark: isDark,
                      dpr: dpr,
                      cornerRadius: widget.borderRadius,
                      theta: baseTheta + _phaseShift,
                      press: _press,
                      rippleX: _rippleX,
                      rippleY: _rippleY,
                      rippleAge: _clock - _rippleStart,
                      touchX: _touchX,
                      touchY: _touchY,
                    ),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: inner,
        ),
      ),
    );

    if (widget.tooltip != null && widget.tooltip!.isNotEmpty) {
      body = Tooltip(message: widget.tooltip!, child: body);
    }
    return body;
  }
}

/// 供 `ThemeData`（`ElevatedButton` / `FilledButton` / `OutlinedButton` / `TextButton` / `IconButton`）
/// 统一注入的液态铬金属 `ButtonStyle.backgroundBuilder`。
///
/// 让全 App 60+ 页面的标准按钮在 Native 风格下自动拥有液态铬金属质感与按压流光。
Widget liquidChromeButtonBackgroundBuilder(
  BuildContext context,
  Set<WidgetState> states,
  Widget? child, {
  LiquidChromeMetalTone tone = LiquidChromeMetalTone.solid,
  double borderRadius = 999.0,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final pressed = states.contains(WidgetState.pressed);
  final hovered = states.contains(WidgetState.hovered);
  final disabled = states.contains(WidgetState.disabled);
  final theta = LiquidChromeMetalBox._thetaFor(tone, isDark, pressed) +
      (hovered ? 0.14 : 0.0);

  return Opacity(
    opacity: disabled ? 0.48 : 1.0,
    child: CustomPaint(
      painter: _LiquidChromeMetalPainter(
        tone: tone,
        isDark: isDark,
        dpr: dpr,
        cornerRadius: borderRadius,
        theta: theta,
        press: pressed ? 0.85 : 0.0,
        rippleX: 0,
        rippleY: 0,
        rippleAge: -1,
        touchX: 0,
        touchY: 0,
      ),
      child: child,
    ),
  );
}

class _LiquidChromeMetalPainter extends CustomPainter {
  const _LiquidChromeMetalPainter({
    required this.tone,
    required this.isDark,
    required this.dpr,
    required this.cornerRadius,
    required this.theta,
    required this.press,
    required this.rippleX,
    required this.rippleY,
    required this.rippleAge,
    required this.touchX,
    required this.touchY,
  });

  final LiquidChromeMetalTone tone;
  final bool isDark;
  final double dpr;
  final double cornerRadius;
  final double theta;
  final double press;
  final double rippleX;
  final double rippleY;
  final double rippleAge;
  final double touchX;
  final double touchY;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    final effectiveR = math.min(cornerRadius, size.shortestSide * 0.5);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(effectiveR));
    final prog = LiquidChromeShader.program;
    var paintedShader = false;

    if (prog != null) {
      ui.FragmentShader? shader;
      try {
        shader = prog.fragmentShader();
        final tx = touchX == 0 && touchY == 0 ? size.width * 0.5 : touchX;
        final ty = touchX == 0 && touchY == 0 ? size.height * 0.5 : touchY;
        shader
          ..setFloat(0, size.width)
          ..setFloat(1, size.height)
          ..setFloat(2, theta)
          ..setFloat(3, dpr)
          ..setFloat(4, size.width * 0.5)
          ..setFloat(5, size.height * 0.5)
          ..setFloat(6, size.width * 0.5)
          ..setFloat(7, size.height * 0.5)
          ..setFloat(8, rippleX)
          ..setFloat(9, rippleY)
          ..setFloat(10, rippleAge)
          ..setFloat(11, press)
          ..setFloat(12, tx)
          ..setFloat(13, ty)
          ..setFloat(14, effectiveR)
          ..setFloat(15, 1.0);
        canvas.drawRRect(rrect, Paint()..shader = shader);
        paintedShader = true;
      } catch (_) {
        paintedShader = false;
      } finally {
        shader?.dispose();
      }
    }

    if (!paintedShader) {
      // 矢量液态铬金属回落（供 flutter test / 软件光栅化环境）
      final shift = math.sin(theta) * 0.28;
      final List<Color> gradColors;
      final List<double> stops;
      if (tone == LiquidChromeMetalTone.solid) {
        gradColors = const [
          LiquidChromePalette.pearl,
          Color(0xFFD9A38D),
          LiquidChromePalette.steel,
          Color(0xFF1A2233),
          LiquidChromePalette.voidBlack,
          Color(0xFF3E4E68),
          LiquidChromePalette.steel,
        ];
        stops = const [0.0, 0.16, 0.34, 0.54, 0.70, 0.86, 1.0];
      } else if (isDark) {
        gradColors = const [
          Color(0xFF566680),
          Color(0xFF343E52),
          Color(0xFF1C2230),
          Color(0xFF2E384B),
          Color(0xFF6B7D99),
        ];
        stops = const [0.0, 0.25, 0.52, 0.78, 1.0];
      } else {
        gradColors = const [
          Color(0xFFFDFBF9),
          Color(0xFFEAE3DD),
          Color(0xFFF2DDD3),
          Color(0xFFCFD8E6),
          Color(0xFFF5F2F0),
        ];
        stops = const [0.0, 0.28, 0.52, 0.78, 1.0];
      }
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment(-1.0 + shift, -0.9),
            end: Alignment(1.0 + shift, 0.9),
            colors: gradColors,
            stops: stops,
          ).createShader(rect),
      );
    }

    // 文字/图标可读性金属釉面均衡层：保证 solid 档位白字清晰、silver 档位明暗文字皆清晰
    if (tone == LiquidChromeMetalTone.solid) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF0A0F1A).withValues(alpha: 0.22 + press * 0.08),
              const Color(0xFF060911).withValues(alpha: 0.38 + press * 0.08),
            ],
          ).createShader(rect),
      );
    } else if (isDark) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              const Color(0xFF121724).withValues(alpha: 0.44 + press * 0.08),
              const Color(0xFF0B0E17).withValues(alpha: 0.52 + press * 0.08),
            ],
          ).createShader(rect),
      );
    } else {
      canvas.drawRRect(
        rrect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: 0.42 - press * 0.12),
              const Color(0xFFEBE6E1).withValues(alpha: 0.24),
            ],
          ).createShader(rect),
      );
    }

    // 顶部液态铬弧形高光带
    final specH = math.min(size.height * 0.42, 16.0);
    final specRect = Rect.fromLTWH(
      effectiveR * 0.25,
      1.0,
      math.max(0.0, size.width - effectiveR * 0.5),
      specH,
    );
    if (specRect.width > 4) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(specRect, Radius.circular(specH * 0.5)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(
                alpha: tone == LiquidChromeMetalTone.solid
                    ? 0.34
                    : (isDark ? 0.24 : 0.65),
              ),
              Colors.transparent,
            ],
          ).createShader(specRect),
      );
    }

    // Fresnel 铬金属极细外高光边
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(0.65),
        Radius.circular(math.max(0.0, effectiveR - 0.65)),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            LiquidChromePalette.rimBright.withValues(
              alpha: tone == LiquidChromeMetalTone.solid
                  ? 0.85
                  : (isDark ? 0.46 : 0.95),
            ),
            LiquidChromePalette.peach.withValues(alpha: 0.42),
            LiquidChromePalette.steel.withValues(alpha: 0.58),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant _LiquidChromeMetalPainter old) =>
      old.tone != tone ||
      old.isDark != isDark ||
      old.theta != theta ||
      old.press != press ||
      old.rippleAge != rippleAge ||
      old.cornerRadius != cornerRadius;
}

/// 高斯模糊磨砂玻璃背景板（用于 Native 风格下的全部卡片、面板、底栏与列表容器）。
///
/// 普通表面采样宿主预模糊的液态铬氛围图并复用缓存外阴影；仅缓存未就绪、
/// 显式要求实时或悬浮在滚动内容之上的表面使用 `BackdropFilter(ImageFilter.blur)`。
class LiquidChromeSurface extends StatelessWidget {
  const LiquidChromeSurface({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.padding,
    this.margin,
    this.tint,
    this.elevated = false,
    this.blurSigma,
    this.clipBehavior = Clip.antiAlias,
    this.preferAtmosphereCache,
    this.backdropOverlay,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tint;
  final bool elevated;
  final double? blurSigma;
  final Clip clipBehavior;

  /// `null`（默认）：非 elevated 表面在 Native 液态铬氛围页内启用缓存背景；
  /// `true`：确认只盖在静态铬氛围底图上；`false`：始终实时模糊（如底栏/浮层）。
  final bool? preferAtmosphereCache;

  /// 位于缓存底图/实时模糊之上、玻璃渐变与文字内容之下的可选叠层，
  /// 用来承载按压水波纹，避免遮挡文字同时不退回逐卡实时模糊。
  final Widget? backdropOverlay;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sigma = blurSigma ?? (elevated ? 22.0 : 16.0);
    final radiusObj = BorderRadius.circular(borderRadius);

    final glassColors = isDark
        ? [
            const Color(0xFF282F42).withValues(alpha: elevated ? 0.66 : 0.58),
            const Color(0xFF171C29).withValues(alpha: elevated ? 0.58 : 0.50),
            const Color(0xFF10141F).withValues(alpha: elevated ? 0.64 : 0.56),
          ]
        : [
            Colors.white.withValues(alpha: elevated ? 0.72 : 0.64),
            const Color(0xFFF6F2EE).withValues(alpha: elevated ? 0.56 : 0.48),
            const Color(0xFFECE7E2).withValues(alpha: elevated ? 0.64 : 0.54),
          ];

    final effectiveColors = tint == null
        ? glassColors
        : [
            for (final c in glassColors)
              Color.alphaBlend(
                tint!.withValues(alpha: isDark ? 0.24 : 0.20),
                c,
              ),
          ];

    // 页面静态氛围上的常规铬面用预模糊底图采样替代逐帧 BackdropFilter；
    // 悬浮在滚动内容或其他背景上的铬面（如底栏 elevated）保持实时模糊。
    final preferCache = preferAtmosphereCache ?? !elevated;
    final atmosphereScope = preferCache
        ? NativeAtmosphereScope.maybeOf(
            context, NativeAtmosphereMaterial.chrome)
        : null;
    final cachedBackdrop = atmosphereScope?.assets.image(
      logical: atmosphereScope.logicalSize,
      dpr: atmosphereScope.dpr,
      sigma: sigma,
    );
    final Widget content = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: effectiveColors,
          stops: const [0.0, 0.52, 1.0],
        ),
        borderRadius: radiusObj,
        border: Border.all(
          color: isDark
              ? LiquidChromePalette.rimBright.withValues(alpha: 0.24)
              : Colors.white.withValues(alpha: 0.90),
          width: 1.05,
        ),
      ),
      child: Stack(
        children: [
          // 顶部玻璃折光高光线
          Positioned(
            top: 0,
            left: 16,
            right: 16,
            height: 1.3,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      (isDark ? LiquidChromePalette.rimBright : Colors.white)
                          .withValues(alpha: isDark ? 0.44 : 0.98),
                      LiquidChromePalette.peach
                          .withValues(alpha: isDark ? 0.26 : 0.34),
                      LiquidChromePalette.steel
                          .withValues(alpha: isDark ? 0.32 : 0.28),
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
    );
    final overlay = backdropOverlay;
    final Widget body = overlay == null
        ? content
        : Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(child: IgnorePointer(child: overlay)),
              content,
            ],
          );
    final Widget backdrop = cachedBackdrop != null && atmosphereScope != null
        ? NativeAtmosphereSampleBox(
            image: cachedBackdrop,
            viewport: atmosphereScope.logicalSize,
            hostKey: atmosphereScope.hostKey,
            child: body,
          )
        : BackdropFilter(
            filter: ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.clamp,
            ),
            child: body,
          );
    return Container(
      margin: margin,
      // passthrough：把外层紧约束原样交给圆角铬面，使其铺满给定卡片/格子；
      // 默认 loose 会放松给内容，背景随短文案收缩，左侧强调条便露出卡片底部。
      child:
          Stack(fit: StackFit.passthrough, clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: CustomPaint(
            painter: _OutsideChromeShadowPainter(
              radius: radiusObj,
              shadows: [
                BoxShadow(
                  color: (isDark ? Colors.black : const Color(0xFF182236))
                      .withValues(
                          alpha: isDark ? 0.42 : (elevated ? 0.13 : 0.08)),
                  blurRadius: elevated ? 26 : 18,
                  spreadRadius: -3,
                  offset: Offset(0, elevated ? 10 : 6),
                ),
                BoxShadow(
                  color: (isDark ? LiquidChromePalette.steel : Colors.white)
                      .withValues(alpha: isDark ? 0.10 : 0.40),
                  blurRadius: 6,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
        ClipRRect(
          borderRadius: radiusObj,
          clipBehavior: clipBehavior,
          child: backdrop,
        ),
      ]),
    );
  }
}

/// 只把铬面投影画在圆角外：ClipPath 每一层都由 Impeller 单独合成，
/// 列表滚动时逐卡裁剪明显拖慢光栅化；改成一个画师内 save/clipPath/drawRRect，
/// 绘制指令、模糊参数与裁剪形状保持一致，不改变任何像素效果。
class _OutsideChromeShadowPainter extends CustomPainter {
  const _OutsideChromeShadowPainter({
    required this.radius,
    required this.shadows,
  });

  final BorderRadius radius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = radius.toRRect(rect);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect.inflate(64))
      ..addRRect(rrect);
    canvas.save();
    canvas.clipPath(outside);
    for (final shadow in shadows) {
      final bounds = rect.shift(shadow.offset).inflate(shadow.spreadRadius);
      canvas.drawRRect(radius.toRRect(bounds), shadow.toPaint());
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OutsideChromeShadowPainter oldDelegate) =>
      oldDelegate.radius != radius || !listEquals(oldDelegate.shadows, shadows);
}

/// 液态铬金属画布氛围绘制器（高透光感珠光白 / 黑铬暗室 + 钢蓝、蜜桃与银雾柔和光斑，
/// 让上层高斯模糊玻璃背景板透出通透折射层次）。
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
                Color(0xFF0A0E18),
                Color(0xFF070910),
                Color(0xFF0C101B),
              ]
            : const [
                Color(0xFFECEAE8),
                Color(0xFFE7E2DE),
                Color(0xFFE2E6EE),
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
              color.withValues(alpha: alpha * 0.42),
              Colors.transparent,
            ],
            stops: const [0.0, 0.48, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
    }

    final w = size.width;
    final h = size.height;
    // 钢蓝、蜜桃与冷银多层次光斑，供磨砂玻璃卡片产生清晰可见的高斯模糊折射感
    orb(
      Offset(w * 0.14, scenic ? 115 : 85),
      w * 0.72,
      LiquidChromePalette.steel,
      isDark ? 0.34 : 0.36,
    );
    orb(
      Offset(w * 0.88, scenic ? 170 : 125),
      w * 0.62,
      LiquidChromePalette.peach,
      isDark ? 0.24 : 0.38,
    );
    orb(
      Offset(w * 0.22, h * 0.56),
      w * 0.58,
      LiquidChromePalette.peach,
      isDark ? 0.16 : 0.24,
    );
    orb(
      Offset(w * 0.78, h * 0.82),
      w * 0.68,
      LiquidChromePalette.steel,
      isDark ? 0.28 : 0.32,
    );
  }

  @override
  bool shouldRepaint(covariant LiquidChromeBackdropPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.scenic != scenic;
}

/// 液态铬悬浮玻璃底栏（高斯模糊玻璃底板 + 液态铬金属选中胶囊）。
class LiquidChromeDock extends StatefulWidget {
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
  State<LiquidChromeDock> createState() => _LiquidChromeDockState();
}

class _LiquidChromeDockState extends State<LiquidChromeDock> {
  int? _pointer;
  int _start = 0;
  NavPage? _last;
  List<NavPage> get visible => widget.visible;
  NavPage get current => widget.current;

  // 选中胶囊占两格。一次拖动沿用按下时的格宽，避免重排后反复选中相邻页。
  void _pick(PointerEvent event, double width) {
    if (_pointer != event.pointer || visible.isEmpty || width <= 0) return;
    final x = event.localPosition.dx;
    final dx = Directionality.of(context) == TextDirection.rtl ? width - x : x;
    final slot =
        (dx * (visible.length + 1) / width).floor().clamp(0, visible.length);
    final page = visible[slot > _start ? slot - 1 : slot];
    if (_last == page) return;
    _last = page;
    widget.onSelect(page);
  }

  void _release(PointerEvent event) {
    if (_pointer == event.pointer) {
      _pointer = null;
      _last = null;
    }
  }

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
          blurSigma: 24,
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
          child: SizedBox(
            height: 48,
            child: LayoutBuilder(
                builder: (context, box) => Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (event) {
                      if (_pointer != null) return;
                      _pointer = event.pointer;
                      _start = math.max(0, visible.indexOf(current));
                      _pick(event, box.maxWidth);
                    },
                    onPointerMove: (event) => _pick(event, box.maxWidth),
                    onPointerUp: _release,
                    onPointerCancel: _release,
                    child: Row(
                      children: [
                        for (final p in visible)
                          Expanded(
                            flex: p == current ? 2 : 1,
                            child: Semantics(
                              onTap: () => widget.onSelect(p),
                              button: true,
                              selected: p == current,
                              label: S.t('nav_${p.id}'),
                              excludeSemantics: true,
                              child: p == current
                                  ? LiquidChromeMetalBox(
                                      tone: LiquidChromeMetalTone.solid,
                                      borderRadius: 999,
                                      elevated: true,
                                      child: Center(
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8),
                                          child: Row(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const SizedBox(width: 2),
                                              Icon(
                                                p.activeIcon,
                                                size: 18,
                                                color: LiquidChromePalette
                                                    .rimBright,
                                              ),
                                              const SizedBox(width: 5),
                                              Flexible(
                                                child: Text(
                                                  S.t('nav_${p.id}'),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: LiquidChromePalette
                                                        .rimBright,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: Icon(
                                        p.icon,
                                        size: 20,
                                        color: isDark
                                            ? LiquidChromePalette.cream
                                                .withValues(alpha: 0.78)
                                            : LiquidChromePalette.slate,
                                      ),
                                    ),
                            ),
                          ),
                      ],
                    ))),
          ),
        ),
      ),
    );
  }
}
