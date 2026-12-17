import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../models/course_model.dart';
import '../../theme/app_theme.dart';
import '../services/course_storage.dart';
import '../services/app_locale.dart';
import '../../widgets/course_day_header.dart';
import 'bisque_drip_chrome.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'liquid_glass.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';

/// 网格线颜色（v1.3.0：连续深浅，0 最淡 → 1 最深）。
///
/// 贯穿竖线与横线共用这一个函数；结构线（格子右边线）不参与。
/// 数值对应关系（亮色）：0 ≈ #F0F0F0、0.5 ≈ #DCDCDC、1 ≈ #C4C4C4。
Color gridLineColorFor(BuildContext context, double depth) {
  final d = depth.clamp(0.0, 1.0);
  final t = context.tokens;
  if (!t.style.isClassic) {
    if (t.style == AppDesignStyle.stompboxGig) {
      return t.cardStrokeColor.withValues(alpha: 0.22 + 0.35 * d);
    }
    return t.hairline.withValues(alpha: 0.55 + 0.45 * d);
  }
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return isDark
      ? const Color(0xFF8C8C8C).withValues(alpha: 0.15 + 0.55 * d)
      : const Color(0xFF9CA3AF).withValues(alpha: 0.12 + 0.50 * d);
}

// 课程表网格的展示层组件（v1.0.0 从 course_table_home_page.dart 剥离）。
//
// 这些类原本就是独立的 StatelessWidget —— 依赖全部经构造函数显式传入，
// 没有任何页面状态耦合，因此这里是**纯搬迁 + 私有名改为公开名**
// （_Block → CourseBlock 等），不改动任何渲染逻辑。
//
// 主类通过构造参数传入 onOpenAdd / onOpenDetail 回调用，语义不变。

/// 以默认节次为骨架覆盖用户保存的时刻，并保留额外节次。
List<CourseBlock> mergeCourseBlocks(List<Map<String, dynamic>>? saved) {
  if (saved == null || saved.isEmpty) return kDefaultCourseBlocks;
    final rest = <int, CourseBlock>{};
    for (final j in saved) {
      final b = CourseBlock.fromJson(j);
      rest[b.start] = b;
    }
    final merged = <CourseBlock>[];
    for (final def in kDefaultCourseBlocks) {
      final s = rest.remove(def.start);
      if (s == null) {
        merged.add(def);
      } else {
        // label / period / start / end 取骨架的（用户只改时刻，不改结构）
        merged.add(CourseBlock(
          label: def.label,
          period: def.period,
          start: def.start,
          end: def.end,
          time: s.time,
        ));
      }
    }
    // 默认表里没有的节次（用户自己加过的）保留，排在最后
    merged.addAll(rest.values);
  return merged;
}

/// 节次块：每个块代表相邻的两节课（如 1-2 节）
class CourseBlock {
  final String label;
  final int period; // 0=上午 1=下午 2=晚上
  final int start;
  final int end;
  final String time;

  const CourseBlock({
    required this.label,
    required this.period,
    required this.start,
    required this.end,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
        'label': label,
        'period': period,
        'start': start,
        'end': end,
        'time': time,
      };

  factory CourseBlock.fromJson(Map<String, dynamic> j) => CourseBlock(
        label: (j['label'] as String?) ?? '',
        period: (j['period'] as int?) ?? 0,
        start: (j['start'] as int?) ?? 1,
        end: (j['end'] as int?) ?? 1,
        time: (j['time'] as String?) ?? '',
      );
}


/// 默认上课时间块：12 节课，每节课一个单节块。
///
/// ⚠️ 课程表单允许选到第 12 节（`course_form_sheet.dart` 的 List.generate(12)），
///    `course_storage._defaultSlotEnd` 与 `course_reminder_service._defaultSlotStart`
///    也都有第 12 节。这里少一块会让第 12 节的课在网格上 indexWhere 返回 -1 被静默跳过
///    → 课存进去了但课表上看不见（v1.0.9 修正）。
/// period: 0=上午 1=下午 2=晚上
const List<CourseBlock> kDefaultCourseBlocks = [
  CourseBlock(label: '1', period: 0, start: 1, end: 1, time: '08:00\n08:45'),
  CourseBlock(label: '2', period: 0, start: 2, end: 2, time: '08:55\n09:40'),
  CourseBlock(label: '3', period: 0, start: 3, end: 3, time: '10:10\n10:55'),
  CourseBlock(label: '4', period: 0, start: 4, end: 4, time: '11:05\n11:50'),
  CourseBlock(label: '5', period: 1, start: 5, end: 5, time: '13:45\n14:30'),
  CourseBlock(label: '6', period: 1, start: 6, end: 6, time: '14:40\n15:25'),
  CourseBlock(label: '7', period: 1, start: 7, end: 7, time: '15:55\n16:40'),
  CourseBlock(label: '8', period: 1, start: 8, end: 8, time: '16:50\n17:35'),
  CourseBlock(label: '9', period: 2, start: 9, end: 9, time: '18:45\n19:30'),
  CourseBlock(label: '10', period: 2, start: 10, end: 10, time: '19:40\n20:25'),
  CourseBlock(label: '11', period: 2, start: 11, end: 11, time: '20:35\n21:20'),
  CourseBlock(label: '12', period: 2, start: 12, end: 12, time: '21:40\n22:25'),
];


class CourseBlockRow extends StatelessWidget {
  final CourseBlock block;
  final int todayWeekday;
  final bool isDark;

  /// v1.1.1：背景图开启时，格子底色必须透明，否则会把背景图整片遮住
  /// （用户反馈「背景图只显示在最右侧一列，左侧空白」）。
  final bool transparent;
  final void Function(int weekday, int startSlot, int endSlot) onOpenAdd;

  /// 时间列宽度覆盖（v1.6.5）：预览按缩放值传，null = 跟随设置。
  final double? timeColWidth;

  const CourseBlockRow({
    super.key,
    required this.block,
    required this.todayWeekday,
    required this.isDark,
    this.transparent = false,
    required this.onOpenAdd,
    this.timeColWidth,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 2026-10-13：设置里开了「隐藏节次时间」就不渲染这一列
        if (!CourseStorage.hideSectionTimeCache)
          CourseTimeCell(
            block: block,
            isDark: isDark,
            transparent: transparent,
            width: timeColWidth,
          ),
        for (int d = 0; d < 7; d++)
          CourseDayCell(
            weekday: CourseStorage.weekdayAt(d, todayWeekday),
            block: block,
            isToday: CourseStorage.weekdayAt(d, todayWeekday) == todayWeekday,
            isDark: isDark,
            transparent: transparent,
            onOpenAdd: onOpenAdd,
          ),
      ],
    );
  }
}

class CourseTimeCell extends StatelessWidget {
  final CourseBlock block;
  final bool isDark;
  const CourseTimeCell({
    super.key,
    required this.block,
    required this.isDark,
    this.transparent = false,
    this.width,
  });

  /// 背景图开启时透出底图。
  final bool transparent;

  /// 列宽覆盖（v1.6.5）：null = 跟随「时间列宽度」设置 [activeTimeColWidth]；
  /// 预览里传缩放后的宽度，保证与网格其它部分对齐。
  final double? width;

