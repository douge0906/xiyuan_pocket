import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';

import '../services/ui_prefs.dart';
import 'native_atmosphere_cache.dart';

/// iOS 26 Liquid Glass GPU 着色器缓存（参考 0kzh/glisse 光学模型）。
///
/// 固定 iOS 导航使用屏幕空间着色器，滚动卡片使用局部透镜与实时背景模糊。
class LiquidGlassShader {
  LiquidGlassShader._();

  static const String assetPath = 'shaders/liquid_glass.frag';

  static ui.FragmentProgram? _program;
  static Future<void>? _loading;
  static final ValueNotifier<int> readyNotifier = ValueNotifier<int>(0);

  static ui.FragmentProgram? get program => _program;

  static bool get isHardwareActive =>
      ui.ImageFilter.isShaderFilterSupported && _program != null;

  /// 预加载着色器资产（幂等、异常安全）。
  static Future<void> ensureLoaded() {
    if (_program != null) return Future<void>.value();
    _loading ??= _loadInternal();
    return _loading!;
  }

  static Future<void> _loadInternal() async {
    try {
      _program = await ui.FragmentProgram.fromAsset(assetPath);
      readyNotifier.value++;
    } catch (_) {
      // 测试环境或不支持运行时着色器时静默回退到本地高光绘制
    }
  }
}

/// Glisse / SwiftUI 对应材质档位。
enum LiquidGlassVariant {
  regular,
  clear,
  bar,
  lens,
}

@immutable
class _GlassOpticsSpec {
  const _GlassOpticsSpec({
    required this.depth,
    required this.bend,
    required this.split,
    required this.zoom,
    required this.blur,
    required this.saturation,
    required this.gain,
    required this.rimShineLight,
    required this.rimShineDark,
    required this.rimMode,
    required this.defaultTintLight,
    required this.defaultTintDark,
  });

  final double depth;
  final double bend;
  final double split;
  final double zoom;
  final double blur;
  final double saturation;
  final double gain;
  final double rimShineLight;
  final double rimShineDark;
  final double rimMode;
  final Color defaultTintLight;
  final Color defaultTintDark;

  static const _GlassOpticsSpec regular = _GlassOpticsSpec(
    depth: 22.0,
    bend: 12.0,
    split: 0.18,
    zoom: 1.015,
    blur: 10.5,
    saturation: 1.65,
    gain: 1.03,
    rimShineLight: 0.68,
    rimShineDark: 0.34,
    rimMode: 0.0,
    defaultTintLight: Color(0x88FFFFFF),
    defaultTintDark: Color(0x80222632),
  );

  static const _GlassOpticsSpec clear = _GlassOpticsSpec(
    depth: 26.0,
    bend: 19.0,
    split: 0.28,
    zoom: 1.038,
    blur: 2.6,
    saturation: 1.85,
    gain: 1.06,
    rimShineLight: 0.84,
    rimShineDark: 0.44,
    rimMode: 0.0,
    defaultTintLight: Color(0x45FFFFFF),
    defaultTintDark: Color(0x40262C3C),
  );

  static const _GlassOpticsSpec bar = _GlassOpticsSpec(
    depth: 22.0,
    bend: 20.0,
    split: 0.30,
    zoom: 1.03,
    blur: 5.2,
    saturation: 1.95,
    gain: 1.06,
    rimShineLight: 0.86,
    rimShineDark: 0.44,
    rimMode: 1.0,
    defaultTintLight: Color(0x52FCFDFF), // crystal-clear floating iOS 26 bar
    defaultTintDark: Color(0x66242834),
  );

  static const _GlassOpticsSpec lens = _GlassOpticsSpec(
    depth: 18.0,
    bend: 24.0,
    split: 0.36,
    zoom: 1.085,
    blur: 1.0,
    saturation: 1.98,
    gain: 1.08,
    rimShineLight: 0.92,
    rimShineDark: 0.52,
    rimMode: 0.0,
    defaultTintLight: Color(0x2BFFFFFF),
    defaultTintDark: Color(0x2BFFFFFF),
  );

  static _GlassOpticsSpec of(LiquidGlassVariant variant) => switch (variant) {
        LiquidGlassVariant.regular => regular,
        LiquidGlassVariant.clear => clear,
        LiquidGlassVariant.bar => bar,
        LiquidGlassVariant.lens => lens,
      };
}

