import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import '../models/tool_model.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import 'service_icon.dart';

/// 服务页的分类格子与轻盈紫的列表行共用同一份入口和收藏状态。
///
/// 为什么改格子：服务从 5 个涨到 12 个之后，整行卡片一屏只能放 6 个，
/// 「云打印扫描件」「锡院在线课表」这种新功能要滑很久才看得到。
/// 换成两列格子后一屏能放 4 行 8 个，配合分组标题，找东西是「看区块」
/// 而不是「逐行扫」—— 这也和网页端 fast-grid 的读法一致。
class ServiceEntry extends StatelessWidget {
  const ServiceEntry({
    super.key,
    required this.tool,
    required this.onTap,
    this.onLongPress,
    this.favorite = false,
    this.listMode = false,
    this.highlightTick = 0,
  });

  final ToolModel tool;
  final VoidCallback onTap;

  /// 长按：服务页用它切换收藏（收藏项固定在最上面）。
  final VoidCallback? onLongPress;

  /// 是否已收藏（显示实心星）。
  final bool favorite;
  final bool listMode;

  /// 新功能卡片被滑掉时 +1 —— 这个格子会亮一下，表示「它落在这儿了」。
  final int highlightTick;

  @override
  Widget build(BuildContext context) {
    final tint = context.textPrimary;
    final t = context.tokens;
    final color = serviceIconColor(context, tool.group, tint);
    final icon = ServiceIcon(
      icon: tool.icon,
      color: color,
      logoAsset: tool.logoAsset,
      size: !t.isAiry ? 22 : (listMode ? 19 : 17),
    );
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: listMode ? 58 : 54),
      child: Padding(
        padding: listMode
            ? const EdgeInsets.fromLTRB(16, 4, 4, 4)
            : t.isAiry
                ? const EdgeInsets.symmetric(horizontal: 11, vertical: 9)
                : const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(children: [
          if (t.isAiry)
            Container(
              width: listMode ? 34 : 30,
              height: listMode ? 34 : 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: t.isDark ? .17 : .095),
                borderRadius: BorderRadius.circular(AppTheme.radiusSm),
              ),
              child: icon,
            )
          else
            icon,
          SizedBox(width: t.isAiry && !listMode ? 8 : 10),
          Expanded(
              child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tool.name,
                  style: TextStyle(
                      fontSize:
                          listMode ? AppTheme.fontBody + 1 : AppTheme.fontBody,
                      fontWeight: t.isAiry ? FontWeight.w600 : FontWeight.w500,
                      color: tint)),
              if (tool.badgeText?.isNotEmpty ?? false)
                Text(tool.badgeText!,
                    style: TextStyle(
                        fontSize: AppTheme.fontCaption,
                        color: context.warningColor)),
            ],
          )),
          if (listMode)
            IconButton(
              key: ValueKey('favorite-${tool.id}'),
              onPressed: onLongPress,
              tooltip: S.tr(favorite ? '取消收藏' : '收藏'),
              icon: Icon(
                favorite ? Icons.star_rounded : Icons.star_border_rounded,
                size: 21,
                color: favorite ? context.warningColor : context.textTertiary,
              ),
            )
          else if (favorite)
            Icon(Icons.star_rounded, size: 14, color: context.warningColor),
        ]),
      ),
    );
    final body = t.isNativeGlass || t.isNativeChrome
        ? _NativeEntryInk(
            onTap: onTap,
            onLongPress: onLongPress,
            child: content,
          )
        : InkWell(
            onTap: onTap,
            onLongPress: onLongPress,
            child: content,
          );

    if (highlightTick <= 0) return body;
    // 新功能卡片被滑掉时亮一下：光晕从有到无，900ms 收干净。
    return TweenAnimationBuilder<double>(
      key: ValueKey<String>('service-pulse-$highlightTick'),
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) {
        final glow = (1 - v).clamp(0.0, 1.0);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTheme.radiusMd),
            boxShadow: [
              BoxShadow(
                color: tint.withValues(alpha: 0.40 * glow),
                blurRadius: 20 * glow,
                spreadRadius: 1.5 * glow,
              ),
            ],
          ),
          child: child,
        );
      },
      child: body,
    );
  }
}

/// 原生材质分组格子：与列表 [ServiceTile] 同一套原始指针判定。
///
/// InkWell 在拖动超过 slop 前已创建高亮/水波纹，整张分组玻璃卡会在每次
/// 触地后重复进入材料动画；原始指针能及时撤销未完成按压并保留 InkSparkle、
/// 高亮与长按收藏。墨水仍挂在 AppCard 的局部 Material 上，层级与原版一致。
class _NativeEntryInk extends StatefulWidget {
  const _NativeEntryInk({
    required this.onTap,
    required this.onLongPress,
    required this.child,
  });

  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  State<_NativeEntryInk> createState() => _NativeEntryInkState();
}

