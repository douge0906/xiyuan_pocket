import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Native 液态玻璃的静态氛围底图（Sky / Midnight 流体渐变与光斑）。
///
/// 只依赖明暗与 scenic 两个参数，尺寸由画布决定，因此整页可以复用同一张
/// GPU 图像，而不必在每一帧重新执行七层径向/线性渐变着色。
class NativeAtmospherePainter extends CustomPainter {
  const NativeAtmospherePainter({required this.isDark, required this.scenic});

  final bool isDark;
  final bool scenic;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final dark = isDark;

    // 1. iOS 26 Sky / Midnight 液态渐变底布（提供足够丰富的色相梯度供液态玻璃折射提饱和）
    final basePaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [
                Color(0xFF0A1428),
                Color(0xFF0B0F1F),
                Color(0xFF080C15),
              ]
            : const [
                Color(0xFFD6EAFF),
                Color(0xFFEDF2FC),
                Color(0xFFF3F6FB),
              ],
        stops: const [0.0, 0.48, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, basePaint);

    // 2. 顶部天光天青色流体光带（让顶部导航按钮与 Hero 玻璃卡折射出清晰天际线）
    void drawOrb(Offset center, double radius, Color color, double alpha) {
      final p = Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: alpha),
            color.withValues(alpha: alpha * 0.36),
            color.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.46, 1.0],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, p);
    }

    final w = size.width;
    final h = size.height;

    if (dark) {
      drawOrb(
        Offset(w * 0.16, scenic ? 115 : 80),
        w * (scenic ? 0.72 : 0.56),
        const Color(0xFF1D6BFF),
        scenic ? 0.44 : 0.30,
      );
      drawOrb(
        Offset(w * 0.86, scenic ? 185 : 130),
        w * 0.62,
        const Color(0xFF6D4AFF),
        scenic ? 0.36 : 0.24,
      );
      drawOrb(
        Offset(w * 0.78, h * 0.56),
        w * 0.55,
        const Color(0xFF0EA5E9),
        0.22,
      );
      // 底部微光色带，让悬浮 LiquidGlassTabBar 下方始终有可折射的极光色彩
      drawOrb(
        Offset(w * 0.26, h * 0.90),
        w * 0.58,
        const Color(0xFF2563EB),
        0.26,
      );
      drawOrb(
        Offset(w * 0.78, h * 0.92),
        w * 0.48,
        const Color(0xFF7C3AED),
        0.22,
      );
    } else {
      // 浅色 iOS 26 Glacial Sky + Periwinkle + Sunlit Apricot 流体网格光斑
      drawOrb(
        Offset(w * 0.14, scenic ? 105 : 70),
        w * (scenic ? 0.76 : 0.60),
        const Color(0xFF5EB8FF),
        scenic ? 0.42 : 0.28,
      );
      drawOrb(
        Offset(w * 0.88, scenic ? 145 : 100),
        w * (scenic ? 0.62 : 0.50),
        const Color(0xFFFFC278),
        scenic ? 0.46 : 0.30,
      );
      drawOrb(
        Offset(w * 0.54, scenic ? 290 : 230),
        w * 0.66,
        const Color(0xFF9FB4FF),
        scenic ? 0.30 : 0.20,
      );
      // 中下段轻柔青蓝与薰衣草光晕，保证列表卡片与底部悬浮液态玻璃栏持续折射色彩
      drawOrb(
        Offset(w * 0.18, h * 0.64),
        w * 0.58,
        const Color(0xFF7DD3FC),
        0.24,
      );
      drawOrb(
        Offset(w * 0.82, h * 0.84),
        w * 0.62,
        const Color(0xFFA5B4FC),
        0.28,
      );
      drawOrb(
        Offset(w * 0.32, h * 0.94),
        w * 0.52,
        const Color(0xFF60A5FA),
        0.22,
      );
    }
  }

  @override
  bool shouldRepaint(covariant NativeAtmospherePainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.scenic != scenic;
}

/// 底图（未模糊）按半个物理分辨率保存即可（整屏平滑渐变经双线性重采样观感不变）。
/// 但预模糊结果供玻璃透镜逐帧 1:1 采样，必须与物理像素一致，否则双线性升采样
/// 在 Impeller/Vulkan 上每帧成本高约一个数量级。
const double _kCacheScale = 0.5;