/// iOS 26 液态玻璃表面容器。
///
/// 滚动卡片只使用局部坐标，避免复用离屏纹理时采到视口外的黑色。
class LiquidGlassSurface extends StatefulWidget {
  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.borderRadius = 24.0,
    this.variant = LiquidGlassVariant.regular,
    this.tint,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.shadows,
    this.refractionScale = 1.0,
    this.pointerNorm = const Offset(0.5, 0.5),
    this.pressStrength = 0.0,
    this.clipBehavior = Clip.antiAlias,
    this.preferAtmosphereCache,
  });

  final Widget child;
  final double borderRadius;
  final LiquidGlassVariant variant;
  final Color? tint;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final List<BoxShadow>? shadows;
  final double refractionScale;
  final Offset pointerNorm;
  final double pressStrength;
  final Clip clipBehavior;

  /// 是否允许直接采样“预模糊的 Native 氛围底图”。
  ///
  /// `null`（默认）：仅 regular 卡片在 Native 液态玻璃氛围页内启用；
  /// `true`：确认该表面只盖在氛围底图上（如首页 Hero 概览、提问胶囊）；
  /// `false`：始终实时 BackdropFilter（悬浮在滚动内容之上的按钮/底栏）。
  final bool? preferAtmosphereCache;

  @override
  State<LiquidGlassSurface> createState() => _LiquidGlassSurfaceState();
}

class _LiquidGlassSurfaceState extends State<LiquidGlassSurface> {
  bool get _useScreenShader =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.iOS &&
      (widget.variant == LiquidGlassVariant.bar ||
          widget.variant == LiquidGlassVariant.lens) &&
      ui.ImageFilter.isShaderFilterSupported;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 4.0);
    final spec = _GlassOpticsSpec.of(widget.variant);
    final effectiveTint =
        widget.tint ?? (isDark ? spec.defaultTintDark : spec.defaultTintLight);
    final radiusObj = BorderRadius.circular(widget.borderRadius);

    final effectiveShadows = widget.shadows ??
        (isDark
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.36),
                  blurRadius:
                      widget.variant == LiquidGlassVariant.bar ? 28 : 22,
                  offset: const Offset(0, 10),
                ),
              ]
            : [
                BoxShadow(
                  color: const Color(0xFF0E1B30).withValues(
                    alpha: widget.variant == LiquidGlassVariant.lens
                        ? 0.14
                        : (widget.variant == LiquidGlassVariant.bar
                            ? 0.11
                            : 0.075),
                  ),
                  blurRadius:
                      widget.variant == LiquidGlassVariant.bar ? 30 : 24,
                  spreadRadius: -2,
                  offset: Offset(
                    0,
                    widget.variant == LiquidGlassVariant.lens ? 8 : 10,
                  ),
                ),
                BoxShadow(
                  color: const Color(0xFF0E1B30).withValues(alpha: 0.04),
                  blurRadius: 4,
                  offset: const Offset(0, 1),
                ),
              ]);

    Widget inner = widget.padding != null
        ? Padding(padding: widget.padding!, child: widget.child)
        : widget.child;

    if (widget.width != null || widget.height != null) {
      inner =
          SizedBox(width: widget.width, height: widget.height, child: inner);
    }

    // 透明着色叠在实时背景上。透镜只作用于背景，文字和触控区域不缩放。
    final preferCache = widget.preferAtmosphereCache ??
        (widget.variant == LiquidGlassVariant.regular);
    final atmosphereScope =
        preferCache ? NativeAtmosphereScope.maybeOf(context) : null;
    final atmosphereImage = atmosphereScope?.assets.image(
      logical: atmosphereScope.logicalSize,
      dpr: atmosphereScope.dpr,
      sigma: spec.blur,
    );
    final local = ClipRRect(
      borderRadius: radiusObj,
      clipBehavior: widget.clipBehavior == Clip.none
          ? Clip.antiAlias
          : widget.clipBehavior,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: atmosphereImage != null && !_useScreenShader
                ? LiquidGlassCachedLens._(
                    image: atmosphereImage,
                    viewport: atmosphereScope!.logicalSize,
                    hostKey: atmosphereScope.hostKey,
                    spec: spec,
                    scale: widget.refractionScale,
                    pointer: widget.pointerNorm,
                    pressure: widget.pressStrength,
                    zoomBackdrop: widget.variant != LiquidGlassVariant.regular,
                  )
                : _LocalGlassLens(
                    spec: spec,
                    scale: widget.refractionScale,
                    pointer: widget.pointerNorm,
                    pressure: widget.pressStrength,
                    zoomBackdrop: widget.variant != LiquidGlassVariant.regular,
                  ),
          ),
          CustomPaint(
            foregroundPainter: widget.pressStrength > 0.001
                ? _LiquidGlassFallbackPainter(
                    borderRadius: widget.borderRadius,
                    isDark: isDark,
                    alongRim: spec.rimMode > 0.5,
                    rimShine: isDark ? spec.rimShineDark : spec.rimShineLight,
                    pointerNorm: widget.pointerNorm,
                    pressStrength: widget.pressStrength,
                  )
                : _CachedGlassRimPainter(
                    borderRadius: widget.borderRadius,
                    isDark: isDark,
                    alongRim: spec.rimMode > 0.5,
                    rimShine: isDark ? spec.rimShineDark : spec.rimShineLight,
                    dpr: dpr,
                  ),
            child: ColoredBox(color: effectiveTint, child: inner),
          ),
        ],
      ),
    );
    if (_useScreenShader) LiquidGlassShader.ensureLoaded();
    return Container(
      margin: widget.margin,
      decoration:
          BoxDecoration(borderRadius: radiusObj, boxShadow: effectiveShadows),
      child: !_useScreenShader
          ? local
          : ValueListenableBuilder<int>(
              valueListenable: LiquidGlassShader.readyNotifier,
              child: local,
              builder: (_, __, fallback) {
                if (!LiquidGlassShader.isHardwareActive) return fallback!;
                return ClipRRect(
                  borderRadius: radiusObj,
                  clipBehavior: widget.clipBehavior,
                  child: _ShaderBackdropWidget(
                    program: LiquidGlassShader.program!,
                    spec: spec,
                    borderRadius: widget.borderRadius,
                    dpr: dpr,
                    isDark: isDark,
                    tint: effectiveTint,
                    refractionScale: widget.refractionScale,
                    pointerNorm: widget.pointerNorm,
                    pressStrength: widget.pressStrength,
                    child: inner,
                  ),
                );
              },
            ),
    );
  }
}

