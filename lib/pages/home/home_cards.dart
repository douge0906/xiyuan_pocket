import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../services/campus_net_service.dart';
import '../../services/exam_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/bisque_drip_chrome.dart';
import '../../widgets/lilac_bento_chrome.dart';
import '../../widgets/liquid_chrome.dart';
import '../../widgets/stub_club_chrome.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/tie_dye_patchwork.dart';

// 首页的三张状态/概览卡片（v1.0.0 从 home_page.dart 剥离）。
//
// 原本是 HomePageState 的成员方法，依赖页面字段。Dart 私有成员是文件级的，
// 搬出后改为「数据经构造函数传入 + 交互经回调上报」的 StatelessWidget，
// 渲染逻辑逐行保留。

/// 今日概览卡片：今天课程数 / 待办完成情况 / 最近考试倒计时。
class HomeTodayOverview extends StatelessWidget {
  const HomeTodayOverview({
    super.key,
    required this.isDark,
    required this.loaded,
    required this.todayCourseCount,
    required this.todoDone,
    required this.todoTotal,
    required this.nextExam,
    this.courseLabel = '今天课程',
  });

  final bool isDark;
  final bool loaded;
  final int todayCourseCount;
  final int todoDone;
  final int todoTotal;

  /// 最近一场考试（无则显示「暂无考试」）。
  final ExamCountdown? nextExam;
  final String courseLabel;