/// 某个明暗/scenic 组合下的 Native 氛围 GPU 图像缓存。
///
/// 同一帧里所有需要“整页氛围底图”或“预模糊氛围底图”的液态玻璃共享这些图像：
///   * `sigma == 0`：未模糊的底图，用于替代每帧重放七层渐变。
///   * `sigma > 0`：按玻璃材质同一 sigma 预模糊后的底图，卡片直接采样它，
///     省掉每帧的 BackdropFilter 模糊和背景快照。
class NativeAtmosphereAssets {
  NativeAtmosphereAssets._(this.isDark, this.scenic);

  // 仅保留在用的明暗/scenic look；不持有图像，图像随宿主 acquire/release。
  static final Map<String, NativeAtmosphereAssets> _byLook = {};

  static NativeAtmosphereAssets of(
          {required bool isDark, required bool scenic}) =>
      _byLook.putIfAbsent(
        '$isDark/$scenic',
        () => NativeAtmosphereAssets._(isDark, scenic),
      );

  final bool isDark;
  final bool scenic;

  final Map<String, ui.Image> _images = {};
  final Set<String> _pending = {};
  final ValueNotifier<int> revision = ValueNotifier<int>(0);
  int _refCount = 0;

  /// 是否仍有底图/预模糊图在后台生成（测试等待缓存就绪用）。
  bool get hasPendingRenders => _pending.isNotEmpty;

  /// 宿主启用 Native 氛围缓存时持有；最后一个宿主释放后立刻归还 GPU 图像，
  /// 避免亮/暗、scenic 各组合与离开的页面长期常驻。
  void acquire() {
    _refCount++;
  }

  void release() {
    if (_refCount > 0) _refCount--;
    if (_refCount > 0) return;
    for (final image in _images.values) {
      image.dispose();
    }
    _images.clear();
  }

  // 同一 look 的常用图像：半分辨率底图 + regular/clear 两张全物理分辨率
  // 预模糊图；旋转/分屏换尺寸时旧图按 LRU 淘汰（旋转瞬间最多多留两张）。
  static const int _maxImages = 5;

  static String _key(Size logical, double dpr, double sigma) =>
      '${logical.width.round()}x${logical.height.round()}@${dpr.toStringAsFixed(2)}#${sigma.toStringAsFixed(2)}';

  /// 取立即可用的图像；未缓存时返回 null 并在后台渲染，完成后 [revision] 自增。
  ui.Image? image({
    required Size logical,
    required double dpr,
    required double sigma,
  }) {
    if (_refCount == 0) return null;
    if (!logical.width.isFinite || !logical.height.isFinite) return null;
    if (logical.isEmpty || dpr <= 0) return null;
    final key = _key(logical, dpr, sigma);
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      return cached;
    }
    if (_pending.add(key)) {
      unawaited(_render(key, logical, dpr, sigma));
    }
    return null;
  }

  Future<void> _render(
      String key, Size logical, double dpr, double sigma) async {
    final fullRes = sigma > 0.01;
    final scale = fullRes ? dpr : dpr * _kCacheScale;
    final w = math.max(1, (logical.width * scale).round());
    final h = math.max(1, (logical.height * scale).round());
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(scale);
    final painter = NativeAtmospherePainter(isDark: isDark, scenic: scenic);
    if (sigma > 0.01) {
      // 先按逻辑像素建立与页面等大的图层并施加高斯模糊，再整体缩到缓存分辨率。
      canvas.saveLayer(
        Offset.zero & logical,
        ui.Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: sigma,
            sigmaY: sigma,
            tileMode: ui.TileMode.clamp,
          ),
      );
      painter.paint(canvas, logical);
      canvas.restore();
    } else {
      painter.paint(canvas, logical);
    }
    final picture = recorder.endRecording();
    try {
      final bitmap = await picture.toImage(w, h);
      if (_refCount == 0) {
        // 渲染期间最后一个宿主已离开：丢弃结果，不把整屏纹理留在静态表里。
        bitmap.dispose();
        return;
      }
      _images.remove(key)?.dispose();
      _images[key] = bitmap;
      _trim();
      revision.value++;
    } catch (_) {
      // 离屏图像不可用时保持占位绘制（实时渐变 / BackdropFilter 回退）。
    } finally {
      _pending.remove(key);
      picture.dispose();
    }
  }

  void _trim() {
    while (_images.length > _maxImages) {
      final oldest = _images.keys.first;
      _images.remove(oldest)?.dispose();
    }
  }
}