/// 坐标原点固定在卡片自己的合成层，列表回收、滚动和部分裁切时
/// 都不需要从全屏坐标反推纹理位置。按压时焦点向手指移动。
class _LocalGlassLens extends StatelessWidget {
  const _LocalGlassLens({
    required this.spec,
    required this.scale,
    required this.pointer,
    required this.pressure,
    required this.zoomBackdrop,
  });

  final _GlassOpticsSpec spec;
  final double scale;
  final Offset pointer;
  final double pressure;
  final bool zoomBackdrop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, bounds) {
      final size = bounds.biggest;
      if (size.isEmpty) return const SizedBox.shrink();
      final blur = ui.ImageFilter.blur(
        sigmaX: spec.blur,
        sigmaY: spec.blur,
        tileMode: ui.TileMode.clamp,
      );
      ui.ImageFilter filter = blur;
      if (zoomBackdrop) {
        final touch = pressure.clamp(0.0, 1.0);
        final zoom = 1 + (spec.zoom - 1) * scale.clamp(0.0, 1.5) * (1 + touch);
        final focus = Offset(
          size.width * (0.5 + (pointer.dx - 0.5) * touch),
          size.height * (0.5 + (pointer.dy - 0.5) * touch),
        );
        final lens = Matrix4.identity()
          ..translate((1 - zoom) * focus.dx, (1 - zoom) * focus.dy)
          ..scale(zoom);
        filter = ui.ImageFilter.compose(
          inner: blur,
          outer: ui.ImageFilter.matrix(lens.storage,
              filterQuality: FilterQuality.low),
        );
      }
      return RepaintBoundary(
        child: BackdropFilter.grouped(
          filter: filter,
          child: const SizedBox.expand(),
        ),
      );
    });
  }
}

/// 采样预模糊氛围底图的透镜：与 [_LocalGlassLens] 相同的居中缩放/按压焦点光学，
/// 采样预模糊氛围底图的玻璃透镜：与实时透镜相同的光学缩放，
/// 但不再触发 BackdropFilter 的每帧背景快照与高斯模糊。
/// 类型公开仅供测试断言玻璃透镜仍在渲染；构造参数保持库私有。
class LiquidGlassCachedLens extends StatelessWidget {
  const LiquidGlassCachedLens._({
    required ui.Image image,
    required Size viewport,
    required GlobalKey hostKey,
    required _GlassOpticsSpec spec,
    required double scale,
    required Offset pointer,
    required double pressure,
    required bool zoomBackdrop,
  })  : _image = image,
        _viewport = viewport,
        _hostKey = hostKey,
        _spec = spec,
        _scale = scale,
        _pointer = pointer,
        _pressure = pressure,
        _zoomBackdrop = zoomBackdrop;

