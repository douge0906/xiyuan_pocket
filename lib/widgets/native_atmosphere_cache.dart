import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// 复用同一套氛围底图缓存的两类 Native 材质：液态玻璃与液态铬。
enum NativeAtmosphereMaterial { glass, chrome }

typedef NativeAtmospherePainterBuilder = CustomPainter Function(
    {required bool isDark, required bool scenic});

/// 一套氛围缓存的强类型身份：相等即表示底图与画师行为完全相同。
/// 画师由 Look 自己创建，调用方不再可能把不同画师塞进同一缓存键。
@immutable
abstract class NativeAtmosphereLook {
  const NativeAtmosphereLook();

  NativeAtmosphereMaterial get material;
  bool get isDark;
  bool get scenic;
  CustomPainter createPainter();
}

/// 内置玻璃/铬氛围；画师函数也是相等性的一部分，静态 tear-off 可稳定复用。
final class NativeAtmosphereStandardLook extends NativeAtmosphereLook {
  const NativeAtmosphereStandardLook({
    required this.material,
    required this.isDark,
    required this.scenic,
    required this.painterBuilder,
  });

  @override
  final NativeAtmosphereMaterial material;
  @override
  final bool isDark;
  @override
  final bool scenic;
  final NativeAtmospherePainterBuilder painterBuilder;

  @override
  CustomPainter createPainter() =>
      painterBuilder(isDark: isDark, scenic: scenic);

  @override
  bool operator ==(Object other) =>
      other is NativeAtmosphereStandardLook &&
      other.material == material &&
      other.isDark == isDark &&
      other.scenic == scenic &&
      other.painterBuilder == painterBuilder;

  @override
  int get hashCode => Object.hash(material, isDark, scenic, painterBuilder);
}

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
  NativeAtmosphereAssets._(this.look)
      : material = look.material,
        isDark = look.isDark,
        scenic = look.scenic;

  // 仅保留在用的 Look；最后一个宿主释放时移除条目并释放 Notifier/图像。
  static final Map<NativeAtmosphereLook, NativeAtmosphereAssets> _byLook = {};

  static NativeAtmosphereAssets of(NativeAtmosphereLook look) =>
      _byLook.putIfAbsent(look, () => NativeAtmosphereAssets._(look));

  final NativeAtmosphereLook look;
  final NativeAtmosphereMaterial material;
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
    if (identical(_byLook[look], this)) _byLook.remove(look);
  }

  // 同一 look 的常用图像：半分辨率底图 + regular/clear 两张全物理分辨率
  // 预模糊图；旋转/分屏换尺寸时旧图按 LRU 淘汰（旋转瞬间最多多留两张）。
  static const int _maxImages = 5;

  static String _key(Size logical, double dpr, double sigma) =>
      '${logical.width.round()}x${logical.height.round()}@${dpr.toStringAsFixed(2)}#${sigma.toStringAsFixed(2)}';

  /// 缓存未就绪或不可用时的实时底图画师（与预模糊源完全同一份实现）。
  CustomPainter createPainter() => look.createPainter();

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
    final painter = createPainter();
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

/// 在局部矩形内采样整页氛围图（与底图宿主坐标对齐），可选居中缩放。
/// 只绘制区域对应的源 ROI，避免为每张卡片光栅化整屏纹理。
class NativeAtmosphereSample extends LeafRenderObjectWidget {
  const NativeAtmosphereSample({
    super.key,
    required this.image,
    required this.viewport,
    required this.hostKey,
    this.zoom = 1.0,
    this.focus = Offset.zero,
    this.colorFilter,
  });

  final ui.Image image;
  final Size viewport;
  final GlobalKey hostKey;
  final double zoom;
  final Offset focus;
  final ui.ColorFilter? colorFilter;

  @override
  // ignore: library_private_types_in_public_api
  _RenderNativeAtmosphereSample createRenderObject(BuildContext context) =>
      _RenderNativeAtmosphereSample(
        image: image,
        viewport: viewport,
        hostKey: hostKey,
        zoom: zoom,
        focus: focus,
        colorFilter: colorFilter,
      );

  @override
  void updateRenderObject(
      BuildContext context,
      // ignore: library_private_types_in_public_api
      covariant _RenderNativeAtmosphereSample renderObject) {
    renderObject
      ..image = image
      ..viewport = viewport
      ..hostKey = hostKey
      ..zoom = zoom
      ..focus = focus
      ..colorFilter = colorFilter;
  }
}

class _RenderNativeAtmosphereSample extends RenderBox {
  _RenderNativeAtmosphereSample({
    required ui.Image image,
    required Size viewport,
    required GlobalKey hostKey,
    required double zoom,
    required Offset focus,
    ui.ColorFilter? colorFilter,
  })  : _image = image,
        _viewport = viewport,
        _hostKey = hostKey,
        _zoom = zoom,
        _focus = focus,
        _colorFilter = colorFilter;