  @override
  Widget build(BuildContext context) {
    final times = block.time.split('\n');
    final start = times.isNotEmpty ? times[0] : '';
    final end = times.length > 1 ? times[1] : '';
    final t = context.tokens;
    final ink =
        transparent || !t.style.isClassic ? courseBackgroundInk(context) : null;
    final compact = CourseStorage.compactHeaderCache;
    final fg = ink ?? (compact ? context.textPrimary : t.inkSecondary);
    final subFg = ink?.withValues(alpha: .82) ?? t.inkSecondary;
    final showLines = CourseStorage.showGridLinesCache;
    return Container(
      width: width ?? activeTimeColWidth,
      decoration: BoxDecoration(
        color: (transparent || !t.style.isClassic)
            ? Colors.transparent
            : (isDark ? const Color(0xFF202020) : Colors.grey.shade50),
        border: showLines
            ? Border(
                right: BorderSide(
                    color: gridLineColorFor(
                        context, CourseStorage.gridLineDepthCache),
                    width: t.style == AppDesignStyle.stompboxGig
                        ? 1.5
                        : CourseStorage.gridLineWidthCache))
            : null,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              block.label,
              // v1.7.2 回退：上轮误将 11 改为 12.5，而该栏所在行的高度由「可用高度 ÷ 节次数」动态计算，
              //          字号变大后文字撑破格子（用户反馈的课表溢出）。恢复 11 并显式写行高。
              // v1.4.0：三行文字统一 maxLines:1 —— 系统字号放大时「08:00」可能换行撑破
              //         格子（widget 测试实测 Ahem 宽字体下溢出 23px），单行裁剪更稳。
              // 🔴 2026-11-04 审查 P1：`maxLines: 1` 只阻止换行、**不限制高度**，
              //    而 `Text` 默认跟随全局 textScaler（设置里 14~24 档 → 0.78~1.33）。
              //    三行内容高 3×14+2 = 44px，行高被「日期栏拉到 88」或「字号放大」
              //    压到 44 以下时，每行都会画黄黑 overflow 条纹。时间列是**布局
              //    固定尺寸**，不该跟随字号缩放 —— 显式关掉 textScaler。
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  fontSize: compact ? 14 : AppTheme.fontCaption,
                  fontWeight: FontWeight.w600,
                  color: fg,
                  height: 14 / 11),
            ),
            const SizedBox(height: 2),
            Text(
              start,
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  fontSize: compact ? 10 : AppTheme.fontCaption,
                  color: compact ? subFg : fg,
                  height: 14 / 11),
            ),
            Text(
              end,
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                  fontSize: compact ? 10 : AppTheme.fontCaption,
                  color: subFg,
                  height: 14 / 11),
            ),
          ],
        ),
      ),
    );
  }
}

class CourseDayCell extends StatelessWidget {
  final int weekday;
  final CourseBlock block;
  final bool isToday;
  final bool isDark;

  /// 背景图开启时透出底图（v1.1.1）。
  final bool transparent;
  final void Function(int weekday, int startSlot, int endSlot) onOpenAdd;
  const CourseDayCell({
    super.key,
    required this.weekday,
    required this.block,
    required this.isToday,
    required this.isDark,
    this.transparent = false,
    required this.onOpenAdd,
  });

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final showLines = CourseStorage.showGridLinesCache;
    return Expanded(
      child: GestureDetector(
        onTap: () => onOpenAdd(weekday, block.start, block.end),
        behavior: HitTestBehavior.translucent,
        child: Container(
          decoration: BoxDecoration(
            color: isToday &&
                    CourseStorage.highlightTodayCache &&
                    !CourseStorage.compactHeaderCache
                ? (t.style == AppDesignStyle.stompboxGig
                    ? DesignTokens.stompboxYellow.withValues(alpha: 0.14)
                    : (t.style.isClassic ? AppTheme.primaryColor : t.accent)
                        .withValues(alpha: 0.05))
                : ((transparent || !t.style.isClassic)
                    ? Colors.transparent
                    : (CourseStorage.backgroundColorCache != null
                        ? Colors.transparent
                        : context.surfaceColor)),
            border: showLines
                ? Border(
                    right: BorderSide(
                        color: gridLineColorFor(
                            context, CourseStorage.gridLineDepthCache),
                        width: CourseStorage.gridLineWidthCache))
                : null,
          ),
        ),
      ),
    );
  }
}

/// 整周课表网格：底层是节次行（点击空白添加课程），上层是绝对定位的合并课程卡片。
/// 数字方块按钮（用于节数 / 周数选择）。
class CourseNumberChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool disabled;
  final VoidCallback? onTap;

  const CourseNumberChip({
    super.key,
    required this.label,
    this.selected = false,
    this.disabled = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: disabled ? null : onTap,
      child: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.primaryColor
              : (disabled
                  ? (context.borderColor)
                  : (context.borderColor)),
          borderRadius: BorderRadius.circular(AppTheme.radiusSm),
          border: Border.all(
            color: selected
                ? AppTheme.primaryColor
                : (disabled ? (isDark ? Colors.grey.shade700 : Colors.grey.shade300) : Colors.grey.shade300),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppTheme.fontSmall,
            fontWeight: FontWeight.w600,
            color: selected
                ? Colors.white
                : (disabled
                    ? (isDark ? Colors.grey.shade600 : Colors.grey.shade400)
                    : (isDark ? Colors.grey.shade300 : const Color(0xFF374151))),
          ),
        ),
      ),
    );
  }
}

/// 把「第 N 节」映射到时段块列表里的下标。
///
/// 🔴 v1.0.9：此前课表用 `blocks.indexWhere((b) => b.start == startSlot)` +
/// `blocks.lastIndexWhere((b) => b.end == endSlot)` 精确匹配首尾。用户把时段块
/// 改成 `[1-4]` 这类合并块后，`startSlot=2` 的课永远找不到 → 整门课静默消失。
/// 改成**区间命中**：起始取第一个覆盖它的块，结束取最后一个覆盖它的块。
int _indexForSlot(List<CourseBlock> blocks, int slot, {required bool isEnd}) {
  if (isEnd) {
    return blocks.lastIndexWhere((b) => b.start <= slot && slot <= b.end);
  }
  return blocks.indexWhere((b) => b.start <= slot && slot <= b.end);
}

class CourseWeekGrid extends StatelessWidget {
  final List<CourseBlock> blocks;
  final int todayWeekday;
  final int selectedWeek;
  final List<Course> courses;
  final Set<String> examIds;
  final bool isDark;
  final Color surfaceColor;
  final void Function(int weekday, int startSlot, int endSlot) onOpenAdd;
  final void Function(Course,int,int)? onCourseActions;
  final void Function(List<Course>, int, int)? onSuspended;
  final bool activeOnly;
  final void Function(Course course) onOpenDetail;

  /// 点击「冲突格」（同一时段多门课）→ 打开冲突解决弹窗（v1.6.0）。
  final void Function(List<Course> conflicting) onResolveConflict;
  final void Function(List<Course>, int)? onResolveForWeek;