  final ui.Image _image;
  final Size _viewport;
  final GlobalKey _hostKey;
  final _GlassOpticsSpec _spec;
  final double _scale;
  final Offset _pointer;
  final double _pressure;
  final bool _zoomBackdrop;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (_, bounds) {
      final size = bounds.biggest;
      if (size.isEmpty) return const SizedBox.shrink();
      var zoom = 1.0;
      var focus = size.center(Offset.zero);
      if (_zoomBackdrop) {
        final touch = _pressure.clamp(0.0, 1.0);
        zoom = 1 + (_spec.zoom - 1) * _scale.clamp(0.0, 1.5) * (1 + touch);
        focus = Offset(
          size.width * (0.5 + (_pointer.dx - 0.5) * touch),
          size.height * (0.5 + (_pointer.dy - 0.5) * touch),
        );
      }
      return _AtmosphereLensRender(
        image: _image,
        viewport: _viewport,
        hostKey: _hostKey,
        zoom: zoom,
        focus: focus,
      );
    });
  }
}

class _AtmosphereLensRender extends LeafRenderObjectWidget {
  const _AtmosphereLensRender({
    required this.image,
    required this.viewport,
    required this.hostKey,
    required this.zoom,
    required this.focus,
  });

  final ui.Image image;
  final Size viewport;
  final GlobalKey hostKey;
  final double zoom;
  final Offset focus;

  @override
  _RenderAtmosphereLens createRenderObject(BuildContext context) =>
      _RenderAtmosphereLens(
        image: image,
        viewport: viewport,
        hostKey: hostKey,
        zoom: zoom,
        focus: focus,
      );

  @override
  void updateRenderObject(
      BuildContext context, covariant _RenderAtmosphereLens renderObject) {
    renderObject
      ..image = image
      ..viewport = viewport
      ..hostKey = hostKey
      ..zoom = zoom
      ..focus = focus;
  }
}

class _RenderAtmosphereLens extends RenderBox {
  _RenderAtmosphereLens({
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
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_viewport.isEmpty || _image.width == 0 || _image.height == 0) return;
    final host = _hostKey.currentContext?.findRenderObject();
    if (host is! RenderBox || !host.attached) return;
    final canvas = context.canvas;
    // 卡片局部 (0,0) 在底图宿主（整页）坐标系里的位置；与所在图层无关。
    final delta = MatrixUtils.transformPoint(getTransformTo(host), Offset.zero);
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    if (_zoom != 1.0) {
      canvas.translate(_focus.dx, _focus.dy);
      canvas.scale(_zoom);
      canvas.translate(-_focus.dx, -_focus.dy);
    }
    // 缓存图覆盖整个宿主；换算到宿主坐标后整张对齐。
    canvas.translate(-delta.dx, -delta.dy);
    // 只绘制卡片可见范围对应的源区域，避免每张卡都光栅化整屏大小的纹理四边形。
    Rect fRoi;
    if (_zoom == 1.0) {
      fRoi = Rect.fromLTWH(delta.dx, delta.dy, size.width, size.height);
    } else {
      fRoi = Rect.fromLTRB(
        delta.dx + _focus.dx + (0 - _focus.dx) / _zoom,
        delta.dy + _focus.dy + (0 - _focus.dy) / _zoom,
        delta.dx + _focus.dx + (size.width - _focus.dx) / _zoom,
        delta.dy + _focus.dy + (size.height - _focus.dy) / _zoom,
      );
    }
    fRoi = fRoi.inflate(1.0).intersect(Offset.zero & _viewport);
    if (fRoi.isEmpty) {
      canvas.restore();
      return;
    }
    // 预模糊底图是全物理分辨率：换到图像像素单位后按 1:1 最近邻贴回。
    // 与实时 BackdropFilter 同分辨率的全像素模糊结果，观感一致且命中快速路径。
    final inv = _viewport.width / _image.width;
    final k = _image.width / _viewport.width;
    final srcRoi = Rect.fromLTRB(
      fRoi.left * k,
      fRoi.top * k,
      fRoi.right * k,
      fRoi.bottom * k,
    );
    canvas.save();
    canvas.scale(inv, inv);
    canvas.drawImageRect(
      _image,
      srcRoi,
      srcRoi,
      Paint()
        ..filterQuality = FilterQuality.none
        ..isAntiAlias = false,
    );
    canvas.restore();
    canvas.restore();
  }
}

class _ShaderBackdropWidget extends SingleChildRenderObjectWidget {
  const _ShaderBackdropWidget({
    required this.program,
    required this.spec,
    required this.borderRadius,
    required this.dpr,
    required this.isDark,
    required this.tint,
    required this.refractionScale,
    required this.pointerNorm,
    required this.pressStrength,
    super.child,
  });