  ui.Image _image;
  Size _viewport;
  GlobalKey _hostKey;
  double _zoom;
  Offset _focus;
  ui.ColorFilter? _colorFilter;

  set image(ui.Image value) {
    if (identical(value, _image)) return;
    _image = value;
    markNeedsPaint();
  }

  set viewport(Size value) {
    if (value == _viewport) return;
    _viewport = value;
    markNeedsPaint();
  }

  set hostKey(GlobalKey value) {
    if (value == _hostKey) return;
    _hostKey = value;
    markNeedsPaint();
  }

  set zoom(double value) {
    if (value == _zoom) return;
    _zoom = value;
    markNeedsPaint();
  }

  set focus(Offset value) {
    if (value == _focus) return;
    _focus = value;
    markNeedsPaint();
  }

  set colorFilter(ui.ColorFilter? value) {
    if (value == _colorFilter) return;
    _colorFilter = value;
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    _paintNativeAtmosphereSample(
      canvas: context.canvas,
      origin: this,
      size: size,
      paintOffset: offset,
      image: _image,
      viewport: _viewport,
      hostKey: _hostKey,
      zoom: _zoom,
      focus: _focus,
      colorFilter: _colorFilter,
    );
  }
}

/// 在 [child] 背后先绘制采样图，再按原约束与原位置绘制 child：
/// 用于卡片/胶囊的缓存氛围背景，不改变任何布局或命中测试。
class NativeAtmosphereSampleBox extends SingleChildRenderObjectWidget {
  const NativeAtmosphereSampleBox({
    super.key,
    required this.image,
    required this.viewport,
    required this.hostKey,
    this.zoom = 1.0,
    this.focus = Offset.zero,
    super.child,
  });

  final ui.Image image;
  final Size viewport;
  final GlobalKey hostKey;
  final double zoom;
  final Offset focus;

  @override
  // ignore: library_private_types_in_public_api
  _RenderNativeAtmosphereSampleBox createRenderObject(BuildContext context) =>
      _RenderNativeAtmosphereSampleBox(
        image: image,
        viewport: viewport,
        hostKey: hostKey,
        zoom: zoom,
        focus: focus,
      );

  @override
  void updateRenderObject(
      BuildContext context,
      // ignore: library_private_types_in_public_api
      covariant _RenderNativeAtmosphereSampleBox renderObject) {
    renderObject
      ..image = image
      ..viewport = viewport
      ..hostKey = hostKey
      ..zoom = zoom
      ..focus = focus;
  }
}

class _RenderNativeAtmosphereSampleBox extends RenderProxyBox {
  _RenderNativeAtmosphereSampleBox({
    required ui.Image image,
    required Size viewport,
    required GlobalKey hostKey,
    required double zoom,
    required Offset focus,
  })  : _image = image,
        _viewport = viewport,
        _hostKey = hostKey,
        _zoom = zoom,
        _focus = focus;

  ui.Image _image;
  Size _viewport;
  GlobalKey _hostKey;
  double _zoom;
  Offset _focus;

  set image(ui.Image value) {
    if (identical(value, _image)) return;
    _image = value;
    markNeedsPaint();
  }

  set viewport(Size value) {
    if (value == _viewport) return;
    _viewport = value;
    markNeedsPaint();
  }

  set hostKey(GlobalKey value) {
    if (value == _hostKey) return;
    _hostKey = value;
    markNeedsPaint();
  }

  set zoom(double value) {
    if (value == _zoom) return;
    _zoom = value;
    markNeedsPaint();
  }

  set focus(Offset value) {
    if (value == _focus) return;
    _focus = value;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isFinite && !size.isEmpty) {
      _paintNativeAtmosphereSample(
        canvas: context.canvas,
        origin: this,
        size: size,
        paintOffset: offset,
        image: _image,
        viewport: _viewport,
        hostKey: _hostKey,
        zoom: _zoom,
        focus: _focus,
      );
    }
    super.paint(context, offset);
  }
}