  /// 是否套用「课节高度」滑杆（v1.6.4）。课表页为 true；
  /// 设置页顶部的小预览传 false（预览格子固定高，套用会溢出）。
  final bool useFixedRowHeight;

  /// 预览缩放（v1.6.5）：设置页顶部的小预览按此比例缩小时间列宽与行高，
  /// 让「时间列宽度 / 课节高度 / 日期栏高度」滑杆在预览里**实时可见**。
  /// 课表页恒为 1.0。
  final double previewScale;
  final bool animateConflicts;

  const CourseWeekGrid({
    super.key,
    required this.blocks,
    required this.todayWeekday,
    required this.selectedWeek,
    required this.courses,
    this.examIds = const {},
    required this.isDark,
    required this.surfaceColor,
    required this.onOpenAdd,
    this.onCourseActions,
    this.onSuspended,
    this.activeOnly = false,
    required this.onOpenDetail,
    required this.onResolveConflict,
    this.onResolveForWeek,
    this.useFixedRowHeight = true,
    this.previewScale = 1.0,
    this.animateConflicts = true,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // 去除时段分隔横栏（上午/下午/晚上）：每节课一行等高分摊，叠加卡片按节次索引定位。
        // v1.3.0：横向网格线的厚度跟着「网格线粗细」滑杆走（关网格线时为 0），
        // 行高分配同步扣减，保证 n 行 + (n-1) 条线恰好铺满可用高度。
        final showGridLines = CourseStorage.showGridLinesCache;
        final lineW = CourseStorage.gridLineWidthCache;
        final dividerHeight = showGridLines ? lineW : 0.0;
        // v1.6.4：课节高度滑杆（0 = 自动均分，与改造前完全一致；>0 = 固定行高，
        // 超出可用高度时由课表页外面的滚动容器兜住）。
        final fixedRow =
            useFixedRowHeight ? CourseStorage.rowHeightCache * previewScale : 0.0;
        final rowHeight = fixedRow > 0
            ? fixedRow
            : (constraints.maxHeight - (blocks.length - 1) * dividerHeight) / blocks.length;
        // v1.6.5：预览按 previewScale 缩小时间列宽（保证预览里各部件对齐）
        final timeColW = activeTimeColWidth * previewScale;
        final dayWidth = (constraints.maxWidth - timeColW) / 7;
        final gridLineColor =
            gridLineColorFor(context, CourseStorage.gridLineDepthCache);

        final overlays = <Widget>[];
        final suspended = <int, List<Course>>{};
        // v1.6.0：同一时段多门课不再直接叠放（后面的盖住前面的，看着像 App 出错）
        // —— 聚成「冲突组」：组内轮播显示 + 点击进解决弹窗。按星期收集后，
        // 组内按节次区间重叠合并（含完全重叠：同起止的两门）。
        final byWeekday = <int,
            List<({Course course, int startIdx, int endIdx, bool active})>>{};
        for (final course in courses) {
          // v1.1.0：「显示非本周课程」开启时不再直接跳过非本周课程，改为淡化显示
          final startIdx =
              _indexForSlot(blocks, course.startSlot, isEnd: false);
          final endIdx = _indexForSlot(blocks, course.endSlot, isEnd: true);
          if (startIdx == -1 || endIdx == -1 || endIdx < startIdx) {
            // 越界数据不再一声不响地丢掉：调试期打日志，便于定位脏数据来源。
            assert(() {
              debugPrint('[course-grid] 丢弃越界课程 ${course.id} '
                  '${course.name} slot=${course.startSlot}-${course.endSlot}');
              return true;
            }());
            continue;
          }

          // 今天排在最后时，同一屏会跨两个教学周。每列用实际日期判断单双周。
          for (var wd = 1; wd <= 7; wd++) {
            final week =
                CourseStorage.weekOfColumn(selectedWeek, wd, todayWeekday);
            if (selectedWeek > CourseStorage.weekCountCache &&
                week == selectedWeek) {
              continue;
            }
            if (course.exceptions.contains(week * 10 + wd)) {
              if (onSuspended != null && week >= 1 && course.isSuspended(wd, week)) {
                suspended.putIfAbsent(wd, () => []).add(course);
              }
              continue;
            }
            final active = course.occursOn(wd, week);
            if (!active) {
              if (activeOnly || !CourseStorage.showOtherWeeksCache ||
                  examIds.contains(course.id)) {
                continue;
              }
              final matches = switch (course.pattern) {
                CoursePattern.fixed => course.weekday == wd,
                CoursePattern.daily => true,
                CoursePattern.workday => wd <= 5,
              };
              if (!matches) continue;
            }
            byWeekday.putIfAbsent(wd, () => []).add((
              course: course,
              startIdx: startIdx,
              endIdx: endIdx,
              active: active,
            ));
          }
        }

        for (final entry in byWeekday.entries) {
          final wd = entry.key;
          final cellWeek =
              CourseStorage.weekOfColumn(selectedWeek, wd, todayWeekday);
          final items = entry.value..sort((a, b) => a.startIdx - b.startIdx);
          // 🔴 2026-11-04（用户 m20950 #4）：「显示的非本周课程无法触发冲突切换」。
          //    上一轮为了让非本周课不参与冲突判定，把它们**各自单独成组** →
          //    与本周课同格时两张卡上下叠死（后面的盖住前面的），既轮播不了
          //    也点不到下面那张，看起来就是「卡在那里、点不动」。
          //    现在改为：同一时段的所有课（含非本周）**统一参与分组**，
          //    同格多门就走 ConflictCell 轮播 —— 用户能逐门切换查看。
          //    为免误删，冲突弹窗里给非本周课单独打「非本周」标签（见
          //    `course_table_home_page.dart` 的 `_conflictGroup`）。
          final groups = <List<
              ({Course course, int startIdx, int endIdx, bool active})>>[];
          for (final it in items) {
            // 合并判据必须用「组内最大 endIdx」，不能用「组内最后一项的 endIdx」：
            // A(节1-4) C(节2) D(节3) 按 startIdx 排序后是 [A,C]，最后一项 C 的
            // endIdx=1，于是 D 的 2 <= 1 判为不重叠 → D 另起一组，与 A 实际
            // 重叠 → 两张卡片上下叠死，且 D 那组漏在冲突弹窗之外。
            if (groups.isNotEmpty) {
              var maxEnd = -1;
              for (final e in groups.last) {
                if (e.endIdx > maxEnd) maxEnd = e.endIdx;
              }
              if (it.startIdx <= maxEnd) {
                groups.last.add(it);
                continue;
              }
            }
            groups.add([it]);
          }
          for (final g in groups) {
            final top = g.first.startIdx * (rowHeight + dividerHeight);
            final maxEnd = g.map((e) => e.endIdx).reduce((a, b) => a > b ? a : b);
            final height = (maxEnd - g.first.startIdx + 1) * rowHeight +
                (maxEnd - g.first.startIdx) * dividerHeight;
            final hasExam = g.any((e) => examIds.contains(e.course.id));
            final displayOrder = hasExam
                ? [
                    ...g.where((e) => examIds.contains(e.course.id)),
                    ...g.where((e) => !examIds.contains(e.course.id)),
                  ]
                : g;
            final cellCourses = displayOrder.map((e) => e.course).toList();
            overlays.add(Positioned(
              // 加 key：组增删/重排时避免 State 串到别的格子（轮播停在别人的 _i）
              key: ValueKey('cell-$wd-${g.first.startIdx}-${g.first.endIdx}-'
                  '${cellCourses.first.id}'),
              top: top,
              left: timeColW +
                  CourseStorage.columnOf(wd, todayWeekday) * dayWidth,
              width: dayWidth,
              height: height,
              child: cellCourses.length == 1
                  ? CourseCardWidget(
                      course: cellCourses.first,
                      onLongPress:onCourseActions==null?null:()=>onCourseActions!(cellCourses.first,cellWeek,wd),
                      onTap: () => onOpenDetail(cellCourses.first),
                      dimmed: !displayOrder.first.active,
                    )
                  : ConflictCell(
                      courses: cellCourses,
                      // 🔴 T1：组容器高度仍取组内最长课（避免长课溢出），但组内
                      //    每门卡片必须按**自己的**节次定位与撑高，不能再 fill
                      //    整组 —— 否则短课会被拉到长课的高度。这里把各门
                      //    自己的 startIdx/endIdx 一并传下去。
                      startIdxs: displayOrder.map((e) => e.startIdx).toList(),
                      endIdxs: displayOrder.map((e) => e.endIdx).toList(),
                      groupStartIdx: g.first.startIdx,
                      rowHeight: rowHeight,
                      dividerHeight: dividerHeight,
                      selectedWeek: cellWeek,
                      // 点击先看详情（用户以为是卡片）；解决冲突走长按，
                      // 避免「想看一眼是什么课，结果直接被问要不要删掉」。
                      // 2026-11-04：传**当前轮播到的那门**，不是恒取 first。
                      onOpenDetailOf: (c) => onOpenDetail(c),
                      // 考试只是显示在课表上，不参与保留或删除课程的流程。
                      onResolve: hasExam
                          ? null
                          : () {
                              if (onResolveForWeek != null) {
                                onResolveForWeek!(cellCourses, cellWeek);
                              } else {
                                onResolveConflict(cellCourses);
                              }
                            },
                      animate: animateConflicts,
                    ),
            ));
          }
        }

        // 停课只在网格显示，不参与冲突、提醒、课次或日程计算。
        for (final entry in suspended.entries) {
          final day = entry.key;
          final week = CourseStorage.weekOfColumn(selectedWeek, day, todayWeekday);
          final rows = entry.value..sort((a,b)=>a.startSlot.compareTo(b.startSlot));
          for (var i=0; i<rows.length;) {
            final row = rows[i++];
            final group = [row];
            var end = row.endSlot;
            while (i<rows.length && rows[i].startSlot<=end) {
              end=math.max(end,rows[i].endSlot);
              group.add(rows[i++]);
            }
            final first=_indexForSlot(blocks,row.startSlot,isEnd:false);
            final last=_indexForSlot(blocks,end,isEnd:true);
            final covered=byWeekday[day]?.any((v)=>v.startIdx<=last && v.endIdx>=first)??false;
            final left=timeColW+CourseStorage.columnOf(day,todayWeekday)*dayWidth;
            final badge=covered?math.min(dayWidth,30.0):dayWidth;
            overlays.add(Positioned(
              top:first*(rowHeight+dividerHeight),
              left:left+dayWidth-badge,width:badge,
              height:covered?math.min(30,rowHeight):((last-first+1)*(rowHeight+dividerHeight)-dividerHeight),
              child:Semantics(button:true,label:'${row.name} 已停课，点按恢复',
                child:GestureDetector(key:ValueKey('suspended-$week-$day-${row.id}'),
                  onTap:()=>onSuspended!(group,week,day),
                  onLongPress:()=>onSuspended!(group,week,day),
                  child:Container(margin:const EdgeInsets.all(1),
                    decoration:BoxDecoration(
                      color:covered?Theme.of(context).colorScheme.surface:context.textSecondary.withValues(alpha:.08),
                      borderRadius:BorderRadius.circular(8),border:Border.all(color:context.textSecondary.withValues(alpha:.45))),
                    child:covered?Icon(Icons.pause_circle_outline,size:18,color:context.textPrimary)
                    : Stack(fit:StackFit.expand,children:[
                        Opacity(opacity:.30,child:IgnorePointer(child:CourseCardWidget(course:row))),
                        Center(child:Container(
                          padding:const EdgeInsets.symmetric(vertical:2,horizontal:3),
                          decoration:BoxDecoration(color:Theme.of(context).colorScheme.surface.withValues(alpha:.92),borderRadius:BorderRadius.circular(6)),
                          child:FittedBox(fit:BoxFit.scaleDown,child:Text(group.length>1?'停课 · ${group.length}':'停课',style:TextStyle(color:context.textPrimary,fontSize:12,fontWeight:FontWeight.w700))))),
                      ]))))));
          }
        }

        // v1.1.0：贯穿竖线—— 每天一条从上到下的完整竖线 + 时间列右边界。
        // 此前只有「单元格右边线」，被横线打断成一段段，两版观感不一致（用户反馈）。
        // v1.3.0：粗细与深浅改由连续滑杆控制（与横线同一颜色）。
        final gridLines = <Widget>[];
        if (showGridLines) {
          for (int c = 0; c < 7; c++) {
            gridLines.add(Positioned(
              top: 0,
              bottom: 0,
              left: timeColW + c * dayWidth - lineW / 2,
              child: Container(width: lineW, color: gridLineColor),
            ));
          }
        }

        // v1.1.0：课表背景图——图片铺满整表 + 底色薄膜透出，
        // 薄膜既让背景图能看见，又保证时间列文字 / 空格依然可读。
        // 🔴 背景已统一提升到**页面层**（course_table_home_page 的 Stack 底层）：
        // 网格这里必须透明，否则会和页面层叠两层 → 色差 + 滚动错位。
        final hasFullBg = !context.designStyle.isClassic ||
            CourseStorage.backgroundImageCache.isNotEmpty ||
            CourseStorage.backgroundColorCache != null;

        return Container(
          color: hasFullBg ? Colors.transparent : surfaceColor,
          child: Stack(
            // v1.1.1 关键修复：必须 StackFit.expand。
            // 默认 StackFit.loose 时 Stack 尺寸按非定位子组件（Column）塌陷，
            // 导致「背景图只显示一列」+「贯穿竖线完全看不见」两个症状。
            fit: StackFit.expand,
            children: [

              Column(
                children: [
                  for (int i = 0; i < blocks.length; i++) ...[
                    // 🔴 v1.6.6 修复：固定行高时**必须用确定高度**。
                    //    用 Expanded 会被容器高度均分，与课程卡（按 rowHeight 定位）
                    //    **错位**；容器高度不足时下面的课还会被裁掉 —— 预览里看到
                    //    的就是「明明调长了，预览反而更短」。
                    //    自动模式（fixedRow = 0）仍用 Expanded 均分可用高度。
                    if (fixedRow > 0)
                      SizedBox(
                        height: rowHeight,
                        child: CourseBlockRow(
                          block: blocks[i],
                          todayWeekday: todayWeekday,
                          isDark: isDark,
                          transparent: hasFullBg,
                          onOpenAdd: onOpenAdd,
                          timeColWidth: timeColW,
                        ),
                      )
                    else
                      Expanded(
                        child: CourseBlockRow(
                          block: blocks[i],
                          todayWeekday: todayWeekday,
                          isDark: isDark,
                          transparent: hasFullBg,
                          onOpenAdd: onOpenAdd,
                          timeColWidth: timeColW,
                        ),
                      ),
                    // v1.1.0：横线也只由「课表设置 → 显示网格线」控制
                    // （读内存缓存，避免逐层传参）：关 = 完全没有网格线。
                    if (i != blocks.length - 1 && showGridLines)
                      Divider(
                          height: dividerHeight,
                          thickness: dividerHeight,
                          color: gridLineColor),
                  ],
                ],
              ),
              // v1.1.1 逐字顺序：**gridLines 在 overlays 之前**
              // （_WeekGrid 就是这个顺序，我之前写反了）。
              ...gridLines,
              ...overlays,
            ],
          ),
        );
      },
    );
  }
}