  @override
  Widget build(BuildContext context) {
    if (!loaded) return const SizedBox.shrink();
    final surface = context.surfaceColor;
    final subColor = context.textSecondary;
    final titleColor = context.textPrimary;

    String examMain;
    String examSub;
    if (nextExam == null) {
      examMain = '—';
      examSub = '暂无考试';
    } else if (nextExam!.daysLeft == 0) {
      examMain = '今天';
      examSub = nextExam!.name;
    } else {
      examMain = '${nextExam!.daysLeft} 天';
      examSub = nextExam!.name;
    }

    final t = context.tokens;

    if (t.style == AppDesignStyle.stompboxGig) {
      return _buildStompboxOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    if (t.style == AppDesignStyle.evenKeel) {
      return _buildEvenKeelOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    if (t.style == AppDesignStyle.native) {
      return _buildNativeOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    if (t.style == AppDesignStyle.bisqueDrip) {
      return _buildBisqueDripOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    if (t.style == AppDesignStyle.stubClub) {
      return _buildStubClubOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    if (t.style == AppDesignStyle.lilacBento) {
      return _buildLilacBentoOverview(
        context,
        t: t,
        examMain: examMain,
        examSub: examSub,
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), // v1.5.1 压缩：原 bottom 16
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8), // v1.5.1 压缩：原 18
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          // v2.4.3：与「服务」页卡片观感统一。
          // 2026-11-03：轮廓用 6% 黑的内侧 Border.all（画在盒子内侧，
          // 父级裁剪也切不掉），阴影只负责纵深。
          border: Border.all(color: AppTheme.cardStrokeColor(context.isDark)),
          boxShadow: AppTheme.cardShadowFor(context.isDark),
        ),
        child: Row(
          children: [
            Expanded(
              child: _OverviewItem(
                icon: Icons.menu_book_rounded,
                iconColor: const Color(0xFF3B82F6),
                main: '$todayCourseCount',
                sub: courseLabel,
                titleColor: titleColor,
                subColor: subColor,
              ),
            ),
            _overviewDivider(isDark),
            Expanded(
              child: _OverviewItem(
                icon: Icons.checklist_rounded,
                iconColor: const Color(0xFF10B981),
                main: '$todoDone/$todoTotal',
                sub: '待办完成',
                titleColor: titleColor,
                subColor: subColor,
                // 细进度弧：和数字同一拍填满，扫一眼就知道今天做了多少。
                progress: todoTotal <= 0 ? null : todoDone / todoTotal,
              ),
            ),
            _overviewDivider(isDark),
            Expanded(
              child: _OverviewItem(
                icon: Icons.event_available_rounded,
                iconColor: const Color(0xFFF59E0B),
                main: examMain,
                sub: examSub,
                titleColor: titleColor,
                subColor: subColor,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Native 风格首页概览：交互式「液态铬金属胶囊相位仪」（横向拖动惯性调相，点击落液态铬涟漪）。
  Widget _buildNativeOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: LiquidChromePhasePill(
        borderRadius: t.radiusHero,
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 15),
        child: Row(
          children: [
            Expanded(
              child: _OverviewItem(
                icon: Icons.menu_book_outlined,
                iconColor: LiquidChromePalette.rimBright,
                main: '$todayCourseCount',
                sub: courseLabel,
                titleColor: Colors.white,
                subColor: Colors.white.withValues(alpha: 0.82),
                figureWeight: FontWeight.w700,
              ),
            ),
            Container(
              width: 0.8,
              height: 40,
              color: Colors.white.withValues(alpha: 0.28),
            ),
            Expanded(
              child: _OverviewItem(
                icon: Icons.check_circle_outline_rounded,
                iconColor: LiquidChromePalette.peach,
                main: '$todoDone/$todoTotal',
                sub: '待办完成',
                titleColor: Colors.white,
                subColor: Colors.white.withValues(alpha: 0.82),
                figureWeight: FontWeight.w700,
                progress: todoTotal <= 0 ? null : todoDone / todoTotal,
                progressColor: LiquidChromePalette.rimBright,
              ),
            ),
            Container(
              width: 0.8,
              height: 40,
              color: Colors.white.withValues(alpha: 0.28),
            ),
            Expanded(
              child: _OverviewItem(
                icon: Icons.event_outlined,
                iconColor: LiquidChromePalette.steel,
                main: examMain,
                sub: examSub,
                titleColor: Colors.white,
                subColor: Colors.white.withValues(alpha: 0.82),
                figureWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Stompbox Gig 风格首页海报主卡：钴蓝平涂 + 3pt 粗黑边 + 6pt 实黑硬投影 + 倾斜贴纸。
  Widget _buildStompboxOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 24, 18),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: t.cardDecoration(
          color: DesignTokens.stompboxCobalt,
          radius: 0,
          isHero: true,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  'TODAY\'S SETLIST · 概览',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                const Spacer(),
                StompboxSticker(
                  text: todoTotal > 0 && todoDone == todoTotal
                      ? 'ALL CLEAR'
                      : 'ON AIR',
                  color: todoTotal > 0 && todoDone == todoTotal
                      ? DesignTokens.stompboxGreen
                      : DesignTokens.stompboxYellow,
                  angleDegrees: 3.5,
                  fontSize: 9.5,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.menu_book_rounded,
                    iconColor: DesignTokens.stompboxYellow,
                    main: '$todayCourseCount',
                    sub: courseLabel,
                    titleColor: Colors.white,
                    subColor: Colors.white.withValues(alpha: 0.82),
                    figureWeight: FontWeight.w900,
                  ),
                ),
                Container(width: 2, height: 42, color: DesignTokens.stompboxInk),
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.checklist_rounded,
                    iconColor: DesignTokens.stompboxGreen,
                    main: '$todoDone/$todoTotal',
                    sub: '待办完成',
                    titleColor: DesignTokens.stompboxYellow,
                    subColor: Colors.white.withValues(alpha: 0.82),
                    figureWeight: FontWeight.w900,
                  ),
                ),
                Container(width: 2, height: 42, color: DesignTokens.stompboxInk),
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.bolt_rounded,
                    iconColor: DesignTokens.stompboxPink,
                    main: examMain,
                    sub: examSub,
                    titleColor: Colors.white,
                    subColor: Colors.white.withValues(alpha: 0.82),
                    figureWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Even Keel 扎染拼接首页高反差主卡：深靛蓝 × 电光品红 × 孔雀松石 × 薄荷多块拼接 + 拼布缝线 + 平衡木图示。
  Widget _buildEvenKeelOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: TieDyePatchworkCard(
        radius: t.radiusHero,
        boldContrast: true,
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.menu_book_rounded,
                    iconColor: TieDyePalette.marigold,
                    main: '$todayCourseCount',
                    sub: courseLabel,
                    titleColor: t.heroInk,
                    subColor: t.heroInk.withValues(alpha: 0.88),
                    figureWeight: FontWeight.w800,
                  ),
                ),
                Container(
                  width: 0.8,
                  height: 36,
                  color: Colors.white.withValues(alpha: 0.24),
                ),
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.checklist_rounded,
                    iconColor: TieDyePalette.mint,
                    main: '$todoDone/$todoTotal',
                    sub: '待办完成',
                    titleColor: t.heroInk,
                    subColor: t.heroInk.withValues(alpha: 0.88),
                    figureWeight: FontWeight.w800,
                  ),
                ),
                Container(
                  width: 0.8,
                  height: 36,
                  color: Colors.white.withValues(alpha: 0.24),
                ),
                Expanded(
                  child: _OverviewItem(
                    icon: Icons.event_available_rounded,
                    iconColor: TieDyePalette.cerulean,
                    main: examMain,
                    sub: examSub,
                    titleColor: t.heroInk,
                    subColor: t.heroInk.withValues(alpha: 0.88),
                    figureWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            EvenKeelTiltBeam(completed: todoDone, total: todoTotal),
          ],
        ),
      ),
    );
  }

  /// Bisque Drip 粗陶釉滴首页主卡：钴蓝顶沿浇釉 + 错落圆头垂滴 + 凹印素陶课数圆章。
  Widget _buildBisqueDripOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: BisqueDripCard(
        radius: 24,
        glaze: BisqueGlaze.cobalt,
        glazeBandHeight: 32,
        drips: const [
          BisqueDripSpec(xFraction: 0.14, width: 12, length: 14),
          BisqueDripSpec(xFraction: 0.36, width: 10, length: 12),
          BisqueDripSpec(xFraction: 0.58, width: 13, length: 16),
          BisqueDripSpec(xFraction: 0.80, width: 14, length: 24),
        ],
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部釉带上的奶油白眉标与序号
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(
                children: [
                  const Text(
                    'TODAY · 窑志概览',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                      color: DesignTokens.bisqueCream,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'No. ${todayCourseCount.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w500,
                      color: DesignTokens.bisqueCream,
                    ),
                  ),
                ],
              ),
            ),
            // 釉滴下方的素陶指标区 + 凹印圆章
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _OverviewItem(
                                icon: Icons.checklist_rounded,
                                iconColor: DesignTokens.bisquePersimmon,
                                main: '$todoDone/$todoTotal',
                                sub: '待办完成',
                                titleColor: t.ink,
                                subColor: t.inkSecondary,
                                figureWeight: FontWeight.w700,
                              ),
                            ),
                            Container(
                              width: 0.75,
                              height: 36,
                              color: t.hairline,
                            ),
                            Expanded(
                              child: _OverviewItem(
                                icon: Icons.event_available_rounded,
                                iconColor: DesignTokens.bisqueCobalt,
                                main: examMain,
                                sub: examSub,
                                titleColor: t.ink,
                                subColor: t.inkSecondary,
                                figureWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  BisqueStampBadge(
                    value: '$todayCourseCount',
                    caption: courseLabel.replaceAll('今天', ''),
                    size: 56,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Stub Club 纸拼票根首页主卡：番茄红打孔入场票根 + 虚线撕票线 + 右侧存根计数与条形码。
  Widget _buildStubClubOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    final paddedCourse = todayCourseCount.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      child: StubTicketCard(
        fillColor: StubClubPalette.tomato,
        foregroundColor: StubClubPalette.canvas,
        stubTopLabel: 'ADMIT',
        stubValue: paddedCourse,
        stubBottomLabel: 'CLASS',
        angleDegrees: -0.7,
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(
                  Icons.confirmation_num_outlined,
                  size: 13,
                  color: StubClubPalette.canvas.withValues(alpha: 0.8),
                ),
                const SizedBox(width: 5),
                Text(
                  'DAILY PASS · CAMPUS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.4,
                    color: StubClubPalette.canvas.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '$courseLabel $todayCourseCount 门.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                height: 1.1,
                color: StubClubPalette.canvas,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                  decoration: BoxDecoration(
                    color: StubClubPalette.mustard,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: StubClubPalette.ink, width: 1.3),
                  ),
                  child: Text(
                    '待办 $todoDone/$todoTotal',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: StubClubPalette.ink,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$examSub · $examMain',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w500,
                      color: StubClubPalette.canvas.withValues(alpha: 0.88),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// Lilac Bento 丁香便当首页双砖主区：左番茄红课程考试砖 + 右柠檬绿粗墨进度环砖，2.5pt 墨框 + (4,5) 实黑硬影。
  Widget _buildLilacBentoOverview(
    BuildContext context, {
    required DesignTokens t,
    required String examMain,
    required String examSub,
  }) {
    final progress = todoTotal <= 0 ? 0.0 : (todoDone / todoTotal).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 5,
              child: LilacBentoBrick(
                color: LilacBentoPalette.tomato,
                radius: 26,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'TODAY SCHEDULE',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.0,
                        color: LilacBentoPalette.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$todayCourseCount',
                          style: const TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                            height: 1.0,
                            fontFeatures: [FontFeature.tabularFigures()],
                            color: LilacBentoPalette.cream,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          courseLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: LilacBentoPalette.cream,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LilacBentoPill(
                      label: '$examSub · $examMain',
                      icon: Icons.event_available_rounded,
                      fillColor: LilacBentoPalette.cream,
                      height: 26,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: LilacBentoBrick(
                color: LilacBentoPalette.lime,
                radius: 26,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    LilacBentoRing(
                      progress: progress,
                      label: '$todoDone/$todoTotal',
                      size: 62,
                      strokeWidth: 7,
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'TODO RING',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.8,
                        color: LilacBentoPalette.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _overviewDivider(bool isDark) => Container(
        width: 1,
        height: 40,
        color: isDark ? Colors.grey.shade800 : const Color(0xFFF3F4F6),
      );
}

class _OverviewItem extends StatelessWidget {
  const _OverviewItem({
    required this.icon,
    required this.iconColor,
    required this.main,
    required this.sub,
    required this.titleColor,
    required this.subColor,
    this.progress,
    this.figureWeight = FontWeight.bold,
    this.progressColor,
  });

  final IconData icon;
  final Color iconColor;
  final String main;
  final String sub;
  final Color titleColor;
  final Color subColor;

  /// 0~1；给 null 就不画弧（课程数、考试倒计时没有「完成了多少」这回事）。
  final double? progress;
  final FontWeight figureWeight;
  final Color? progressColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 20, color: iconColor),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: _RollingText(
                text: main,
                color: titleColor,
                weight: figureWeight,
              ),
            ),
            if (progress != null) ...[
              const SizedBox(width: 5),
              _MiniArc(
                value: progress!.clamp(0.0, 1.0),
                fillColor: progressColor,
              ),
            ],
          ],
        ),
        const SizedBox(height: 2),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppTheme.fontCaption, color: subColor),
          ),
        ),
      ],
    );
  }
}


/// 数字变化时上下滚一下：只动数字本身，卡片不重绘、不闪。
///
/// 用 `AnimatedSwitcher` + `ValueKey(text)` 而不是自绘滚轮：一是零依赖，
/// 二是「2/5 → 2/6」这种整串变化的场景本来就该整串换，逐位滚反而乱。
class _RollingText extends StatelessWidget {
  const _RollingText({
    required this.text,
    required this.color,
    this.weight = FontWeight.bold,
  });

  final String text;
  final Color color;
  final FontWeight weight;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.55),
          end: Offset.zero,
        ).animate(animation);
        return ClipRect(
          child: FadeTransition(
            opacity: animation,
            child: SlideTransition(position: slide, child: child),
          ),
        );
      },
      child: Text(
        text,
        key: ValueKey<String>(text),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: AppTheme.fontHeading,
          fontWeight: weight,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: color,
        ),
      ),
    );
  }
}