/// 公共采样绘制：区域局部坐标对齐到宿主坐标；不修改调用者画布变换。
void _paintNativeAtmosphereSample({
  required Canvas canvas,
  required RenderObject origin,
  required Size size,
  required Offset paintOffset,
  required ui.Image image,
  required Size viewport,
  required GlobalKey hostKey,
  required double zoom,
  required Offset focus,
  ui.ColorFilter? colorFilter,
}) {
  if (viewport.isEmpty || image.width == 0 || image.height == 0) return;
  final host = hostKey.currentContext?.findRenderObject();
  if (host is! RenderBox || !host.attached) return;
  // 采样区域局部 (0,0) 在底图宿主（整页）坐标系里的位置；与所在图层无关。
  final delta =
      MatrixUtils.transformPoint(origin.getTransformTo(host), Offset.zero);
  canvas.save();
  canvas.translate(paintOffset.dx, paintOffset.dy);
  if (zoom != 1.0) {
    canvas.translate(focus.dx, focus.dy);
    canvas.scale(zoom);
    canvas.translate(-focus.dx, -focus.dy);
  }
  // 缓存图覆盖整个宿主；换算到宿主坐标后整张对齐。
  canvas.translate(-delta.dx, -delta.dy);
  Rect fRoi;
  if (zoom == 1.0) {
    fRoi = Rect.fromLTWH(delta.dx, delta.dy, size.width, size.height);
  } else {
    fRoi = Rect.fromLTRB(
      delta.dx + focus.dx + (0 - focus.dx) / zoom,
      delta.dy + focus.dy + (0 - focus.dy) / zoom,
      delta.dx + focus.dx + (size.width - focus.dx) / zoom,
      delta.dy + focus.dy + (size.height - focus.dy) / zoom,
    );
  }
  fRoi = fRoi.inflate(1.0).intersect(Offset.zero & viewport);
  if (fRoi.isEmpty) {
    canvas.restore();
    return;
  }
  // 预模糊底图是全物理分辨率：换到图像像素单位后贴回；缩放时用双线性，
  // 与实时 ImageFilter.matrix(filterQuality: low) 的光学采样一致。
  final inv = viewport.width / image.width;
  final k = image.width / viewport.width;
  final srcRoi = Rect.fromLTRB(
    fRoi.left * k,
    fRoi.top * k,
    fRoi.right * k,
    fRoi.bottom * k,
  );
  canvas.save();
  canvas.scale(inv, inv);
  canvas.drawImageRect(
    image,
    srcRoi,
    srcRoi,
    Paint()
      ..filterQuality = FilterQuality.low
      ..isAntiAlias = false
      ..colorFilter = colorFilter,
  );
  canvas.restore();
  canvas.restore();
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
    required this.material,
    required this.assets,
    required this.revision,
    required this.logicalSize,
    required this.dpr,
    required this.hostKey,
    required super.child,
  });

  /// 当前页面是否启用了 Native 氛围缓存；普通风格/液态铬页保持同一根结构但不向子树提供缓存。
  final bool active;
  final NativeAtmosphereMaterial material;
  final NativeAtmosphereAssets assets;
  final int revision;
  final Size logicalSize;
  final double dpr;

  /// 底图宿主 Stack 的 [GlobalKey]：卡片用它换算“页面坐标 → 卡片局部坐标”。
  final GlobalKey hostKey;

  static NativeAtmosphereScope? maybeOf(
      BuildContext context, NativeAtmosphereMaterial material) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<NativeAtmosphereScope>();
    return scope != null && scope.active && scope.material == material
        ? scope
        : null;
  }

  @override
  bool updateShouldNotify(NativeAtmosphereScope oldWidget) =>
      active != oldWidget.active ||
      material != oldWidget.material ||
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
    required this.look,
    required this.child,
    this.enabled = true,
    this.fallbackBackground,
  });

  final NativeAtmosphereLook look;
  final Widget child;

  /// 是否用缓冲的氛围底图替代实时渐变；关闭时在同一背景槽位渲染 [fallbackBackground]。
  final bool enabled;
  final Widget? fallbackBackground;

  @override
  State<NativeAtmosphereHost> createState() => _NativeAtmosphereHostState();
}

class _NativeAtmosphereHostState extends State<NativeAtmosphereHost> {
  NativeAtmosphereAssets? _scopeAssets;
  NativeAtmosphereAssets? _acquired;
  final GlobalKey _hostKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _sync();
    // 仅在禁用态懒建占位对象，避免启用态 initState 构造一份立即被覆盖的废弃实例。
    _scopeAssets ??= NativeAtmosphereAssets._(widget.look);
  }

  @override
  void didUpdateWidget(covariant NativeAtmosphereHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.look != widget.look || oldWidget.enabled != widget.enabled) {
      _sync();
      _scopeAssets ??= NativeAtmosphereAssets._(widget.look);
    }
  }

  void _sync() {
    if (!widget.enabled) {
      _release();
      return;
    }
    final next = NativeAtmosphereAssets.of(widget.look);
    _scopeAssets = next;
    if (identical(_acquired, next)) return;
    _release();
    next.acquire();
    next.revision.addListener(_onRevision);
    _acquired = next;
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
    final assets = _scopeAssets ??= NativeAtmosphereAssets._(widget.look);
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
                        painter: assets.createPainter(),
                      ),
              ),
            )
          : (widget.fallbackBackground ?? const SizedBox.shrink());
      return NativeAtmosphereScope(
        active: enabled,
        material: widget.look.material,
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