class CourseCardWidget extends StatelessWidget {
  final Course course;
  final VoidCallback? onTap;

  /// 长按（v1.0.9）：冲突格里长按 = 解决冲突，点击 = 看详情。
  final VoidCallback? onLongPress;

  /// 是否为「非本周课程」（v1.1.0）：淡化显示，仅在设置里开启「显示非本周课程」时出现。
  final bool dimmed;

  const CourseCardWidget({
    super.key,
    required this.course,
    this.onTap,
    this.onLongPress,
    this.dimmed = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final t = context.tokens;

    final chalk = CourseStorage.chalkCardsCache;
    final rawBg = courseColorFor(course.colorValue, CourseStorage.schemeCache,
        chalk: chalk);
    final weekType = course.weekType == CourseWeekType.every
        ? CourseWeekTypeX.fromOldText(course.weeks)
        : course.weekType;
    final badge = !CourseStorage.weekLabelsCache
        ? null
        : dimmed
            ? S.tr('非本周')
            : weekType == CourseWeekType.every
                ? null
                : S.tr(weekType.label);
    final paletteIdx = (course.name.hashCode ^ course.colorValue).abs() %
        t.accentPalette.length;

    double radius = CourseStorage.blockRadiusCache;
    final pad = CourseStorage.blockPadCache;
    final outerMargin = CourseStorage.blockMarginCache;
    final opacity = CourseStorage.blockOpacityCache;
    double borderW = CourseStorage.blockBorderWidthCache;
    bool dashed = CourseStorage.blockBorderDashedCache;
    final dashDensity = CourseStorage.blockDashDensityCache;
    Color borderColor = isDark
        ? Colors.white.withValues(alpha: 0.25)
        : Colors.black.withValues(alpha: 0.30);
    List<BoxShadow>? cardShadows;
    Color surface;
    Color fg;
    Color? nativeAccentBar;

    if (chalk) {
      final fill =
          isDark ? Color.lerp(rawBg, const Color(0xff111b30), .33)! : rawBg;
      surface = fill.withValues(
          alpha: opacity * (dimmed ? 1 - CourseStorage.otherWeeksDimCache : 1));
      fg = Colors.white.withValues(alpha: dimmed ? .60 : 1);
      borderColor = Colors.white.withValues(alpha: dimmed ? .34 : .72);
    } else if (t.style == AppDesignStyle.stompboxGig) {
      radius = 0;
      dashed = false;
      borderW = 2.0;
      borderColor =
          t.isDark ? const Color(0xFFF4F0E4) : DesignTokens.stompboxInk;
      final posterColor = t.accentPalette[paletteIdx];
      surface = dimmed
          ? (t.isDark ? const Color(0xFF2B2A25) : DesignTokens.stompboxSteel)
          : posterColor;
      fg = dimmed
          ? t.inkSecondary
          : (posterColor == DesignTokens.stompboxCobalt
              ? Colors.white
              : DesignTokens.stompboxInk);
      cardShadows = [
        BoxShadow(
          color: borderColor,
          offset: const Offset(2.5, 2.5),
          blurRadius: 0,
        ),
      ];
    } else if (t.style == AppDesignStyle.native) {
      radius = math.max(radius, 15.0);
      dashed = false;
      borderW = 0; // 由 LiquidGlassOpticalSheen 绘制定向镜面高光与细轮廓
      borderColor = t.rimTop;
      nativeAccentBar = dimmed ? t.inkTertiary : rawBg;
      surface = dimmed
          ? (isDark ? const Color(0x70262A35) : const Color(0x78E5ECF5))
          : Color.alphaBlend(
              rawBg.withValues(alpha: isDark ? 0.30 : 0.22),
              isDark ? const Color(0x9E242938) : const Color(0xADFFFFFF),
            );
      fg = dimmed ? t.inkSecondary : t.ink;
      cardShadows = isDark
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ]
          : [
              BoxShadow(
                color: const Color(0xFF0E1B30).withValues(alpha: 0.075),
                blurRadius: 14,
                offset: const Offset(0, 5),
              ),
            ];
    } else if (t.style == AppDesignStyle.evenKeel) {
      radius = math.max(radius, 16.0);
      dashed = false;
      borderW = 0;
      final boldTile =
          TieDyeCourseTile.isBoldContrastTile(paletteIdx, dimmed: dimmed);
      final swatch = TieDyePalette.swatchOf(paletteIdx);
      surface = dimmed ? t.well : swatch.washA;
      fg = dimmed
          ? t.inkSecondary
          : (boldTile ? Colors.white : t.ink);
      cardShadows = [
        BoxShadow(
          color: (boldTile ? swatch.boldPrimary : TieDyePalette.deepIndigo)
              .withValues(alpha: isDark ? 0.32 : (boldTile ? 0.24 : 0.08)),
          blurRadius: boldTile ? 12 : 9,
          offset: const Offset(0, 4),
        ),
      ];
    } else if (t.style == AppDesignStyle.bisqueDrip) {
      radius = math.max(radius, 16.0);
      dashed = false;
      borderW = 0.75;
      borderColor = t.cardStrokeColor;
      final glaze = BisqueGlaze.ofIndex(paletteIdx);
      surface = dimmed ? t.well : glaze.base;
      fg = dimmed ? t.inkSecondary : glaze.onGlaze;
      cardShadows = [
        BoxShadow(
          color: (dimmed ? const Color(0xFF5B4632) : glaze.deep)
              .withValues(alpha: isDark ? 0.34 : 0.22),
          blurRadius: 8,
          offset: const Offset(0, 4),
        ),
      ];
    } else if (t.style == AppDesignStyle.stubClub) {
      radius = 12.0;
      dashed = false;
      borderW = 1.5;
      borderColor = t.cardStrokeColor;
      final swatch = StubClubPalette.swatchOf(paletteIdx);
      surface = dimmed ? t.well : swatch.fill;
      fg = dimmed ? t.inkSecondary : swatch.onFill;
      cardShadows = const []; // Stub Club 规范：零阴影
    } else if (t.style == AppDesignStyle.lilacBento) {
      radius = 16.0;
      dashed = false;
      borderW = 2.0;
      borderColor = t.cardStrokeColor;
      final tileColors = [
        LilacBentoPalette.tomato,
        LilacBentoPalette.lime,
        LilacBentoPalette.lilac,
        LilacBentoPalette.sky,
        LilacBentoPalette.peach,
      ];
      final fill = tileColors[paletteIdx % tileColors.length];
      surface = dimmed ? t.well : fill;
      fg = dimmed
          ? t.inkSecondary
          : LilacBentoPalette.onTile(fill, largeText: true);
      cardShadows = [
        BoxShadow(
          color: t.isDark ? const Color(0xFF07050E) : LilacBentoPalette.ink,
          offset: const Offset(2.5, 3),
          blurRadius: 0,
        ),
      ];
    } else {
      surface = dimmed
          ? otherWeekGrayFor(rawBg, CourseStorage.otherWeeksDimCache, isDark)
          : rawBg;
      final pageBg = context.scaffoldColor;
      final solid = surface.a < 1.0 ? Color.alphaBlend(surface, pageBg) : surface;
      fg = textOnColor(solid);
      if (opacity < 1.0) surface = surface.withValues(alpha: opacity);
    }

    // 2026-10-16（用户：「非本周课程 颜色灰白虚度增加 并且打上多道斜线」）：
    // 非本周课程在底色上再叠一层 **45° 多道斜线**。
    // 注意结构：斜线画在 **padding 之外 + ClipRRect 裁到圆角内**，
    // 且用 `painter`（背景层）而不是 foregroundPainter ⇒ 斜线**在文字下面**，
    // 不会糊住课程名。
    final Widget cardContent = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: CustomPaint(
        painter: dimmed && !chalk
            ? _DiagonalHatchPainter(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : Colors.black.withValues(alpha: 0.07),
                spacing: 7,
                strokeWidth: 1,
              )
            : null,
        child: Padding(
          padding: EdgeInsets.only(
              left: nativeAccentBar != null ? pad + 3 : pad,
              right: pad,
              top: pad,
              bottom: pad > 1 ? pad - 1 : pad),
          // 按**可用高度**决定显示几行：放不下就整条不显示，
          // 而不是画出去被 ClipRRect 硬切（截图里教师名只剩半行 —— 2026-10-26）。
          child: LayoutBuilder(
            builder: (ctx, box) {
              final showBadge = badge != null &&
                  box.maxHeight.isFinite &&
                  box.maxHeight >= 48;
              final availH = (box.maxHeight.isFinite ? box.maxHeight : 240.0) -
                  (showBadge ? 16 : 0);
              final scale = CourseStorage.cardFontScaleCache;
              final gap = chalk ? 5.0 : 1.5;
              final overflow = switch (CourseStorage.cardOverflowCache) {
                'clip' => TextOverflow.clip,
                'fade' => TextOverflow.fade,
                _ => TextOverflow.ellipsis,
              };

              final order = CourseStorage.cardFieldOrderCache;
              final showName = CourseStorage.showNameOnCardCache;
              final showTeacher = course.teacher.isNotEmpty &&
                  CourseStorage.showTeacherOnCardCache;
              final showClassroom = course.classroom.isNotEmpty &&
                  CourseStorage.showClassroomOnCardCache;
              final rendered = <String>[
                for (final key in order)
                  if ((key == 'name' && showName) ||
                      (key == 'teacher' && showTeacher) ||
                      (key == 'classroom' && showClassroom))
                    key,
              ];
              final labels = {
                'name': course.name,
                'classroom': '@${course.classroom}',
                'teacher': course.teacher,
              };
              final whiteStyle = TextStyle(
                fontSize: 12.5 * scale,
                fontWeight: FontWeight.w500,
                height: 1.18,
                color: fg,
                shadows: dimmed
                    ? null
                    : const [Shadow(blurRadius: 2, color: Color(0x37000000))],
              );
              final subStyle = chalk
                  ? whiteStyle
                  : TextStyle(
                      fontSize: AppTheme.fontCaption * scale,
                      color: fg,
                      height: 1.2);
              final styles = {
                'name': chalk
                    ? whiteStyle
                    : TextStyle(
                        fontSize: AppTheme.fontSmall * scale,
                        fontWeight: FontWeight.w700,
                        color: fg,
                        height: 1.25,
                      ),
                'classroom': subStyle,
                'teacher': subStyle,
              };

              final inherited = DefaultTextStyle.of(ctx);
              final lineHeights = <String, List<double>>{};
              for (final key in rendered) {
                final painter = TextPainter(
                  text: TextSpan(
                      text: labels[key],
                      style: inherited.style.merge(styles[key])),
                  maxLines: key == 'name'
                      ? CourseStorage.cardMaxLinesCache
                      : key == 'teacher'
                          ? 1
                          : null,
                  textDirection: Directionality.of(ctx),
                  textHeightBehavior: inherited.textHeightBehavior,
                )..layout(maxWidth: box.maxWidth.isFinite ? box.maxWidth : 180);
                lineHeights[key] = painter
                    .computeLineMetrics()
                    .map((line) => line.height)
                    .toList();
                painter.dispose();
              }
              var nameLines = lineHeights['name']?.length ?? 0;
              var teacherLines = lineHeights['teacher']?.length ?? 0;
              var classroomLines = lineHeights['classroom']?.length ?? 0;

              int linesOf(String key) => switch (key) {
                    'name' => nameLines,
                    'classroom' => classroomLines,
                    _ => teacherLines,
                  };

              double usedHeight() {
                var total = 0.0;
                var first = true;
                for (final key in rendered) {
                  final lines = linesOf(key);
                  if (lines <= 0) continue;
                  if (!first) total += gap;
                  total += lineHeights[key]!
                      .take(lines)
                      .fold<double>(0, (a, b) => a + b);
                  first = false;
                }
                return total;
              }

              // 保留顺序与展示顺序分开。字段缺失时，只压缩实际存在的字段。
              final classroomFirst = CourseStorage.classroomFirstOnCardCache;
              while (usedHeight() > availH) {
                if (teacherLines > 0) {
                  teacherLines = 0;
                } else if (classroomFirst &&
                    nameLines > 0 &&
                    classroomLines > 0) {
                  nameLines--;
                } else if (!classroomFirst &&
                    classroomLines > 0 &&
                    nameLines > 0) {
                  classroomLines--;
                } else if (nameLines > 0) {
                  nameLines--;
                } else if (classroomLines > 0) {
                  classroomLines--;
                } else {
                  break;
                }
              }

              final children = <Widget>[];
              for (final key in rendered) {
                final lines = linesOf(key);
                if (lines <= 0) continue;
                if (children.isNotEmpty) {
                  children.add(SizedBox(height: gap));
                }
                children.add(Text(
                  labels[key]!,
                  style: styles[key],
                  maxLines: lines,
                  overflow: overflow,
                  textScaler: TextScaler.noScaling,
                ));
              }

              if (showBadge) {
                children.add(const Spacer());
                children.add(Center(
                    child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Container(
                    height: 14,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      color: fg.withValues(alpha: .16),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Text(badge,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(fontSize: 8.5, height: 1, color: fg)),
                  ),
                )));
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: showBadge ? MainAxisSize.max : MainAxisSize.min,
                children: children,
              );
            },
          ),
        ),
      ),
    );

    Widget card = !chalk && t.isNativeGlass
        ? SizedBox.expand(
            child: LiquidGlassOpticalSheen(
              borderRadius: radius,
              tint: surface,
              isDark: isDark,
              shadows: cardShadows,
              child: cardContent,
            ),
          )
        : !chalk && t.isNativeChrome
        ? SizedBox.expand(
            child: LiquidChromeSurface(
              borderRadius: radius,
              tint: dimmed ? null : rawBg,
              child: cardContent,
            ),
          )
        : (!chalk && t.style == AppDesignStyle.evenKeel
            ? SizedBox.expand(
                child: TieDyeCourseTile(
                  radius: radius,
                  paletteIndex: paletteIdx,
                  dimmed: dimmed,
                  isDark: isDark,
                  shadows: cardShadows,
                  child: cardContent,
                ),
              )
            : Container(
                width: double.infinity,
                height: double.infinity,
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(radius),
                  border: (borderW > 0 && !dashed)
                      ? Border.all(color: borderColor, width: borderW)
                      : null,
                  boxShadow: cardShadows,
                ),
                child: cardContent,
              ));

    // 虚线边框（v1.3.0 真正实现 —— 此前只是个没生效的占位选项）：
    // 实线太规矩，虚线更"轻"。用 PathMetric 按段长/间隔自绘，密度越大段越短、越密。
    if (borderW > 0 && dashed) {
      card = CustomPaint(
        foregroundPainter: _DashedRoundedBorderPainter(
          color: borderColor,
          strokeWidth: borderW,
          radius: radius,
          dashLength: 4.0 / dashDensity,
          gapLength: 3.0 / dashDensity,
        ),
        child: card,
      );
    }

    if (nativeAccentBar != null) {
      card = Stack(
        fit: StackFit.expand,
        children: [
          card,
          Positioned(
            left: 3,
            top: 8,
            bottom: 8,
            child: Container(
              width: 2.5,
              decoration: BoxDecoration(
                color: nativeAccentBar,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
        ],
      );
    }

    final stompCardOff = !chalk && (t.style == AppDesignStyle.stompboxGig ||
            t.style == AppDesignStyle.lilacBento)
        ? 2.5
        : 0.0;
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        margin: EdgeInsets.fromLTRB(
          outerMargin,
          outerMargin,
          outerMargin + stompCardOff,
          outerMargin + stompCardOff,
        ),
        child: card,
      ),
    );
  }
}

