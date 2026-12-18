import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/haptics.dart';
import '../theme/app_theme.dart';
import '../services/storage_service.dart';
import '../services/app_locale.dart';

class GuideLayer extends StatefulWidget {
  const GuideLayer({super.key, required this.child});
  final Widget child;

  @override
  State<GuideLayer> createState() => _GuideLayerState();
}

class _GuideLayerState extends State<GuideLayer> {
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) {
    if (!TickerMode.of(context)) return const SizedBox.shrink();
    return PopScope(
      canPop: false,
      child: OverlayPortal(
        controller: _portal,
        overlayChildBuilder: (_) => Stack(
          fit: StackFit.expand,
          children: [
            const ModalBarrier(dismissible: false, color: Colors.black26),
            Material(type: MaterialType.transparency, child: widget.child),
          ],
        ),
        child: const SizedBox.shrink(),
      ),
    );
  }
}

class FirstUseTip extends StatefulWidget {
  const FirstUseTip(
      {super.key,
      required this.id,
      required this.title,
      required this.message,
      this.bottom = false,
      this.topOffset = 8,
      this.inset = 26});
  final String id;
  final String title;
  final String message;
  final bool bottom;
  final double inset;
  final double topOffset;

  @override
  State<FirstUseTip> createState() => _FirstUseTipState();
}

class _FirstUseTipState extends State<FirstUseTip> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    StorageService.loadGuideSeen(widget.id).then((seen) {
      if (mounted && !seen) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final safe = MediaQuery.viewPaddingOf(context);
    return CoachTipOverlay(
      title: S.tr(widget.title),
      message: S.tr(widget.message),
      arrowDown: widget.bottom,
      arrowRightInset: widget.inset,
      top: widget.bottom ? null : safe.top + kToolbarHeight + widget.topOffset,
      bottom: widget.bottom ? safe.bottom + 88 : null,
      onDismissed: () {
        setState(() => _visible = false);
        StorageService.saveGuideSeen(widget.id);
      },
    );
  }
}

class CoachTipOverlay extends StatefulWidget {
  const CoachTipOverlay({
    super.key,
    required this.title,
    required this.message,
    required this.onDismissed,
    this.top,
    this.bottom,
    this.anchorContext,
    this.arrowRightInset = 26,
    this.width = 264,
    this.arrowDown = false,
  }) : assert(anchorContext != null || top != null || bottom != null,
            'top 和 bottom 至少要给一个');

  final String title;
  final String message;

  /// 气泡上沿（相对 Stack 顶部）。用于箭头朝上的情形。
  final double? top;

  /// 气泡下沿到 Stack 底部的距离。用于箭头朝下（`arrowDown`）的情形。
  final double? bottom;

  /// 箭头中心距右边缘的距离 —— 要和它指向的目标水平位置对齐。
  final BuildContext? anchorContext;
  final double arrowRightInset;

  final double width;

  /// true = 气泡在上、箭头朝下指；false = 气泡在下、箭头朝上指。
  final bool arrowDown;

  /// 用户点了「知道了」。调用方负责落盘 + 收起。
  final VoidCallback onDismissed;

  @override
  State<CoachTipOverlay> createState() => _CoachTipOverlayState();
}