  final ui.FragmentProgram program;
  final _GlassOpticsSpec spec;
  final double borderRadius;
  final double dpr;
  final bool isDark;
  final Color tint;
  final double refractionScale;
  final Offset pointerNorm;
  final double pressStrength;

  @override
  _RenderShaderBackdrop createRenderObject(BuildContext context) {
    return _RenderShaderBackdrop(
      program: program,
      spec: spec,
      borderRadius: borderRadius,
      dpr: dpr,
      isDark: isDark,
      tint: tint,
      refractionScale: refractionScale,
      pointerNorm: pointerNorm,
      pressStrength: pressStrength,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderShaderBackdrop renderObject,
  ) {
    renderObject
      ..program = program
      ..spec = spec
      ..borderRadius = borderRadius
      ..dpr = dpr
      ..isDark = isDark
      ..tint = tint
      ..refractionScale = refractionScale
      ..pointerNorm = pointerNorm
      ..pressStrength = pressStrength;
  }
}

class _RenderShaderBackdrop extends RenderProxyBox {
  _RenderShaderBackdrop({
    required ui.FragmentProgram program,
    required _GlassOpticsSpec spec,
    required double borderRadius,
    required double dpr,
    required bool isDark,
    required Color tint,
    required double refractionScale,
    required Offset pointerNorm,
    required double pressStrength,
  })  : _program = program,
        _spec = spec,
        _borderRadius = borderRadius,
        _dpr = dpr,
        _isDark = isDark,
        _tint = tint,
        _refractionScale = refractionScale,
        _pointerNorm = pointerNorm,
        _pressStrength = pressStrength;

  ui.FragmentShader? _shader;

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  ui.FragmentProgram _program;
  set program(ui.FragmentProgram v) {
    if (_program == v) return;
    _shader?.dispose();
    _shader = null;
    _program = v;
    markNeedsPaint();
  }

  _GlassOpticsSpec _spec;
  set spec(_GlassOpticsSpec v) {
    if (_spec == v) return;
    _spec = v;
    markNeedsPaint();
  }

  double _borderRadius;
  set borderRadius(double v) {
    if (_borderRadius == v) return;
    _borderRadius = v;
    markNeedsPaint();
  }

  double _dpr;
  set dpr(double v) {
    if (_dpr == v) return;
    _dpr = v;
    markNeedsPaint();
  }

  bool _isDark;
  set isDark(bool v) {
    if (_isDark == v) return;
    _isDark = v;
    markNeedsPaint();
  }

  Color _tint;
  set tint(Color v) {
    if (_tint == v) return;
    _tint = v;
    markNeedsPaint();
  }

  double _refractionScale;
  set refractionScale(double v) {
    if (_refractionScale == v) return;
    _refractionScale = v;
    markNeedsPaint();
  }

  Offset _pointerNorm;
  set pointerNorm(Offset v) {
    if (_pointerNorm == v) return;
    _pointerNorm = v;
    markNeedsPaint();
  }

  double _pressStrength;
  set pressStrength(double v) {
    if (_pressStrength == v) return;
    _pressStrength = v;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) {
      super.paint(context, offset);
      return;
    }

    final Matrix4 transform = getTransformTo(null);
    final Rect globalRect = MatrixUtils.transformRect(
      transform,
      Offset.zero & size,
    );

    final shader = _shader ??= _program.fragmentShader();
    final scale = _refractionScale.clamp(0.0, 1.5);
    final rimShine = (_isDark ? _spec.rimShineDark : _spec.rimShineLight) *
        (0.35 + 0.65 * scale.clamp(0.0, 1.0));

    shader
      ..setFloat(0, 1.0) // u_size.x (auto-bound by Impeller)
      ..setFloat(1, 1.0) // u_size.y (auto-bound by Impeller)
      ..setFloat(2, globalRect.left * _dpr) // u_rect.x
      ..setFloat(3, globalRect.top * _dpr) // u_rect.y
      ..setFloat(4, math.max(globalRect.width * _dpr, 1.0)) // u_rect.z
      ..setFloat(5, math.max(globalRect.height * _dpr, 1.0)) // u_rect.w
      ..setFloat(6, _borderRadius * _dpr) // u_radius
      ..setFloat(7, _spec.depth * _dpr) // u_depth
      ..setFloat(8, _spec.bend * _dpr * scale) // u_bend
      ..setFloat(9, _spec.split * scale) // u_split
      ..setFloat(10, 1.0 + (_spec.zoom - 1.0) * scale) // u_zoom
      ..setFloat(11, _spec.blur * _dpr) // u_blur
      ..setFloat(12, _spec.saturation) // u_saturation
      ..setFloat(13, _spec.gain) // u_gain
      ..setFloat(14, _tint.r) // u_tint.r
      ..setFloat(15, _tint.g) // u_tint.g
      ..setFloat(16, _tint.b) // u_tint.b
      ..setFloat(17, _tint.a) // u_tint.a
      ..setFloat(18, rimShine) // u_rim_shine
      ..setFloat(19, _spec.rimMode) // u_rim_mode
      ..setFloat(20, _dpr) // u_dpr
      ..setFloat(21, _isDark ? 1.0 : 0.0) // u_is_dark
      ..setFloat(22, _pointerNorm.dx.clamp(0.0, 1.0)) // u_pointer.x
      ..setFloat(23, _pointerNorm.dy.clamp(0.0, 1.0)) // u_pointer.y
      ..setFloat(24, _pressStrength.clamp(0.0, 1.0)); // u_pointer.z

