import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../services/app_locale.dart';
import '../services/haptics.dart';
import '../services/nav_prefs.dart';
import '../services/ui_prefs.dart';
import '../theme/app_theme.dart';
import 'liquid_glass.dart';

/// iOS 26 / 0kzh/glisse 风格悬浮液态玻璃底部导航栏。
///
/// 复刻 `0kzh/glisse` `.lg-tab-bar` + `segments.tsx` 交互物理与光学层级：
///   - 底层悬浮磨砂折射玻璃胶囊（`LiquidGlassVariant.bar`，上下边缘镜面打光）
///   - 静止态：当前选中项落在柔和半透托底胶囊中，图标与标签亮起液态蓝高光
///   - 按住 / 横向拖动：选中胶囊通过弹簧抬升膨胀（略微溢出栏身上下边），
///     变为清透高折射光学透镜（`LiquidGlassVariant.lens`），实时放大并折射下方
///     图标与滚动背景，滑到目标 Tab 后弹性回落吸附
class LiquidGlassTabBar extends StatefulWidget {
  const LiquidGlassTabBar({
    super.key,
    required this.visible,
    required this.current,
    required this.onSelect,
  });

  final List<NavPage> visible;
  final NavPage current;
  final ValueChanged<NavPage> onSelect;

  @override
  State<LiquidGlassTabBar> createState() => _LiquidGlassTabBarState();
}