class _CoachTipOverlayState extends State<CoachTipOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _entrance;
  late final AnimationController _shake;

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 820),
    )..forward();
    _shake = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
  }

  @override
  void dispose() {
    _entrance.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _shakeIt() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    Haptics.tap();
    _shake.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final isDark = context.isDark;
    final letters = widget.message.characters;
    Widget bubble(double arrowInset) => AnimatedBuilder(
          animation: _shake,
          builder: (context, child) {
            final p = _shake.value;
            final dx = math.sin(p * math.pi * 6) * 9 * (1 - p);
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: AnimatedBuilder(
            animation: _entrance,
            builder: (context, child) {
              final phase = reduced ? 1.0 : _entrance.value;
              final reveal =
                  Curves.easeOutCubic.transform((phase / .36).clamp(0.0, 1.0));
              return Opacity(
                opacity: reveal,
                child: Transform.translate(
                  offset:
                      Offset(0, (widget.arrowDown ? 10 : -10) * (1 - reveal)),
                  child: child,
                ),
              );
            },
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: widget.width,
                  padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                    borderRadius: BorderRadius.circular(AppTheme.radiusLg),
                    border: Border.all(color: context.borderColor),
                    boxShadow: [
                      BoxShadow(
                        color:
                            Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.lightbulb_outline_rounded,
                                size: 16, color: AppTheme.primaryColor),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                widget.title,
                                style: TextStyle(
                                  fontSize: AppTheme.fontBody,
                                  fontWeight: FontWeight.w600,
                                  color: context.textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: S.tr('关闭'),
                              onPressed: widget.onDismissed,
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 18),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        AnimatedBuilder(
                          animation: _entrance,
                          builder: (context, _) {
                            final progress = reduced
                                ? 1.0
                                : ((_entrance.value - .16) / .84)
                                    .clamp(0.0, 1.0);
                            final count = (letters.length * progress).round();
                            return Text.rich(
                              TextSpan(children: [
                                TextSpan(text: letters.take(count).toString()),
                                TextSpan(
                                    text: letters.skip(count).toString(),
                                    style: const TextStyle(
                                        color: Colors.transparent)),
                              ]),
                              semanticsLabel: widget.message,
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall,
                                  height: 1.55,
                                  color: context.textSecondary),
                            );
                          },
                        ),
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerRight,
                          child: FilledButton(
                            onPressed: widget.onDismissed,
                            style: FilledButton.styleFrom(
                              backgroundColor: AppTheme.primaryColor,
                              foregroundColor: AppTheme.onPrimaryColor,
                              minimumSize: const Size(0, 32),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(999),
                              ),
                              textStyle: const TextStyle(
                                fontSize: AppTheme.fontSmall,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            child: Text(S.tr('知道了')),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                // 小三角：一个 45° 旋转的小方块，压住卡片边缘。
                Positioned(
                  top: widget.arrowDown ? null : -5,
                  bottom: widget.arrowDown ? -5 : null,
                  right: arrowInset,
                  child: Transform.rotate(
                    angle: math.pi / 4,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                        border: widget.arrowDown
                            ? Border(
                                right: BorderSide(color: context.borderColor),
                                bottom: BorderSide(color: context.borderColor),
                              )
                            : Border(
                                top: BorderSide(color: context.borderColor),
                                left: BorderSide(color: context.borderColor),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );

    return GuideLayer(
      child: LayoutBuilder(builder: (context, bounds) {
        final safe = MediaQuery.viewPaddingOf(context);
        final height = bounds.maxHeight - safe.vertical;
        final target = widget.anchorContext?.findRenderObject();
        final box = target is RenderBox && target.hasSize ? target : null;
        final origin = box?.localToGlobal(Offset.zero);
        final targetX =
            box == null ? null : origin!.dx + box.paintBounds.width / 2;
        final width = math.min(widget.width, bounds.maxWidth - 28);
        final right = targetX == null
            ? 14.0
            : (bounds.maxWidth - targetX - width / 2)
                .clamp(14.0, math.max(14.0, bounds.maxWidth - width - 14))
                .toDouble();
        final inset = targetX == null
            ? widget.arrowRightInset
            : (bounds.maxWidth - right - targetX - 5)
                .clamp(12.0, math.max(12.0, width - 22))
                .toDouble();
        final anchor = (box == null
                ? (widget.top ?? widget.bottom ?? safe.top + 56)
                : origin!.dy + box.paintBounds.height + 9)
            .clamp(0.0, math.max(0.0, height - 180))
            .toDouble();
        return Stack(children: [
          Positioned.fill(
              child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _shakeIt,
          )),
          Positioned(
            right: right,
            top: widget.arrowDown ? null : anchor,
            bottom: widget.arrowDown ? anchor : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: math.max(0, bounds.maxWidth - 28),
                maxHeight: math.max(0, height - anchor - 12),
              ),
              child: bubble(inset),
            ),
          ),
        ]);
      }),
    );
  }
}
