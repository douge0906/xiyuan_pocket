import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import '../models/tool_model.dart';
import '../theme/app_theme.dart';
import '../services/ui_prefs.dart';
import 'bisque_drip_chrome.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'liquid_glass.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';
import 'service_icon.dart';

/// 服务页竖列卡片（2.0.1：仿校园 App 格式）——细边框 + 图标 + 名称 + 超小描述 + 右箭头。
///
/// 2026-11-29：补「被点到」的手感 —— 按下整卡缩到 0.985、松开时图标轻弹到
/// 1.06 再回位；角标出现时弹一下。刻意不做「持续呼吸」：服务页一屏十来张卡，
/// 全部常驻动画既费电又吵。
class ServiceTile extends StatefulWidget {
  final ToolModel tool;
  final VoidCallback onTap;
  final bool favorite;

  const ServiceTile({
    super.key,
    required this.tool,
    required this.onTap,
    this.favorite = false,
  });

  @override
  State<ServiceTile> createState() => _ServiceTileState();
}

class _ServiceTileState extends State<ServiceTile>
    with TickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    reverseDuration: const Duration(milliseconds: 160),
  );
  late final AnimationController _iconPop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  );
  late final AnimationController _badgePop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 340),
  );

  @override
  void initState() {
    super.initState();
    final hasBadge =
        widget.tool.badgeText != null && widget.tool.badgeText!.isNotEmpty;
    if (hasBadge) {
      // 只弹一次：角标的意义是「这条是新的」，一直弹就成了装饰。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _badgePop.forward(from: 0);
      });
    }
  }

  @override
  void deactivate() {
    // 子树卸载前先释放挂在 Material TickerProvider 上的墨水动画；
    // 等 State.dispose 时 Material 可能已经先行卸载。
    _chromeTapTimer?.cancel();
    _chromeTapTimer = null;
    _chromeSplash?.dispose();
    _chromeSplash = null;
    _chromeHighlight?.dispose();
    _chromeHighlight = null;
    super.deactivate();
  }

  @override
  void dispose() {
    _press.dispose();
    _iconPop.dispose();
    _badgePop.dispose();
    super.dispose();
  }

  void _onTapDown(TapDownDetails _) => _press.forward();

  void _onTapCancel() => _press.reverse();

  void _handleTap() {
    _press.reverse();
    _iconPop.forward(from: 0);
    widget.onTap();
  }

  int? _chromePointer;
  Offset? _chromeDownPosition;
  bool _chromeCancelled = false;
  bool _chromePressed = false;
  Timer? _chromeTapTimer;
  MaterialInkController? _chromeInk;
  InteractiveInkFeature? _chromeSplash;
  InkHighlight? _chromeHighlight;
  final GlobalKey _chromeInkKey = GlobalKey();

  void _beginChromeFeedback() {
    if (_chromePressed) return;
    // 新一次按压开始前同步清掉仍在淡出的旧墨水，避免残留 Ticker 或回调串扰。
    _chromeSplash?.dispose();
    _chromeSplash = null;
    _chromeHighlight?.dispose();
    _chromeHighlight = null;
    _chromePressed = true;
    _press.forward();
    final ink = _chromeInk;
    final box = _chromeInkKey.currentContext?.findRenderObject();
    if (ink == null || box is! RenderBox || !box.hasSize) return;
    final theme = Theme.of(context);
    final direction = Directionality.of(context);
    final position = box.globalToLocal(_chromeDownPosition ?? Offset.zero);
    final radius = BorderRadius.circular(AppTheme.radiusMd);
    late final InkHighlight highlight;
    highlight = InkHighlight(
      controller: ink,
      referenceBox: box,
      color: theme.highlightColor,
      textDirection: direction,
      borderRadius: radius,
      onRemoved: () {
        if (identical(_chromeHighlight, highlight)) _chromeHighlight = null;
      },
    );
    _chromeHighlight = highlight;
    late final InteractiveInkFeature feature;
    feature = theme.splashFactory.create(
      controller: ink,
      referenceBox: box,
      position: position,
      color: theme.splashColor,
      textDirection: direction,
      containedInkWell: true,
      borderRadius: radius,
      onRemoved: () {
        if (identical(_chromeSplash, feature)) _chromeSplash = null;
      },
    );
    _chromeSplash = feature;
  }

  void _endChromeFeedback({required bool confirm}) {
    _chromeHighlight?.deactivate();
    final splash = _chromeSplash;
    if (confirm) {
      splash?.confirm();
    } else {
      splash?.cancel();
    }
    if (_chromePressed) {
      _chromePressed = false;
      _press.reverse();
    }
  }

  void _onChromePointerDown(PointerDownEvent event) {
    if (!mounted) return;
    if (_chromePointer != null) return;
    _chromePointer = event.pointer;
    _chromeDownPosition = event.position;
    _chromeCancelled = false;
    _chromeTapTimer?.cancel();
    _chromeTapTimer = Timer(kPressTimeout, () {
      _chromeTapTimer = null;
      if (!mounted || _chromePointer != event.pointer || _chromeCancelled) {
        return;
      }
      _beginChromeFeedback();
    });
  }

  void _onChromePointerMove(PointerMoveEvent event) {
    if (!mounted) return;
    if (event.pointer != _chromePointer || _chromeCancelled) return;
    final down = _chromeDownPosition;
    if (down != null && (event.position - down).distance > kTouchSlop) {
      _chromeCancelled = true;
      _chromeTapTimer?.cancel();
      _chromeTapTimer = null;
      _endChromeFeedback(confirm: false);
    }
  }

  void _onChromePointerUp(PointerUpEvent event) {
    if (!mounted) return;
    if (event.pointer != _chromePointer) return;
    final cancelled = _chromeCancelled;
    final size = context.size;
    _chromeTapTimer?.cancel();
    _chromeTapTimer = null;
    _chromePointer = null;
    _chromeDownPosition = null;
    _chromeCancelled = false;
    if (cancelled ||
        size == null ||
        !(Offset.zero & size).contains(event.localPosition)) {
      _endChromeFeedback(confirm: false);
      return;
    }
    // 快速轻点尚未到 kPressTimeout：与原 InkWell 一样先进入按下态再抬起。
    _beginChromeFeedback();
    _endChromeFeedback(confirm: true);
    _handleTap();
  }

  void _onChromePointerCancel(PointerCancelEvent event) {
    if (!mounted) return;
    if (event.pointer != _chromePointer) return;
    _chromeTapTimer?.cancel();
    _chromeTapTimer = null;
    _chromePointer = null;
    _chromeDownPosition = null;
    _chromeCancelled = false;
    _endChromeFeedback(confirm: false);
  }

  Widget _chromeInkLayer(BorderRadius radius) => Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: Builder(builder: (context) {
          _chromeInk = Material.of(context);
          return SizedBox.expand(key: _chromeInkKey);
        }),
      );

  @override
  Widget build(BuildContext context) {
    final tool = widget.tool;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = context.tokens;
    final motion =
        MediaQuery.disableAnimationsOf(context) ? 0.0 : UiPrefs.motion;
    final titleColor = context.textPrimary;
    final subColor = t.style.isClassic
        ? (isDark ? Colors.grey.shade500 : const Color(0xFF9CA3AF))
        : t.inkTertiary;
    final borderColor = context.borderColor;
    final bgColor = t.style.isClassic
        ? (isDark ? const Color(0xFF1A1A1A) : Colors.white)
        : t.surface;
    final iconColor = serviceIconColor(context, tool.group, t.accent);
    final stompOff = t.useHardShadow ? t.hardShadowOffset : 0.0;
    final paletteColor =
        t.accentPalette[tool.id.hashCode.abs() % t.accentPalette.length];

    Widget leadingIcon;
    if (t.useBareIcons) {
      // Native 规范：裸 18-20pt 线框图标，不套彩色圆角方块
      leadingIcon = SizedBox(
        width: 30,
        height: 30,
        child: Center(
            child: ServiceIcon(
              icon: tool.icon,
              color: t.inkSecondary,
              logoAsset: tool.logoAsset,
              size: 20,
            ),
          ),
      );
    } else if (t.style == AppDesignStyle.stompboxGig) {
      leadingIcon = Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: paletteColor,
          border: Border.all(
            color:
                t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk,
            width: 2,
          ),
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: paletteColor == DesignTokens.stompboxCobalt
              ? Colors.white
              : DesignTokens.stompboxInk,
          logoAsset: tool.logoAsset,
          size: 22,
        ),
      );
    } else if (t.style == AppDesignStyle.evenKeel) {
      final swatch = TieDyePalette.swatchOf(tool.id.hashCode);
      leadingIcon = Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [swatch.boldPrimary, swatch.boldAccent],
          ),
          borderRadius: BorderRadius.circular(t.radiusSm),
          boxShadow: [
            BoxShadow(
              color: swatch.boldPrimary.withValues(alpha: isDark ? 0.34 : 0.24),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: Colors.white,
          logoAsset: tool.logoAsset,
          size: 26,
        ),
      );
    } else if (t.style == AppDesignStyle.bisqueDrip) {
      final glaze = BisqueGlaze.ofIndex(tool.id.hashCode);
      leadingIcon = Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [glaze.lite, glaze.base, glaze.deep],
          ),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: glaze.deep.withValues(alpha: 0.28),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: glaze.onGlaze,
          logoAsset: tool.logoAsset,
          size: 24,
        ),
      );
    } else if (t.style == AppDesignStyle.stubClub) {
      final swatch = StubClubPalette.swatchOf(tool.id.hashCode);
      leadingIcon = Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: swatch.fill,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.cardStrokeColor, width: 1.5),
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: swatch.onFill,
          logoAsset: tool.logoAsset,
          size: 24,
        ),
      );
    } else if (t.style == AppDesignStyle.lilacBento) {
      final fill = LilacBentoPalette.tileColorOf(
        tool.id.hashCode + 1,
        isDark: false,
      );
      leadingIcon = Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color:
              fill == LilacBentoPalette.cream ? LilacBentoPalette.lime : fill,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: LilacBentoPalette.ink, width: 2.0),
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: LilacBentoPalette.ink,
          logoAsset: tool.logoAsset,
          size: 24,
        ),
      );
    } else {
      leadingIcon = Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: isDark ? 0.20 : 0.10),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
        ),
        child: ServiceIcon(
          icon: tool.icon,
          color: iconColor,
          logoAsset: tool.logoAsset,
          size: 24,
        ),
      );
    }

    final tileRadius = BorderRadius.circular(
      t.style == AppDesignStyle.stompboxGig ? 0 : AppTheme.radiusMd,
    );

    final Widget rowContent = Row(
      children: [
        AnimatedBuilder(
          animation: _iconPop,
          builder: (context, child) {
            final p = Curves.easeOutBack.transform(_iconPop.value);
            final bump = p <= 0.5 ? p * 2 : (1 - p) * 2;
            return Transform.scale(
                scale: 1 + 0.06 * bump * motion, child: child);
          },
          child: leadingIcon,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      tool.name,
                      style: TextStyle(
                        fontSize: AppTheme.fontBody,
                        fontWeight: t.style == AppDesignStyle.stompboxGig
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: titleColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (tool.badgeText != null && tool.badgeText!.isNotEmpty) ...[
                    const SizedBox(width: 6),
                    AnimatedBuilder(
                      animation: _badgePop,
                      builder: (context, child) => Transform.scale(
                        scale: 1 - 0.14 * (1 - _badgePop.value) * motion,
                        child: child,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: t.style == AppDesignStyle.stompboxGig
                              ? DesignTokens.stompboxYellow
                              : (t.style == AppDesignStyle.evenKeel
                                  ? TieDyePalette.magenta
                                  : (t.style.isClassic
                                      ? const Color(0xFFFFF4E0)
                                      : t.accentWash)),
                          borderRadius: BorderRadius.circular(
                            t.style == AppDesignStyle.stompboxGig
                                ? 0
                                : AppTheme.radiusSm,
                          ),
                          border: t.style == AppDesignStyle.evenKeel
                              ? null
                              : Border.all(
                                  color: t.style == AppDesignStyle.stompboxGig
                                      ? DesignTokens.stompboxInk
                                      : (t.style.isClassic
                                          ? const Color(0xFFF59E0B)
                                          : t.accent),
                                  width: t.style == AppDesignStyle.stompboxGig
                                      ? 1.5
                                      : 0.8,
                                ),
                        ),
                        child: Text(
                          tool.badgeText!,
                          style: TextStyle(
                            fontSize: AppTheme.fontCaption,
                            fontWeight: t.style == AppDesignStyle.stompboxGig
                                ? FontWeight.w900
                                : FontWeight.w600,
                            color: t.style == AppDesignStyle.stompboxGig
                                ? DesignTokens.stompboxInk
                                : (t.style == AppDesignStyle.evenKeel
                                    ? Colors.white
                                    : (t.style.isClassic
                                        ? const Color(0xFFB45309)
                                        : t.accent)),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (widget.favorite)
          Icon(Icons.star_rounded, size: 17, color: context.warningColor),
        Icon(Icons.chevron_right_rounded, size: 20, color: subColor),
      ],
    );

    if (t.isNativeGlass) {
      return LiquidGlassInteractive(
        onTap: widget.onTap,
        growPx: 4,
        builder: (context, pointer, pressure) => LiquidGlassSurface(
          borderRadius: t.radiusMd,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          pointerNorm: pointer,
          pressStrength: pressure,
          child: rowContent,
        ),
      );
    }

    final Widget tileBody = t.isNativeChrome
        ? LiquidChromeSurface(
            borderRadius: AppTheme.radiusMd,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            backdropOverlay: _chromeInkLayer(tileRadius),
            child: rowContent,
          )
        : (t.style == AppDesignStyle.evenKeel
            ? TieDyePatchworkCard(
                radius: AppTheme.radiusMd,
                patchIndex: tool.id.hashCode,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                child: rowContent,
              )
            : Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: t.style.isClassic
                    ? BoxDecoration(
                        color: bgColor,
                        borderRadius: tileRadius,
                        border: Border.all(color: borderColor, width: 1),
                      )
                    : t.cardDecoration(radius: AppTheme.radiusMd),
                child: rowContent,
              ));

    if (t.isNativeChrome) {
      // 原生铬面用原始指针手动判定点击与按压：手势在拖动超过 slop 后立刻
      // 撤销反馈，不把整张磨砂铬卡留在一个需要逐帧重采样的手势竞技场里。
      return Semantics(
          button: true,
          onTap: _handleTap,
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: _onChromePointerDown,
            onPointerMove: _onChromePointerMove,
            onPointerUp: _onChromePointerUp,
            onPointerCancel: _onChromePointerCancel,
            child: AnimatedBuilder(
              animation: _press,
              builder: (context, child) {
                final pressed = Curves.easeOut.transform(_press.value) * motion;
                return Transform.scale(
                  scale: 1 - 0.015 * pressed,
                  child: child,
                );
              },
              child: Padding(
                padding: EdgeInsets.only(right: stompOff, bottom: stompOff),
                child: tileBody,
              ),
            ),
          ));
    }

    final tileContent = Padding(
      padding: EdgeInsets.only(right: stompOff, bottom: stompOff),
      child: Material(
        color: t.style.isClassic ? bgColor : Colors.transparent,
        borderRadius: tileRadius,
        child: InkWell(
          onTap: () {
            _handleTap();
          },
          onTapDown: _onTapDown,
          onTapCancel: _onTapCancel,
          borderRadius: tileRadius,
          child: tileBody,
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _press,
      builder: (context, child) {
        final pressed = Curves.easeOut.transform(_press.value) * motion;
        if (t.useHardShadow) {
          return Transform.translate(
            offset: Offset(pressed * 3, pressed * 3),
            child: child,
          );
        }
        return Transform.scale(scale: 1 - 0.015 * pressed, child: child);
      },
      child: tileContent,
    );
  }
}