/// 非本周课程的斜线纹理画笔（2026-10-16）。
///
/// 在课程卡底色之上铺一层等距 **45° 斜线**（左下 → 右上，即 `///` 方向），
/// 把「非本周课程」和本周课程一眼分开 —— 用户要求「打上多道斜线」。
///
/// 只管画线、不管裁剪：调用方在外面套 `ClipRRect(圆角)`，把线裁在卡片圆角内。
class _DiagonalHatchPainter extends CustomPainter {
  const _DiagonalHatchPainter({
    required this.color,
    this.spacing = 7,
    this.strokeWidth = 1,
  });

  final Color color;

  /// 相邻两条斜线的**水平**间距（越小越密）。
  final double spacing;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt
      ..style = PaintingStyle.stroke;
    final gap = spacing.clamp(2.0, 40.0);
    // 起点从 -height 开始，斜线才能把整块（含左上角）铺满。
    for (double x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DiagonalHatchPainter old) =>
      old.color != color ||
      old.spacing != spacing ||
      old.strokeWidth != strokeWidth;
}

/// 虚线圆角边框画笔（v1.3.0）。
///
/// 做法：把圆角矩形路径按「段长 + 间隔」切成一段段画 —— 这是 Flutter 里
/// 画虚线边框的标准做法（`Path.computeMetrics()` + `extractPath`），
/// 与掌上徐工的 `course_card.dart` 同一思路（实现独立重写，未复制其代码）。
class _DashedRoundedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double radius;
  final double dashLength;
  final double gapLength;

  const _DashedRoundedBorderPainter({
    required this.color,
    required this.strokeWidth,
    required this.radius,
    required this.dashLength,
    required this.gapLength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final inset = strokeWidth / 2;
    final w = math.max(size.width - strokeWidth, 1.0);
    final h = math.max(size.height - strokeWidth, 1.0);
    final rect = Rect.fromLTWH(inset, inset, w, h);
    final r = radius.clamp(0.0, math.min(w, h) / 2);
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    final dash = dashLength.clamp(1.0, 24.0);
    final gap = gapLength.clamp(1.0, 24.0);
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        final next = math.min(dist + dash, metric.length);
        canvas.drawPath(metric.extractPath(dist, next), paint);
        dist = next + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRoundedBorderPainter old) =>
      old.color != color ||
      old.strokeWidth != strokeWidth ||
      old.radius != radius ||
      old.dashLength != dashLength ||
      old.gapLength != gapLength;
}