    final filter = ui.ImageFilter.shader(shader);
    if (layer == null) {
      layer = BackdropFilterLayer(filter: filter);
    } else {
      layer!.filter = filter;
    }
    context.pushLayer(layer!, super.paint, offset);
  }
}

/// Glisse `usePress` 弹簧按压与指尖高光交互壳。
class LiquidGlassInteractive extends StatefulWidget {
  const LiquidGlassInteractive({
    super.key,
    required this.builder,
    this.onTap,
    this.growPx = 8.0,
    this.enableStretch = true,
  });

  final Widget Function(
    BuildContext context,
    Offset pointerNorm,
    double pressStrength,
  ) builder;
  final VoidCallback? onTap;
  final double growPx;
  final bool enableStretch;

  @override
  State<LiquidGlassInteractive> createState() => _LiquidGlassInteractiveState();
}

class _LiquidGlassInteractiveState extends State<LiquidGlassInteractive>
    with TickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  late final AnimationController _glowCtrl;
  Offset _pointerNorm = const Offset(0.5, 0.5);
  Offset _dragDelta = Offset.zero;
  Offset? _downLocal;
  Size _boxSize = const Size(48, 48);

  static const _pressSpring = SpringDescription(
    mass: 1.0,
    stiffness: 515.0,
    damping: 27.3,
  );

  static const _releaseSpring = SpringDescription(
    mass: 1.0,
    stiffness: 250.0,
    damping: 13.5,
  );

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
      value: 0.0,
    );
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    _glowCtrl.dispose();
    super.dispose();
  }

  void _springTo(double target, SpringDescription spring) {
    final sim = SpringSimulation(
      spring,
      _scaleCtrl.value,
      target,
      _scaleCtrl.velocity,
    );
    _scaleCtrl.animateWith(sim);
  }

  void _updatePointer(Offset local) {
    final ro = context.findRenderObject();
    if (ro is RenderBox && ro.hasSize) {
      _boxSize = ro.size;
    }
    final w = math.max(_boxSize.width, 1.0);
    final h = math.max(_boxSize.height, 1.0);
    setState(() {
      _pointerNorm = Offset(
        (local.dx / w).clamp(0.0, 1.0),
        (local.dy / h).clamp(0.0, 1.0),
      );
      if (widget.enableStretch && _downLocal != null) {
        final raw = local - _downLocal!;
        final dist = raw.distance;
        if (dist > 0.1) {
          final rubber = 1.0 - 1.0 / (1.0 + dist / (h * 3.5));
          _dragDelta = Offset(
            (raw.dx / dist) * 5.0 * rubber,
            (raw.dy / dist) * 5.0 * rubber,
          );
        }
      }
    });
  }

  void _handleDown(PointerDownEvent e) {
    _downLocal = e.localPosition;
    _updatePointer(e.localPosition);
    _springTo(1.0, _pressSpring);
    _glowCtrl.value = 1.0;
  }

  void _handleMove(PointerMoveEvent e) {
    if (_downLocal == null) return;
    _updatePointer(e.localPosition);
  }

  void _handleRelease() {
    _downLocal = null;
    if (_dragDelta != Offset.zero) {
      setState(() => _dragDelta = Offset.zero);
    }
    _springTo(0.0, _releaseSpring);
    _glowCtrl.reverse();
  }

  @override
  Widget build(BuildContext context) {
    final motion =
        MediaQuery.disableAnimationsOf(context) ? 0.0 : UiPrefs.motion;
    Widget content = Listener(
      onPointerDown: motion == 0 ? null : _handleDown,
      onPointerMove: motion == 0 ? null : _handleMove,
      onPointerUp: motion == 0 ? null : (_) => _handleRelease(),
      onPointerCancel: motion == 0 ? null : (_) => _handleRelease(),
      child: AnimatedBuilder(
        animation: Listenable.merge([_scaleCtrl, _glowCtrl]),
        builder: (context, _) {
          final longest =
              math.max(_boxSize.width, _boxSize.height).clamp(32.0, 600.0);
          final growFactor = (widget.growPx / longest).clamp(0.015, 0.18);
          final s =
              (1.0 + _scaleCtrl.value * growFactor * motion).clamp(0.92, 1.24);
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..translate(_dragDelta.dx * motion, _dragDelta.dy * motion)
              ..scale(s, s),
            child:
                widget.builder(context, _pointerNorm, _glowCtrl.value * motion),
          );
        },
      ),
    );

    if (widget.onTap != null) {
      content = GestureDetector(
        onTap: widget.onTap,
        behavior: HitTestBehavior.opaque,
        child: content,
      );
    }
    return content;
  }
}

