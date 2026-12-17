import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';

/// 全局「墨滴破屏」主题 / 风格 / 色彩切换动效宿主与控制器（Ink Drop Circular Theme Flip）。
///
/// 完整保留参考实现 `ink-drop-circular-theme-flip.tsx` 的时序、谐波轮廓与 metaball 物理参数：
///   · 泼墨覆盖时长 `POUR_DUR = 1.02s`
///   · 急速溅开 + 缓入缓出重墨蔓延：`splat = 44 * (1 - exp(-e * 20))`，
///     `grow = (p^1.7 * (1 - 0.35*p)) / 0.65`，`R = splat + rMax * min(1, grow * (0.55 + 0.45*smooth(1.2*p)))`
///   · 140 采样点 4 阶谐波液态边缘（正波峰 `pos*pos*0.9` 锐化成液指）+ `amp = 0.15*exp(-3.4*e) + 0.016*(1-p)`
///   · 前 `0.5s` 伴随 11 颗主飞溅冠滴 + 11 颗卫星小墨滴受重力弧线下落（`+ e*e*160`）
///   · 边缘 metaball 柔和融合（blur σ=5 + alpha 斜率 20 阈值矩阵）与接触阴影（alpha 0.30, dy +5）
///
/// 原理：切换瞬间截取旧画面 GPU `ui.Image` 盖于顶层，新主题/风格在底层实时渲染，
/// 每帧以 `BlendMode.dstOut` 将扩张中的有机墨滴形态从旧画布挖穿，零双重渲染且支持任意风格/色彩切换。
class InkDropThemeFlip {
  InkDropThemeFlip._();

  static _InkDropThemeFlipHostState? _host;
  static Offset? _lastPointerGlobal;

  /// 由全局 `Listener` 自动记录最后一次手指按下的屏幕坐标。
  static void recordPointer(Offset globalPosition) {
    _lastPointerGlobal = globalPosition;
  }

  /// 触发墨滴破屏切换；自动从最后点击位置（或指定 [origin]）破屏扩散。
  ///
  /// 若未挂载宿主、开启了系统减弱动效、或处于单元测试环境，直接同步执行 [onApply]。
  static Future<void> flip(
    VoidCallback onApply, {
    Offset? origin,
  }) async {
    final host = _host;
    if (host == null || !host.mounted) {
      onApply();
      return;
    }
    await host.triggerFlip(
      onApply: onApply,
      origin: origin ?? _lastPointerGlobal,
    );
  }
}

