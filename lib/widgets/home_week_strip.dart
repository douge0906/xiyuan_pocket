import 'package:flutter/material.dart';
import '../services/app_locale.dart';
import '../theme/app_theme.dart';
import '../theme/home_scale.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';

/// 首页周次条：上面星期，下面日期；选中块用滑动指示器。
/// 支持点按、按住横向拖动；拖到左右边缘自动切上一周/下一周。
class HomeWeekStrip extends StatefulWidget {
  const HomeWeekStrip({
    super.key,
    required this.selected,
    required this.onSelected,
    this.onPreviousWeek,
    this.onNextWeek,
  });

  final DateTime selected;
  final ValueChanged<DateTime> onSelected;
  final VoidCallback? onPreviousWeek;
  final VoidCallback? onNextWeek;

  @override
  State<HomeWeekStrip> createState() => _HomeWeekStripState();
}

class _HomeWeekStripState extends State<HomeWeekStrip> {
  static const _weekLabels = ['一', '二', '三', '四', '五', '六', '日'];
  static const double _arrowW = 20;
  bool _edgeTriggered = false;

  /// 拖动过程中记录当前指到的星期，避免同一格反复触发 onSelected
  /// （每像素都发一次 → 父级反复重载数据 → 滑动卡顿）。
  int? _dragIndex;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stripHeight = 52.0 +
        (MediaQuery.textScalerOf(context).scale(32) - 32).clamp(0.0, 30.0);
    final base = DateTime(
        widget.selected.year, widget.selected.month, widget.selected.day);
    final monday = base.subtract(Duration(days: base.weekday - 1));
    final index = base.weekday - 1;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ink = isDark ? const Color(0xFFF3F4F6) : const Color(0xFF111827);
    final sub =
        Theme.of(context).textTheme.bodySmall?.color ?? const Color(0xFF9CA3AF);
    final t = context.tokens;
    final activePillBg = switch (t.style) {
      AppDesignStyle.native => t.ctaFill,
      AppDesignStyle.stompboxGig =>
        t.isDark ? DesignTokens.stompboxYellow : DesignTokens.stompboxInk,
      AppDesignStyle.evenKeel => t.accent,
      AppDesignStyle.bisqueDrip => t.ctaFill,
      AppDesignStyle.stubClub => StubClubPalette.tomato,
      AppDesignStyle.lilacBento => LilacBentoPalette.lime,
      AppDesignStyle.classic => t.isAiry ? t.ctaFill : ink,
    };
    final activeLabelColor = switch (t.style) {
      AppDesignStyle.native => t.isNativeGlass ? t.ctaForeground : LiquidChromePalette.rimBright,
      AppDesignStyle.stompboxGig =>
        t.isDark ? DesignTokens.stompboxInk : DesignTokens.stompboxYellow,
      AppDesignStyle.evenKeel => Colors.white,
      AppDesignStyle.bisqueDrip => t.ctaForeground,
      AppDesignStyle.stubClub => StubClubPalette.canvas,
      AppDesignStyle.lilacBento => LilacBentoPalette.ink,
      AppDesignStyle.classic => t.isAiry
          ? t.ctaForeground
          : (isDark ? const Color(0xFF111827) : Colors.white),
    };
    final activeSubColor = switch (t.style) {
      AppDesignStyle.native =>
        activeLabelColor.withValues(alpha: 0.84),
      AppDesignStyle.stompboxGig => activeLabelColor.withValues(alpha: 0.85),
      AppDesignStyle.evenKeel => Colors.white70,
      AppDesignStyle.bisqueDrip => t.ctaForeground.withValues(alpha: 0.78),
      AppDesignStyle.stubClub => StubClubPalette.canvas.withValues(alpha: 0.82),
      AppDesignStyle.lilacBento =>
        LilacBentoPalette.ink.withValues(alpha: 0.78),
      AppDesignStyle.classic => t.isAiry
          ? t.ctaForeground
          : (isDark ? const Color(0xFF111827) : Colors.white70),
    };
    final pillRadius = switch (t.style) {
      AppDesignStyle.stompboxGig => 0.0,
      AppDesignStyle.native => 18.0,
      AppDesignStyle.evenKeel => 18.0,
      AppDesignStyle.bisqueDrip => 20.0,
      AppDesignStyle.stubClub => 12.0,
      AppDesignStyle.lilacBento => 18.0,
      AppDesignStyle.classic => AppTheme.radiusMd,
    };
    final todayDotColor =
        t.style.isClassic && !t.isAiry ? const Color(0xFF3B82F6) : t.accent;