/// 轻量光学高光罩层（用于课表网格等高频重复小块，零 BackdropFilter 离屏开销）。
class LiquidGlassOpticalSheen extends StatelessWidget {
  const LiquidGlassOpticalSheen({
    super.key,
    required this.child,
    required this.borderRadius,
    required this.tint,
    this.isDark = false,
    this.shadows,
  });

  final Widget child;
  final double borderRadius;
  final Color tint;
  final bool isDark;
  final List<BoxShadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: shadows,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: CustomPaint(
          foregroundPainter: _LiquidGlassFallbackPainter(
            borderRadius: borderRadius,
            isDark: isDark,
            alongRim: false,
            rimShine: isDark ? 0.34 : 0.68,
            pointerNorm: const Offset(0.5, 0.5),
            pressStrength: 0.0,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: isDark ? 0.14 : 0.42),
                    tint,
                  ),
                  tint,
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: isDark ? 0.06 : 0.18),
                    tint,
                  ),
                ],
                stops: const [0.0, 0.52, 1.0],
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _LiquidGlassFallbackPainter extends CustomPainter {
  const _LiquidGlassFallbackPainter({
    required this.borderRadius,
    required this.isDark,
    required this.alongRim,
    required this.rimShine,
    required this.pointerNorm,
    required this.pressStrength,
  });

  final double borderRadius;
  final bool isDark;
  final bool alongRim;
  final double rimShine;
  final Offset pointerNorm;
  final double pressStrength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final r = borderRadius.clamp(0.0, math.min(size.width, size.height) / 2);
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(r));

    final sheenPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: isDark ? 0.09 : 0.22),
          Colors.white.withValues(alpha: 0.0),
        ],
        stops: const [0.0, 0.45],
      ).createShader(rect);
    canvas.drawRRect(rrect, sheenPaint);

    final contourPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : const Color(0xFF0E1B30).withValues(alpha: 0.085);
    canvas.drawRRect(rrect.deflate(0.38), contourPaint);

    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..shader = LinearGradient(
        begin: alongRim ? Alignment.topCenter : Alignment.topLeft,
        end: alongRim ? Alignment.bottomCenter : Alignment.bottomRight,
        colors: alongRim
            ? [
                Colors.white.withValues(alpha: rimShine),
                Colors.white.withValues(alpha: rimShine * 0.14),
                Colors.white.withValues(alpha: rimShine * 0.68),
              ]
            : [
                Colors.white.withValues(alpha: rimShine),
                Colors.white.withValues(alpha: rimShine * 0.14),
                Colors.white.withValues(alpha: rimShine * 0.10),
                Colors.white.withValues(alpha: rimShine * 0.64),
              ],
        stops: alongRim ? const [0.0, 0.5, 1.0] : const [0.0, 0.36, 0.66, 1.0],
      ).createShader(rect);
    // 向内渐隐的弧面反光，轮廓在明暗两套背景上都能看清。
    for (final width in [8.0, 4.0]) {
      canvas.drawRRect(
          rrect.deflate(width / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = Colors.white
                .withValues(alpha: rimShine * (width == 8 ? 0.055 : 0.095)));
    }
    canvas.drawRRect(rrect.deflate(0.7), rimPaint);

    if (pressStrength > 0.001) {
      final center = Offset(
        pointerNorm.dx * size.width,
        pointerNorm.dy * size.height,
      );
      final spotR = math.max(math.min(size.width, size.height) * 1.1, 72.0);
      final spotPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white
                .withValues(alpha: (isDark ? 0.20 : 0.28) * pressStrength),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: spotR));
      canvas.save();
      canvas.clipRRect(rrect);
      canvas.drawCircle(center, spotR, spotPaint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassFallbackPainter old) =>
      old.borderRadius != borderRadius ||
      old.isDark != isDark ||
      old.alongRim != alongRim ||
      old.rimShine != rimShine ||
      old.pointerNorm != pointerNorm ||
      old.pressStrength != pressStrength;
}