class _NativeEntryInkState extends State<_NativeEntryInk> {
  int? _pointer;
  Offset? _downPosition;
  bool _cancelled = false;
  bool _longFired = false;
  bool _pressed = false;
  Timer? _pressTimer;
  Timer? _longPressTimer;
  MaterialInkController? _ink;
  InteractiveInkFeature? _splash;
  InkHighlight? _highlight;
  final GlobalKey _inkKey = GlobalKey();
  final FocusNode _focusNode = FocusNode(debugLabel: 'ServiceEntry');

  @override
  void deactivate() {
    _pressTimer?.cancel();
    _pressTimer = null;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _disposeInk();
    super.deactivate();
  }

  @override
  void dispose() {
    _pressTimer?.cancel();
    _longPressTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  void _disposeInk() {
    _splash?.dispose();
    _splash = null;
    _highlight?.dispose();
    _highlight = null;
    _pressed = false;
  }

  void _beginFeedback() {
    if (_pressed) return;
    _disposeInk();
    _pressed = true;
    final ink = _ink;
    final box = _inkKey.currentContext?.findRenderObject();
    if (ink == null || box is! RenderBox || !box.hasSize) return;
    final theme = Theme.of(context);
    final direction = Directionality.of(context);
    final position = box.globalToLocal(_downPosition ?? Offset.zero);
    late final InkHighlight highlight;
    highlight = InkHighlight(
      controller: ink,
      referenceBox: box,
      color: theme.highlightColor,
      textDirection: direction,
      onRemoved: () {
        if (identical(_highlight, highlight)) _highlight = null;
      },
    );
    _highlight = highlight;
    late final InteractiveInkFeature feature;
    feature = theme.splashFactory.create(
      controller: ink,
      referenceBox: box,
      position: position,
      color: theme.splashColor,
      textDirection: direction,
      onRemoved: () {
        if (identical(_splash, feature)) _splash = null;
      },
    );
    _splash = feature;
  }

  void _endFeedback({required bool confirm}) {
    if (!confirm) {
      // 拖滑取消后不保留淡出动画：手势已归属滚动，格子不能再驱动任何 Ticker。
      _disposeInk();
      return;
    }
    _highlight?.deactivate();
    _splash?.confirm();
    _pressed = false;
  }

  bool _isActivePointer(int pointer) {
    if (!mounted || _pointer != pointer || _cancelled) return false;
    final down = _downPosition;
    return down != null;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (!mounted || _pointer != null) return;
    _pointer = event.pointer;
    _downPosition = event.position;
    _cancelled = false;
    _longFired = false;
    _pressTimer?.cancel();
    _longPressTimer?.cancel();
    _pressTimer = Timer(kPressTimeout, () {
      _pressTimer = null;
      if (_isActivePointer(event.pointer)) _beginFeedback();
    });
    if (widget.onLongPress != null) {
      _longPressTimer = Timer(kLongPressTimeout, () {
        _longPressTimer = null;
        if (!_isActivePointer(event.pointer)) return;
        _longFired = true;
        _beginFeedback();
        Feedback.forLongPress(context);
        widget.onLongPress?.call();
      });
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (!mounted || event.pointer != _pointer || _cancelled || _longFired) {
      return;
    }
    final down = _downPosition;
    if (down != null && (event.position - down).distance > kTouchSlop) {
      _cancelled = true;
      _pressTimer?.cancel();
      _pressTimer = null;
      _longPressTimer?.cancel();
      _longPressTimer = null;
      _endFeedback(confirm: false);
    }
  }

  void _onPointerUp(PointerUpEvent event) {
    if (!mounted || event.pointer != _pointer) return;
    final cancelled = _cancelled || _longFired;
    final longFired = _longFired;
    final size = context.size;
    _pressTimer?.cancel();
    _pressTimer = null;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _pointer = null;
    _downPosition = null;
    _cancelled = false;
    _longFired = false;
    if (cancelled ||
        size == null ||
        !(Offset.zero & size).contains(event.localPosition)) {
      _endFeedback(confirm: longFired);
      return;
    }
    _beginFeedback();
    _endFeedback(confirm: true);
    Feedback.forTap(context);
    widget.onTap();
  }

  void _activateWithKeyboard() {
    Feedback.forTap(context);
    widget.onTap();
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (!mounted || event.pointer != _pointer) return;
    _pressTimer?.cancel();
    _pressTimer = null;
    _longPressTimer?.cancel();
    _longPressTimer = null;
    _pointer = null;
    _downPosition = null;
    _cancelled = false;
    _longFired = false;
    _endFeedback(confirm: false);
  }

  @override
  Widget build(BuildContext context) {
    _ink = Material.maybeOf(context);
    return FocusableActionDetector(
      focusNode: _focusNode,
      mouseCursor: SystemMouseCursors.click,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activateWithKeyboard();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _onPointerDown,
          onPointerMove: _onPointerMove,
          onPointerUp: _onPointerUp,
          onPointerCancel: _onPointerCancel,
          child: KeyedSubtree(key: _inkKey, child: widget.child),
        ),
      ),
    );
  }
}