/// 冲突格（v1.6.0）：同一时段排了多门课时的格子。
///
/// 显示策略（仿掌上徐工）：格子内**轮播**这几门课 —— 顶部一条细进度条做
/// 「当前门停留倒计时」（3 秒走满即切下一门、循环），底部小圆点标明共几门、
/// 当前是第几个。点击整格 → 打开冲突解决弹窗（选保留哪门 / 都保留）。
class ConflictCell extends StatefulWidget {
  const ConflictCell({
    super.key,
    required this.courses,
    required this.startIdxs,
    required this.endIdxs,
    required this.groupStartIdx,
    required this.rowHeight,
    required this.dividerHeight,
    required this.selectedWeek,
    required this.onOpenDetailOf,
    required this.onResolve,
    this.animate = true,
  });

  /// 该时段重叠的课程（>=2 门，可能混合「教务 + 手动」两种来源）。
  final List<Course> courses;

  /// 与 [courses] 一一对齐的各门起始/结束网格索引（0-based，对应节次块）。
  final List<int> startIdxs;
  final List<int> endIdxs;

  /// 本组起始网格索引：用于把某门课的偏移换算成相对组容器的 top。
  final int groupStartIdx;

  /// 行高与分隔线宽（与外层网格一致），用于按各门自己的节次算卡片高度。
  final double rowHeight;
  final double dividerHeight;