/// 静息态玻璃描边/高光环的缓存图像画师：
/// 5 层圆角矩形渐变/描边改为 1 次纹理贴回；按压态仍走实时画师以保留径向高光。
class _CachedGlassRimPainter extends CustomPainter {
  _CachedGlassRimPainter({
    required this.borderRadius,
    required this.isDark,
    required this.alongRim,
    required this.rimShine,
    required this.dpr,
  });

  final double borderRadius;
  final bool isDark;
  final bool alongRim;
  final double rimShine;
  final double dpr;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final image = _GlassRimAssets.instance.image(
      size: size,
      dpr: dpr,
      borderRadius: borderRadius,
      isDark: isDark,
      alongRim: alongRim,
      rimShine: rimShine,
    );
    if (image != null) {
      // 在 1/dpr 的局部坐标里按图像自身像素尺寸贴回（等价物理 1:1）。
      // 实测只有 drawImageRect(src=整图, dst=图像尺寸) 走 Impeller 快速路径；
      // canvas.drawImage 或把 dst 直接写成语义尺寸会慢约 5 倍（~6.5ms/帧）。
      canvas.save();
      canvas.scale(1 / dpr);
      final w = image.width.toDouble();
      final h = image.height.toDouble();
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, w, h),
        Rect.fromLTWH(0, 0, w, h),
        Paint()
          ..filterQuality = FilterQuality.none
          ..isAntiAlias = false,
      );
      canvas.restore();
      return;
    }
    _LiquidGlassFallbackPainter(
      borderRadius: borderRadius,
      isDark: isDark,
      alongRim: alongRim,
      rimShine: rimShine,
      pointerNorm: const Offset(0.5, 0.5),
      pressStrength: 0,
    ).paint(canvas, size);
  }

  @override
  bool shouldRepaint(covariant _CachedGlassRimPainter old) =>
      old.borderRadius != borderRadius ||
      old.isDark != isDark ||
      old.alongRim != alongRim ||
      old.rimShine != rimShine ||
      old.dpr != dpr;
}

/// 按 (逻辑尺寸, dpr, 圆角, 明暗, 描边样式, 高光强度) 缓存描边覆盖图。
/// 离屏按物理像素 1:1 渲染，避免卡片区域每帧重复计算多层渐变着色。
class _GlassRimAssets {
  _GlassRimAssets._();

  static final _GlassRimAssets instance = _GlassRimAssets._();

  final Map<String, ui.Image> _images = {};
  static const int _maxImages = 14;

  ui.Image? image({
    required Size size,
    required double dpr,
    required double borderRadius,
    required bool isDark,
    required bool alongRim,
    required double rimShine,
  }) {
    if (!size.width.isFinite || !size.height.isFinite || size.isEmpty) {
      return null;
    }
    if (dpr <= 0) return null;
    final key = '${size.width.toStringAsFixed(2)}x${size.height.toStringAsFixed(2)}'
        '@${dpr.toStringAsFixed(2)}|r${borderRadius.toStringAsFixed(2)}'
        '|$isDark|$alongRim|${rimShine.toStringAsFixed(4)}';
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      return cached;
    }
    final image = _render(
      size,
      dpr,
      borderRadius,
      isDark,
      alongRim,
      rimShine,
    );
    if (image == null) return null;
    _images[key] = image;
    while (_images.length > _maxImages) {
      _images.remove(_images.keys.first)?.dispose();
    }
    return image;
  }

  /// 同步生成，首帧即稳定：避免异步就绪后再重绘导致描边跳动。
  ui.Image? _render(
    Size size,
    double dpr,
    double borderRadius,
    bool isDark,
    bool alongRim,
    double rimShine,
  ) {
    final pw = math.max(1, (size.width * dpr).round());
    final ph = math.max(1, (size.height * dpr).round());
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.scale(pw / size.width, ph / size.height);
    _LiquidGlassFallbackPainter(
      borderRadius: borderRadius,
      isDark: isDark,
      alongRim: alongRim,
      rimShine: rimShine,
      pointerNorm: const Offset(0.5, 0.5),
      pressStrength: 0,
    ).paint(canvas, size);
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(pw, ph);
    } catch (_) {
      // 离屏不可用时保持实时描边回退。
      return null;
    } finally {
      picture.dispose();
    }
  }
}