/// 向整页子树公开“当前背景就是 Native 氛围底图”及对应缓存。
///
/// 只有真正的 Native 液态玻璃氛围页才会提供这个 inherited scope；
/// 自定义背景（课表图片/纯色）、对话框 Overlay 等子树找不到它，
/// 因而继续走实时 BackdropFilter，不改变任何显示。
class NativeAtmosphereScope extends InheritedWidget {
  const NativeAtmosphereScope({
    super.key,
    required this.active,
    required this.assets,
    required this.revision,
    required this.logicalSize,
    required this.dpr,
    required this.hostKey,
    required super.child,
  });

  /// 当前页面是否启用了 Native 氛围缓存；普通风格/液态铬页保持同一根结构但不向子树提供缓存。
  final bool active;
  final NativeAtmosphereAssets assets;
  final int revision;
  final Size logicalSize;
  final double dpr;

  /// 底图宿主 Stack 的 [GlobalKey]：卡片用它换算“页面坐标 → 卡片局部坐标”。
  final GlobalKey hostKey;

  static NativeAtmosphereScope? maybeOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<NativeAtmosphereScope>();
    return scope != null && scope.active ? scope : null;
  }

  @override
  bool updateShouldNotify(NativeAtmosphereScope oldWidget) =>
      active != oldWidget.active ||
      assets != oldWidget.assets ||
      revision != oldWidget.revision ||
      logicalSize != oldWidget.logicalSize ||
      dpr != oldWidget.dpr ||
      hostKey != oldWidget.hostKey;
}

/// Native 液态玻璃透明页的统一底图宿主：
///   * 背景优先使用缓存的未模糊底图（启动首帧/缓存未就绪时用实时渐变占位）；
///   * 在子树外提供 [NativeAtmosphereScope]；
///   * 缓存图像就绪或明暗变化时刷新一次。
class NativeAtmosphereHost extends StatefulWidget {
  const NativeAtmosphereHost({
    super.key,
    required this.isDark,
    required this.scenic,
    required this.child,
    this.enabled = true,
    this.fallbackBackground,
  });

  final bool isDark;
  final bool scenic;
  final Widget child;

  /// 是否用缓冲的氛围底图替代实时渐变；关闭时在同一背景槽位渲染 [fallbackBackground]。
  final bool enabled;
  final Widget? fallbackBackground;

  @override
  State<NativeAtmosphereHost> createState() => _NativeAtmosphereHostState();
}

class _NativeAtmosphereHostState extends State<NativeAtmosphereHost> {
  late NativeAtmosphereAssets _scopeAssets;
  NativeAtmosphereAssets? _acquired;
  final GlobalKey _hostKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant NativeAtmosphereHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isDark != widget.isDark ||
        oldWidget.scenic != widget.scenic ||
        oldWidget.enabled != widget.enabled) {
      _sync();
    }
  }

  void _sync() {
    _scopeAssets = NativeAtmosphereAssets.of(
      isDark: widget.isDark,
      scenic: widget.scenic,
    );
    if (!widget.enabled) {
      _release();
      return;
    }
    if (identical(_acquired, _scopeAssets)) return;
    _release();
    _scopeAssets.acquire();
    _scopeAssets.revision.addListener(_onRevision);
    _acquired = _scopeAssets;
  }

  void _release() {
    final acquired = _acquired;
    if (acquired == null) return;
    acquired.revision.removeListener(_onRevision);
    acquired.release();
    _acquired = null;
  }

  void _onRevision() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assets = _scopeAssets;
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    return LayoutBuilder(builder: (context, constraints) {
      final fallbackSize = MediaQuery.maybeSizeOf(context) ?? Size.zero;
      final logical =
          constraints.hasBoundedWidth && constraints.hasBoundedHeight
              ? constraints.biggest
              : fallbackSize;
      final enabled = widget.enabled;
      final base =
          enabled ? assets.image(logical: logical, dpr: dpr, sigma: 0) : null;
      final Widget background = enabled
          ? RepaintBoundary(
              child: ClipRect(
                child: base != null
                    ? RawImage(
                        image: base,
                        fit: BoxFit.fill,
                        filterQuality: FilterQuality.low,
                      )
                    : CustomPaint(
                        painter: NativeAtmospherePainter(
                          isDark: widget.isDark,
                          scenic: widget.scenic,
                        ),
                      ),
              ),
            )
          : (widget.fallbackBackground ?? const SizedBox.shrink());
      return NativeAtmosphereScope(
        active: enabled,
        assets: assets,
        revision: assets.revision.value,
        logicalSize: logical,
        dpr: dpr,
        hostKey: _hostKey,
        child: Stack(
          key: _hostKey,
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: background,
              ),
            ),
            widget.child,
          ],
        ),
      );
    });
  }
}