  final int selectedWeek;

  /// 点击卡片 → 看**当前轮播到的这门**的详情。
  ///
  /// 🔴 2026-11-04 审查 P1：原来这里是无参 `VoidCallback`，调用点传的是
  ///    `() => onOpenDetail(cellCourses.first)` —— 而卡片每 3 秒轮播一门，
  ///    用户看到的是 B 的课名和教室，点开却是 A 的详情；若接着在详情里
  ///    点「删除」，删的是 A。必须把轮播到的那门传出去。
  final void Function(Course course) onOpenDetailOf;

  /// 长按卡片 → 打开冲突解决弹窗。
  final VoidCallback? onResolve;
  final bool animate;

  @override
  State<ConflictCell> createState() => _ConflictCellState();
}

class _ConflictCellState extends State<ConflictCell>
    with SingleTickerProviderStateMixin {
  /// 轮播周期：3 秒一门（与掌上徐工一致）。
  static const _period = Duration(seconds: 3);

  /// 进度条动画（只负责"当前门还剩多久"的视觉）。
  late final AnimationController _tick =
      AnimationController(vsync: this, duration: _period);

  /// 🔴 v1.6.3：切换改由 **Timer 驱动**。
  ///    此前靠 `_tick.value < 0.01`（repeat 回绕的瞬间）来切换 —— 在低帧率
  ///    设备上每帧增量 > 0.01，会整帧跳过这个窗口，导致"倒计时不动、也不切课"
  ///    （用户报告：冲突倒计时无效、无反应）。Timer 不受帧率影响，可靠。
  Timer? _timer;
  int _i = 0;

  @override
  void initState() {
    super.initState();
    final tick = _tick;
    if (widget.animate) {
      tick.forward();
      _startTimer();
    }
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_period, (_) {
      if (!mounted) return;
      if (widget.courses.isEmpty) return;
      // 🔴 2026-11-04 审查 P2：`IndexedStack` 会把已访问过的页全部留在树里，
      //    只是不绘制。定时器照样每 3 秒 setState → 整棵不可见子树重排重布局，
      //    在后台白耗电。`TickerMode` 只停 Ticker（动画），停不了 `Timer`，
      //    所以这里主动查一次：页面不在前台就跳过这一拍（定时器保留，
      //    回到前台后自然接着轮播）。
      if (!TickerMode.of(context)) return;
      setState(() => _i = (_i + 1) % widget.courses.length);
      _tick.forward(from: 0); // 进度条重置，与下一次切换对齐
    });
  }

  /// 🔴 v1.0.9：组内的课被删掉后（用户在冲突弹窗里删一门），State 会被复用，
  ///    `_i` 可能已经越界 → 下一帧 build 直接抛
  ///    `RangeError (index): Invalid value: Not in inclusive range 0..1`。
  ///    这是子智能体审查抓到的 P0：3 门删成 2 门时必崩。
  @override
  void didUpdateWidget(covariant ConflictCell old) {
    super.didUpdateWidget(old);
    if (widget.courses.isEmpty) {
      _i = 0;
      return;
    }
    if (_i >= widget.courses.length) _i = 0;
    if (!widget.animate) {
      _timer?.cancel();
      _tick.stop();
    } else if (!old.animate || old.courses.length != widget.courses.length) {
      _startTimer();
      _tick.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _tick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.courses.isEmpty) return const SizedBox.shrink();
    // 双保险：即便 didUpdateWidget 尚未跑到，也保证下标不越界。
    final course = widget.courses[_i % widget.courses.length];
    // 🔴 T1：当前门按**自己的**节次算偏移与高度，短课不再被拉到组内最长课的高度。
    final si = (_i < widget.startIdxs.length) ? widget.startIdxs[_i] : widget.groupStartIdx;
    final ei = (_i < widget.endIdxs.length) ? widget.endIdxs[_i] : si;
    final cardTop = (si - widget.groupStartIdx) * (widget.rowHeight + widget.dividerHeight);
    final cardHeight = (ei - si + 1) * widget.rowHeight +
        (ei - si) * widget.dividerHeight;
    // 进度条与圆点：用「卡片底色的加深版」。
    //
    // 🔴 2026-11-04（第二次修正）：上一版用 `textOnColor(卡片底色)` 取对比色 ——
    //    coursePalette 24 色全浅 → textOnColor 一律返回 textPrimaryLight(#1F2937)，
    //    于是在浅色课程卡上画出了一条**近黑色**的进度条，用户反馈
    //    「冲突加载进度条也是黑的」（2026-11-04 m18409 #2）。
    //    改成叠 32% 黑：同色相、深一档，看得清但不抢眼。
    final cardBase = courseColorFor(
        course.colorValue, CourseStorage.schemeCache,
        chalk: CourseStorage.chalkCardsCache);
    final trackFg =
        Color.alphaBlend(Colors.black.withValues(alpha: 0.32), cardBase);
    return Stack(
      children: [
        Positioned(
          top: cardTop,
          left: 0,
          right: 0,
          height: cardHeight,
          child: CourseCardWidget(
            course: course,
            // v1.0.9：点击看详情、长按才解决冲突 —— 此前整格都是「解决冲突」，
            // 用户想看是什么课，却直接拿到删除入口。
            // 2026-11-04：把**轮播到的那门**传出去，不再恒为 first。
            onTap: () => widget.onOpenDetailOf(course),
            onLongPress: widget.onResolve,
            dimmed: widget.selectedWeek < 1 ||
                !course.isActiveOnWeek(widget.selectedWeek),
          ),
        ),
        // 顶部倒计时进度条（当前门的剩余停留时间）
        //
        // 🔴 2026-11-04 审查 P2：原来写死纯白。课程卡底色来自
        //    `coursePalette`（24 色**全浅**），白条叠在浅色卡上对比度约
        //    1.1:1，几乎看不见 —— 用户只觉得「冲突格在闪但不知道为什么」。
        //    改按卡片实际底色的对比色绘制。
        if (widget.animate)
          Positioned(
          top: cardTop,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _tick,
              builder: (_, __) => LinearProgressIndicator(
                value: _tick.value,
                minHeight: 3,
                backgroundColor: trackFg.withValues(alpha: 0.25),
                valueColor: AlwaysStoppedAnimation<Color>(
                    trackFg.withValues(alpha: 0.95)),
              ),
            ),
          ),
        ),
        // 底部指示点：共几门、当前第几个。
        // 🔴 跟随当前门卡片自身底部定位，不再贴组容器底部 —— 短课时圆点
        //    不能悬空落到长课的末节，否则观感上像短课被拉成了三节高。
        Positioned(
          left: 0,
          right: 0,
          top: cardTop + cardHeight - 12,
          child: IgnorePointer(
            // 🔴 2026-11-04 审查 P2：每颗圆点占 6+2×2 = 10px，而格子可用宽度
            //    约 45px（360dp 屏、默认 48 时间列）→ **7 门及以上必然
            //    RenderFlex overflow**，冲突格本身允许任意门数。
            //    超过 5 门时改成「3/7」文字，宽高都受控。
            child: widget.courses.length > 5
                ? Center(
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: trackFg.withValues(alpha: 0.22),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${_i + 1}/${widget.courses.length}',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                            fontSize: 9,
                            height: 1.1,
                            fontWeight: FontWeight.w600,
                            color: trackFg),
                      ),
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (int i = 0; i < widget.courses.length; i++)
                        Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: i == _i
                                ? trackFg
                                : trackFg.withValues(alpha: 0.45),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