class _LiquidGlassTabBarState extends State<LiquidGlassTabBar>
    with TickerProviderStateMixin {
  late final AnimationController _posCtrl;
  late final AnimationController _liftCtrl;

  bool _dragging = false;
  int? _activePointer;
  double _pointerNormX = 0.5;
  int _lastHapticIndex = -1;

  static const _restPosSpring = SpringDescription(
    mass: 1.0,
    stiffness: 676.0,
    damping: 44.0,
  );

  static const _dragPosSpring = SpringDescription(
    mass: 1.0,
    stiffness: 2000.0,
    damping: 86.0,
  );

  static const _liftSpring = SpringDescription(
    mass: 1.0,
    stiffness: 520.0,
    damping: 32.0,
  );

  static const _settleSpring = SpringDescription(
    mass: 1.0,
    stiffness: 380.0,
    damping: 26.0,
  );

  int get _currentIndex {
    final idx = widget.visible.indexOf(widget.current);
    return idx < 0 ? 0 : idx;
  }

  @override
  void initState() {
    super.initState();
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: _currentIndex.toDouble(),
    );
    _liftCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _lastHapticIndex = _currentIndex;
  }

  @override
  void didUpdateWidget(covariant LiquidGlassTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _currentIndex.toDouble();
    if (!_dragging && (_posCtrl.value - target).abs() > 0.001) {
      _springPos(target, _restPosSpring);
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    _liftCtrl.dispose();
    super.dispose();
  }

  void _springPos(double target, SpringDescription spring) {
    if (UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context)) {
      _posCtrl.value = target;
      return;
    }
    final sim = SpringSimulation(
      spring,
      _posCtrl.value,
      target,
      _posCtrl.velocity,
    );
    _posCtrl.animateWith(sim);
  }

  void _springLift(double target, SpringDescription spring) {
    if (UiPrefs.motionOff || MediaQuery.disableAnimationsOf(context)) {
      _liftCtrl.value = 0;
      return;
    }
    final sim = SpringSimulation(
      spring,
      _liftCtrl.value,
      target,
      _liftCtrl.velocity,
    );
    _liftCtrl.animateWith(sim);
  }

  void _handlePointerAt(double localX, double barWidth,
      {required bool isMove}) {
    final count = widget.visible.length;
    if (count <= 0 || barWidth <= 0) return;
    const inset = 3.5;
    final innerW = math.max(barWidth - inset * 2, 1.0);
    final slotW = innerW / count;
    final rel =
        ((localX - inset) / slotW - 0.5).clamp(0.0, (count - 1).toDouble());
    final targetIndex = ((localX - inset) / slotW).floor().clamp(0, count - 1);

    _pointerNormX = (localX / barWidth).clamp(0.0, 1.0);

    if (isMove) {
      _springPos(rel, _dragPosSpring);
      if (targetIndex != _lastHapticIndex) {
        _lastHapticIndex = targetIndex;
        Haptics.tap();
        widget.onSelect(widget.visible[targetIndex]);
      }
    } else {
      _lastHapticIndex = targetIndex;
      _springPos(targetIndex.toDouble(), _restPosSpring);
      widget.onSelect(widget.visible[targetIndex]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    final count = widget.visible.length;
    final activeIdx = _currentIndex;

    const double barHeight = 48.0;
    const double inset = 3.5;
    const double growX = 10.0;
    const double growY = 7.0;
    final effectiveBottom = bottomInset > 32.0
        ? bottomInset
        : math.max(0.0, bottomInset - 8.0);

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, effectiveBottom + 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final barWidth = constraints.maxWidth;
          final innerW = math.max(barWidth - inset * 2, 1.0);
          final slotW = innerW / math.max(count, 1);

          return Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) {
              if (_activePointer != null) return;
              _activePointer = e.pointer;
              setState(() => _dragging = true);
              _springLift(1.0, _liftSpring);
              _handlePointerAt(e.localPosition.dx, barWidth, isMove: false);
            },
            onPointerMove: (e) {
              if (_activePointer != e.pointer) return;
              _handlePointerAt(e.localPosition.dx, barWidth, isMove: true);
            },
            onPointerUp: (e) {
              if (e.pointer != _activePointer) return;
              _activePointer = null;
              setState(() => _dragging = false);
              _springLift(0.0, _settleSpring);
              _springPos(_currentIndex.toDouble(), _restPosSpring);
            },
            onPointerCancel: (e) {
              if (e.pointer != _activePointer) return;
              _activePointer = null;
              setState(() => _dragging = false);
              _springLift(0.0, _settleSpring);
              _springPos(_currentIndex.toDouble(), _restPosSpring);
            },
            child: AnimatedBuilder(
              animation: Listenable.merge([_posCtrl, _liftCtrl]),
              builder: (context, _) {
                final pos = _posCtrl.value
                    .clamp(0.0, math.max(count - 1, 0).toDouble());
                final lift = _liftCtrl.value.clamp(0.0, 1.15) * UiPrefs.motion;
                final clampedLift = lift.clamp(0.0, 1.0);
                final restAlpha = (1.0 - clampedLift * 1.4).clamp(0.0, 1.0);

                final lensW = slotW + growX * clampedLift;
                final lensH = (barHeight - inset * 2) + growY * clampedLift;
                final slotCenterX = inset + (pos + 0.5) * slotW;
                final lensLeft = (slotCenterX - lensW / 2)
                    .clamp(-4.0, math.max(barWidth - lensW + 4.0, -4.0))
                    .toDouble();
                final lensTop = (barHeight - lensH) / 2;

                final restPillColor = t.isDark
                    ? Colors.white.withValues(alpha: 0.145 * restAlpha)
                    : Colors.black.withValues(alpha: 0.085 * restAlpha);

                return SizedBox(
                  height: barHeight,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // 1. 底层悬浮液态玻璃胶囊（折射下方滚动内容）
                      Positioned.fill(
                        child: LiquidGlassSurface(
                          variant: LiquidGlassVariant.bar,
                          borderRadius: 999,
                          pointerNorm: Offset(_pointerNormX, 0.5),
                          pressStrength: clampedLift * 0.55,
                          child: const SizedBox.expand(),
                        ),
                      ),

                      // 2. 静止态柔和选中托底（抬升时淡出，把舞台让给上层清透透镜）
                      if (restAlpha > 0.01)
                        Positioned(
                          left: inset + pos * slotW,
                          top: inset,
                          width: slotW,
                          height: barHeight - inset * 2,
                          child: IgnorePointer(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: restPillColor,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        ),

                      // 3. 图标与标题行
                      Positioned.fill(
                        child: Padding(
                          padding:
                              const EdgeInsets.symmetric(horizontal: inset),
                          child: Row(
                            children: [
                              for (var i = 0; i < count; i++)
                                Expanded(
                                  child: Semantics(
                                    button: true,
                                    selected: i == activeIdx,
                                    onTap: () =>
                                        widget.onSelect(widget.visible[i]),
                                    child: _GlassTabItem(
                                      page: widget.visible[i],
                                      selected: i == activeIdx,
                                      proximity: (1.0 - (pos - i).abs())
                                          .clamp(0.0, 1.0),
                                      lift: clampedLift,
                                      tokens: t,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                      // 4. 抬升态清透光学折射透镜（在图标与背景上方放大折射，溢出栏身上下边）
                      if (clampedLift > 0.02)
                        Positioned(
                          left: lensLeft,
                          top: lensTop,
                          width: lensW,
                          height: lensH,
                          child: IgnorePointer(
                            child: Opacity(
                              opacity: (clampedLift * 1.35).clamp(0.0, 1.0),
                              child: LiquidGlassSurface(
                                variant: LiquidGlassVariant.lens,
                                borderRadius: 999,
                                refractionScale: clampedLift,
                                pointerNorm: const Offset(0.5, 0.35),
                                pressStrength: clampedLift * 0.45,
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _GlassTabItem extends StatelessWidget {
  const _GlassTabItem({
    required this.page,
    required this.selected,
    required this.proximity,
    required this.lift,
    required this.tokens,
  });

  final NavPage page;
  final bool selected;
  final double proximity;
  final double lift;
  final DesignTokens tokens;

  @override
  Widget build(BuildContext context) {
    final activeColor = tokens.accent;
    final inactiveColor = tokens.isDark
        ? Colors.white.withValues(alpha: 0.78)
        : const Color(0xD90B101A);
    final blended = Color.lerp(inactiveColor, activeColor, proximity)!;
    final iconScale = 1.0 + proximity * (0.06 + 0.08 * lift);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.scale(
            scale: iconScale,
            child: Icon(
              selected || proximity > 0.55 ? page.activeIcon : page.icon,
              size: 20,
              color: blended,
            ),
          ),
          const SizedBox(height: 1.5),
          Flexible(
              child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    S.t('nav_${page.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 9.5,
                      height: 1.1,
                      fontWeight:
                          proximity > 0.5 ? FontWeight.w600 : FontWeight.w500,
                      color: blended,
                    ),
                  ))),
        ],
      ),
    );
  }
}