/// 待办旁的细进度弧（14px，2px 描边），跟着数字一起填。
class _MiniArc extends StatelessWidget {
  const _MiniArc({required this.value, this.fillColor});

  final double value;
  final Color? fillColor;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: value),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: 14,
        height: 14,
        child: CustomPaint(
          painter: _MiniArcPainter(
            value: v,
            track: context.borderColor,
            fill: fillColor ?? const Color(0xFF10B981),
          ),
        ),
      ),
    );
  }
}

class _MiniArcPainter extends CustomPainter {
  _MiniArcPainter({
    required this.value,
    required this.track,
    required this.fill,
  });

  final double value;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = rect.center;
    final radius = (size.shortestSide - 2) / 2;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, paint..color = track);
    if (value <= 0) return;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      2 * math.pi * value,
      false,
      paint..color = fill,
    );
  }

  @override
  bool shouldRepaint(_MiniArcPainter old) =>
      old.value != value || old.track != track || old.fill != fill;
}

/// 校园网连接状态指示（点按重新检测）。
class HomeCampusNetStatus extends StatelessWidget {
  const HomeCampusNetStatus({
    super.key,
    required this.isDark,
    required this.status,
    required this.onRefresh,
  });

  final bool isDark;
  final CampusNetStatus status;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    Color dot;
    String label;
    switch (status) {
      case CampusNetStatus.online:
        dot = const Color(0xFF10B981);
        label = '校园网已连接';
        break;
      case CampusNetStatus.captive:
        dot = const Color(0xFFF59E0B);
        label = '校园网未认证';
        break;
      case CampusNetStatus.offCampus:
        dot = isDark ? Colors.grey.shade600 : Colors.grey.shade400;
        label = '非校园网';
        break;
      default:
        dot = isDark ? Colors.grey.shade600 : Colors.grey.shade400;
        label = '校园网检测中…';
    }
    return GestureDetector(
      onTap: onRefresh,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: AppTheme.fontCaption, color: context.textTertiary),
          ),
        ],
      ),
    );
  }
}