/// 包裹根部 `MaterialApp` 的墨滴破屏转场宿主。
class InkDropThemeFlipHost extends StatefulWidget {
  const InkDropThemeFlipHost({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<InkDropThemeFlipHost> createState() => _InkDropThemeFlipHostState();
}

class _InkDropThemeFlipHostState extends State<InkDropThemeFlipHost>
    with SingleTickerProviderStateMixin {
  static const double _kPourDur = 1.02;

  final GlobalKey _boundaryKey = GlobalKey();
  late final Ticker _ticker;

  ui.Image? _snapshot;
  Offset _origin = Offset.zero;
  double _seed = 0.7;
  double _elapsed = 0.0;
  Duration? _lastTick;
  bool _active = false;
  bool _castContactShadow = true;

  @override
  void initState() {
    super.initState();
    InkDropThemeFlip._host = this;
    _ticker = createTicker(_onTick);
  }

  @override
  void dispose() {
    if (InkDropThemeFlip._host == this) {
      InkDropThemeFlip._host = null;
    }
    _ticker.dispose();
    _snapshot?.dispose();
    _snapshot = null;
    super.dispose();
  }

  Future<void> triggerFlip({
    required VoidCallback onApply,
    Offset? origin,
  }) async {
    if (!mounted) {
      onApply();
      return;
    }
    final bindingName = WidgetsBinding.instance.runtimeType.toString();
    final isTestEnv = bindingName.contains('Test');
    final reduceMotion =
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ||
            WidgetsBinding.instance.platformDispatcher.accessibilityFeatures
                .disableAnimations;
    if (isTestEnv || reduceMotion || UiPrefs.motion <= 0.05) {
      onApply();
      return;
    }

    final renderObj = _boundaryKey.currentContext?.findRenderObject();
    if (renderObj is! RenderRepaintBoundary || !renderObj.hasSize) {
      onApply();
      return;
    }

    ui.Image? captured;
    try {
      final dpr = (MediaQuery.maybeDevicePixelRatioOf(context) ??
              WidgetsBinding
                  .instance.platformDispatcher.views.first.devicePixelRatio)
          .clamp(1.0, 2.0);
      // 同步取得画面句柄，连续点选时始终按触发顺序应用主题。
      captured = renderObj.toImageSync(pixelRatio: dpr);
    } catch (_) {
      captured = null;
    }

    if (!mounted || captured == null) {
      captured?.dispose();
      onApply();
      return;
    }

    // 决定是否绘制接触阴影（旧画面为浅色纸面时接触阴影最有层次感）
    final isCurrentlyDark = AppTheme.currentMode == ThemeMode.dark ||
        (AppTheme.currentMode == ThemeMode.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    _castContactShadow = !isCurrentlyDark;

    // 立即应用新风格 / 新主题色 / 明暗模式，底层实时渲染新界面
    onApply();

    final size = renderObj.size;
    final clampedOrigin = origin == null
        ? Offset(size.width * 0.5, size.height * 0.35)
        : Offset(
            origin.dx.clamp(0.0, size.width),
            origin.dy.clamp(0.0, size.height),
          );

    _snapshot?.dispose();
    _snapshot = captured;
    _origin = clampedOrigin;
    _seed = (_seed + 2.37) % 10.0;
    _elapsed = 0.0;
    _lastTick = null;
    _active = true;

    if (!_ticker.isActive) {
      _ticker.start();
    }
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final dtRaw = _lastTick == null
        ? 1 / 60
        : (elapsed - _lastTick!).inMicroseconds / 1000000.0;
    _lastTick = elapsed;
    if (dtRaw <= 0) return;

    final speed = UiPrefs.motion.clamp(0.5, 1.5);
    _elapsed += math.min(dtRaw, 1 / 20) * speed;

    if (_elapsed >= _kPourDur) {
      _ticker.stop();
      _snapshot?.dispose();
      _snapshot = null;
      _active = false;
      if (mounted) setState(() {});
      return;
    }

    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => InkDropThemeFlip.recordPointer(e.position),
      child: Stack(
        fit: StackFit.expand,
        textDirection: TextDirection.ltr,
        children: [
          RepaintBoundary(
            key: _boundaryKey,
            child: widget.child,
          ),
          if (_active && _snapshot != null)
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _InkDropCutoutPainter(
                    snapshot: _snapshot!,
                    origin: _origin,
                    elapsed: _elapsed,
                    pourDur: _kPourDur,
                    seed: _seed,
                    castShadow: _castContactShadow,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _InkDropCutoutPainter extends CustomPainter {
  const _InkDropCutoutPainter({
    required this.snapshot,
    required this.origin,
    required this.elapsed,
    required this.pourDur,
    required this.seed,
    required this.castShadow,
  });

  final ui.Image snapshot;
  final Offset origin;
  final double elapsed;
  final double pourDur;
  final double seed;
  final bool castShadow;

  static double _smooth(double x) {
    final p = x.clamp(0.0, 1.0);
    return p * p * (3 - 2 * p);
  }

  static double _hash(int i, double s) {
    final v = math.sin(i * 127.1 + s * 311.7) * 43758.5453;
    return v - v.floorToDouble();
  }

  /// 生成完全一致的 140 点 4 阶谐波墨池路径 + 11 颗主飞溅冠滴 + 11 颗卫星滴。
  Path _buildInkPath(Size size) {
    final w = size.width;
    final h = size.height;
    final cx = origin.dx;
    final cy = origin.dy;
    final e = elapsed;

    final dx = math.max(cx, w - cx);
    final dy = math.max(cy, h - cy);
    final rMax = math.sqrt(dx * dx + dy * dy) * 1.12 + 20.0;
    final p = (e / pourDur).clamp(0.0, 1.0);

    // 参考实现 lines 434-437：急速溅开 + 重墨缓入缓出蔓延
    final splat = 44.0 * (1.0 - math.exp(-e * 20.0));
    final grow = (math.pow(p, 1.7).toDouble() * (1.0 - 0.35 * p)) / 0.65;
    final rBase =
        splat + rMax * math.min(1.0, grow * (0.55 + 0.45 * _smooth(p * 1.2)));
    final amp = 0.15 * math.exp(-e * 3.4) + 0.016 * (1.0 - p);

    final path = Path();
    const n = 140;
    for (var i = 0; i < n; i++) {
      final th = (i / n) * 2.0 * math.pi;
      var wave = 0.0;
      wave += math.sin(th * 3 + seed * 6.1 + e * 1.3) * 0.5;
      wave += math.sin(th * 5 - seed * 3.7 - e * 2.1) * 0.34;
      wave += math.sin(th * 8 + seed * 9.3 + e * 3.0) * 0.22;
      wave += math.sin(th * 13 - seed * 1.9 - e * 4.2) * 0.12;
      final pos = math.max(0.0, wave);
      final r = rBase * (1.0 + amp * (wave + pos * pos * 0.9));
      final x = cx + math.cos(th) * r;
      final y = cy + math.sin(th) * r;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();

    // 11 颗主飞溅冠滴 + 11 颗卫星墨滴（前 0.5s，参考实现 lines 468-480）
    if (e < 0.5) {
      const count = 11;
      for (var i = 0; i < count; i++) {
        final a = ((i + _hash(i, seed) * 0.7) / count) * 2.0 * math.pi + seed;
        final reach = 70.0 + _hash(i + 20, seed) * 90.0;
        final d = 10.0 + reach * (1.0 - math.exp(-e * 9.0)) + e * 60.0;
        final rr =
            (4.5 + _hash(i + 40, seed) * 5.5) * (1.0 - _smooth(e / 0.5) * 0.5);
        if (rr > 0.3) {
          final dx1 = cx + math.cos(a) * d;
          final dy1 = cy + math.sin(a) * d * 0.92 + e * e * 160.0;
          path.addOval(Rect.fromCircle(center: Offset(dx1, dy1), radius: rr));

          final d2 = d * 0.62;
          final dx2 = cx + math.cos(a + 0.16) * d2;
          final dy2 = cy + math.sin(a + 0.16) * d2;
          path.addOval(
            Rect.fromCircle(center: Offset(dx2, dy2), radius: rr * 0.62),
          );
        }
      }
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final fullRect = Offset.zero & size;
    final srcRect = Rect.fromLTWH(
      0,
      0,
      snapshot.width.toDouble(),
      snapshot.height.toDouble(),
    );

    final inkPath = _buildInkPath(size);

    // 1. 在旧画面上绘制一层可挖穿图层，并用 metaball 融合后的墨滴路径挖穿出底层的新主题
    canvas.saveLayer(fullRect, Paint());
    canvas.drawImageRect(
      snapshot,
      srcRect,
      fullRect,
      Paint()..filterQuality = FilterQuality.medium,
    );

    // 浅色旧画布上给墨滴外缘叠一层柔和接触阴影（参考实现 alpha 0.30, dy +5, blur 9）
    if (castShadow) {
      canvas.save();
      canvas.translate(0, 5);
      canvas.drawPath(
        inkPath,
        Paint()
          ..color = const Color(0x4D000000)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 8.0
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0),
      );
      canvas.restore();
    }

    // Metaball 融合（blur σ=5 + steep alpha threshold SL=20）后用独立 dstOut 层挖穿旧画面，
    // 拆分两层 saveLayer 以确保 Impeller OpenGLES / Vulkan 与 Skia 下表现完全一致。
    const double sl = 20.0;
    const double off = (0.5 - sl / 2.0) * 255.0;
    canvas.saveLayer(fullRect, Paint()..blendMode = BlendMode.dstOut);
    canvas.saveLayer(
      fullRect,
      Paint()
        ..imageFilter = ui.ImageFilter.compose(
          outer: const ColorFilter.matrix(<double>[
            0,
            0,
            0,
            0,
            255,
            0,
            0,
            0,
            0,
            255,
            0,
            0,
            0,
            0,
            255,
            0,
            0,
            0,
            sl,
            off,
          ]),
          inner: ui.ImageFilter.blur(sigmaX: 5.0, sigmaY: 5.0),
        ),
    );
    canvas.drawPath(inkPath, Paint()..color = Colors.white);
    canvas.restore();
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _InkDropCutoutPainter oldDelegate) =>
      oldDelegate.elapsed != elapsed ||
      oldDelegate.snapshot != snapshot ||
      oldDelegate.origin != origin;
}