    final strip = LayoutBuilder(
      builder: (_, box) {
        final cell = (box.maxWidth - _arrowW * 2) / 7;
        void pick(double dx, {bool fromDrag = false}) {
          if (dx < _arrowW && !_edgeTriggered) {
            _edgeTriggered = true;
            widget.onPreviousWeek?.call();
            return;
          }
          if (dx > box.maxWidth - _arrowW && !_edgeTriggered) {
            _edgeTriggered = true;
            widget.onNextWeek?.call();
            return;
          }
          final local = dx - _arrowW;
          final i = (local / cell).floor().clamp(0, 6);
          if (fromDrag) {
            if (_dragIndex == i) return;
            _dragIndex = i;
          }
          widget.onSelected(monday.add(Duration(days: i)));
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          // 点击在**抬起**时提交：按下即切会让「按住拖动」的第一格被误判成点击。
          onTapUp: (d) => pick(d.localPosition.dx),
          onHorizontalDragStart: (d) {
            _edgeTriggered = false;
            _dragIndex = null;
            pick(d.localPosition.dx, fromDrag: true);
          },
          onHorizontalDragUpdate: (d) =>
              pick(d.localPosition.dx, fromDrag: true),
          onHorizontalDragEnd: (_) {
            _edgeTriggered = false;
            _dragIndex = null;
          },
          onHorizontalDragCancel: () {
            _edgeTriggered = false;
            _dragIndex = null;
          },
          child: SizedBox(
            height: stripHeight,
            child: Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 230),
                  curve: Curves.easeOutCubic,
                  left: _arrowW + index * cell + 3,
                  top: 2,
                  width: cell - 6,
                  height: stripHeight - 4,
                  child: t.isNativeChrome
                      ? LiquidChromeMetalBox(
                          tone: LiquidChromeMetalTone.solid,
                          borderRadius: pillRadius,
                          elevated: true,
                          child: const SizedBox.expand(),
                        )
                      : DecoratedBox(
                          decoration: BoxDecoration(
                            color: t.style == AppDesignStyle.evenKeel
                                ? null
                                : activePillBg,
                            gradient: t.style == AppDesignStyle.evenKeel
                                ? const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      TieDyePalette.indigo,
                                      TieDyePalette.magenta,
                                    ],
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(pillRadius),
                            border: switch (t.style) {
                              AppDesignStyle.stompboxGig => Border.all(
                                  color: t.isDark
                                      ? const Color(0xFFF4F0E4)
                                      : DesignTokens.stompboxInk,
                                  width: 2,
                                ),
                              AppDesignStyle.stubClub => Border.all(
                                  color: t.cardStrokeColor,
                                  width: 1.5,
                                ),
                              AppDesignStyle.lilacBento => Border.all(
                                  color: t.cardStrokeColor,
                                  width: 2.0,
                                ),
                              _ => null,
                            },
                            boxShadow: switch (t.style) {
                              AppDesignStyle.stompboxGig => [
                                  BoxShadow(
                                    color: t.isDark
                                        ? const Color(0xFFF4F0E4)
                                        : DesignTokens.stompboxInk,
                                    offset: const Offset(2.5, 2.5),
                                    blurRadius: 0,
                                  ),
                                ],
                              AppDesignStyle.stubClub => const [],
                              AppDesignStyle.lilacBento => [
                                  BoxShadow(
                                    color: t.isDark
                                        ? const Color(0xFF07050E)
                                        : LilacBentoPalette.ink,
                                    offset: const Offset(2.5, 3),
                                    blurRadius: 0,
                                  ),
                                ],
                              _ => [
                                  BoxShadow(
                                    color: (t.style == AppDesignStyle.evenKeel
                                            ? TieDyePalette.magenta
                                            : Colors.black)
                                        .withValues(
                                            alpha: t.style ==
                                                    AppDesignStyle.evenKeel
                                                ? 0.32
                                                : (isDark ? .18 : .10)),
                                    blurRadius:
                                        t.style == AppDesignStyle.evenKeel
                                            ? 14
                                            : 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                            },
                          ),
                        ),
                ),
                Positioned(
                  left: _arrowW,
                  right: _arrowW,
                  top: 0,
                  bottom: 0,
                  child: Row(
                    children: List.generate(7, (i) {
                      final day = monday.add(Duration(days: i));
                      final active = i == index;
                      final isToday = day == today;
                      return Expanded(
                        child: SizedBox(
                          height: stripHeight,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  S.tr(_weekLabels[i]),
                                  style: TextStyle(
                                    fontSize: HomeScale.meta,
                                    fontWeight: FontWeight.w600,
                                    color: active ? activeSubColor : sub,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${day.day}',
                                  style: TextStyle(
                                    fontSize: HomeScale.body,
                                    fontWeight: active
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    height: 1.05,
                                    color: active
                                        ? activeLabelColor
                                        : context.textPrimary,
                                  ),
                                ),
                                if (isToday)
                                  Container(
                                    width: 3,
                                    height: 3,
                                    margin: const EdgeInsets.only(top: 3),
                                    decoration: BoxDecoration(
                                      color: active
                                          ? activeLabelColor
                                          : todayDotColor,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                _arrow(
                  left: true,
                  enabled: widget.onPreviousWeek != null,
                  color: sub,
                ),
                _arrow(
                  left: false,
                  enabled: widget.onNextWeek != null,
                  color: sub,
                ),
              ],
            ),
          ),
        );
      },
    );

    if (t.isNativeChrome) {
      return LiquidChromeSurface(
        borderRadius: 22,
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
        child: strip,
      );
    }
    return strip;
  }

  Widget _arrow({
    required bool left,
    required bool enabled,
    required Color color,
  }) {
    // 点击交给父级 GestureDetector 统一处理：点在左右 20dp 内就切周，
    // 避免箭头和日期各触发一次、跳两周。
    return Positioned(
      left: left ? 0 : null,
      right: left ? null : 0,
      top: 0,
      bottom: 0,
      width: _arrowW,
      child: IgnorePointer(
        child: Icon(
          left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
          size: 17,
          color: color.withValues(alpha: enabled ? .45 : .15),
        ),
      ),
    );
  }
}
