import 'package:flutter/material.dart';

import '../services/app_locale.dart';
import '../services/course_storage.dart';
import '../theme/app_theme.dart';
import 'lilac_bento_chrome.dart';
import 'liquid_chrome.dart';
import 'stub_club_chrome.dart';
import 'tie_dye_patchwork.dart';
import 'course_date_picker.dart';
import 'course_background.dart';
import 'course_display_scope.dart';

/// 按课表实际绘制的底色计算日期、节次和导航栏的文字颜色。
Color? courseBackgroundInk(BuildContext context) {
  final display = CourseDisplayScope.of(context);
  final bg = display.backgroundColor;
  if (bg == null || CourseBackground.imageFor(display) != null) return null;
  return CourseBackground.inkFor(
      CourseBackground.displayColor(context, Color(bg)));
}

/// 课表页表头：周次选择 + 一周日期行（v2.3.1 自 course_table_home_page 拆出）。
///
/// 2026-11-04 审查 P3：删掉死常量 `kCourseTimeColWidth`（48.0）——
/// 全仓只有它自己的定义和一句历史注释引用它，真正生效的是下面的
/// [display.activeTimeColWidth]。留着会让人以为改常量能调列宽。

/// 运行时的时间列宽：设置里开了「隐藏节次时间」就归零（2026-10-13）；
/// 否则读「课表布局 → 时间列宽度」滑杆（v1.6.4，默认 48）。
double get activeTimeColWidth => CourseStorage.display.activeTimeColWidth;
const List<String> courseDayLabels = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

class CourseDayHeader extends StatelessWidget {
  final int selectedWeek;
  final int todayWeekday;
  final DateTime semesterStart;
  final ValueChanged<DateTime> onSemesterStartChanged;
  final ValueChanged<int> onWeekChanged;
  final bool isDark;
  final bool preview;
  final bool weekInHeader;
  final bool isCurrentWeek;

  const CourseDayHeader({
    super.key,
    required this.selectedWeek,
    required this.todayWeekday,
    required this.semesterStart,
    required this.onSemesterStartChanged,
    required this.onWeekChanged,
    required this.isDark,
    this.preview = false,
    this.weekInHeader = false,
    this.isCurrentWeek = true,
  });

  @override
  Widget build(BuildContext context) {
    final display = CourseDisplayScope.of(context);
    // 直接由开学日期正向推算第 N 周的周一，避免「今天回推」跨学期错乱（9.7 bug 修复）
    final firstDay =
        display.firstVisibleDay(semesterStart, selectedWeek, todayWeekday);
    if (display.compactHeader) {
      return _simpleDates(context, firstDay);
    }
    final t = context.tokens;
    final isStomp = t.style == AppDesignStyle.stompboxGig;
    final surfaceColor = t.style.isClassic ? context.cardColor : t.canvas;
    // 日期栏透出全屏背景（非经典风格下直接透出各自画布/Native 雾光）
    final hasFullBg = !t.style.isClassic ||
        display.backgroundImage.isNotEmpty ||
        display.backgroundColor != null;
    // 🔴 2026-11-04 审查 P1：设置里开启「隐藏节次时间」后 `display.activeTimeColWidth`
    //    变成 0.0，而「第 N 周 ▾」原本正好放在这个宽度为 0 的盒子里 ——
    //    命中区归零、再也点不到。而 `_pickWeek` 里的「调整」按钮是 App 内
    //    **唯一**能改开学日期的入口（另一个调用者只由它触发）。用户一旦打开
    //    这个开关又没记住路径，就永远无法纠正开学日期。
    //    现在：时间列隐藏时把周次按钮浮到日期栏左上角（44 宽、带底色），
    //    不占布局空间，也不会与下面的网格错位。
    final thumbWidth = display.activeTimeColWidth;
    final floatingWeek = thumbWidth <= 0 && !weekInHeader;

    final ink = courseBackgroundInk(context);
    final accent = ink ?? (t.style.isClassic ? context.actionColor : t.accent);

    final row = Row(
      children: [
        if (thumbWidth > 0)
          SizedBox(
            width: thumbWidth,
            child: weekInHeader
                ? InkWell(
                    onTap: preview ? null : () => pickWeek(context),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                            display.hideDateRow
                                ? S.tr('节次')
                                : S.trArgs('{n}月', {'n': firstDay.month}),
                            style: TextStyle(
                              fontSize: AppTheme.fontSmall,
                              fontWeight: FontWeight.w600,
                              color: ink ?? t.inkSecondary,
                            )),
                      ),
                    ),
                  )
                : _weekButton(context),
          ),
        for (int i = 0; i < 7; i++)
          Expanded(
            child: Builder(builder: (context) {
              final weekday = display.weekdayAt(i, todayWeekday);
              final isToday = weekday == todayWeekday &&
                  isCurrentWeek &&
                  (!t.isAiry || display.highlightToday);
              final showTodayBg = isToday && display.highlightToday;
              final Color dayTextColor;
              final Color dateTextColor;
              BoxDecoration? cellDecor;

              if (showTodayBg && t.isAiry) {
                cellDecor = BoxDecoration(
                  color: t.ctaFill,
                  borderRadius: AppTheme.radiusMdAll,
                );
                dayTextColor = t.ctaForeground;
                dateTextColor = t.ctaForeground;
              } else if (showTodayBg && isStomp) {
                cellDecor = BoxDecoration(
                  color: t.isDark
                      ? DesignTokens.stompboxYellow
                      : DesignTokens.stompboxInk,
                );
                dayTextColor = t.isDark
                    ? DesignTokens.stompboxInk
                    : DesignTokens.stompboxYellow;
                dateTextColor = dayTextColor.withValues(alpha: 0.88);
              } else if (showTodayBg && t.style == AppDesignStyle.evenKeel) {
                cellDecor = BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      TieDyePalette.indigo,
                      TieDyePalette.magenta,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: TieDyePalette.magenta.withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
                );
                dayTextColor = Colors.white;
                dateTextColor = Colors.white.withValues(alpha: 0.88);
              } else if (showTodayBg && t.style == AppDesignStyle.bisqueDrip) {
                cellDecor = BoxDecoration(
                  color: DesignTokens.bisquePersimmon,
                  borderRadius: BorderRadius.circular(16),
                );
                dayTextColor = DesignTokens.bisqueCream;
                dateTextColor =
                    DesignTokens.bisqueCream.withValues(alpha: 0.85);
              } else if (showTodayBg && t.style == AppDesignStyle.stubClub) {
                cellDecor = BoxDecoration(
                  color: StubClubPalette.tomato,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.cardStrokeColor, width: 1.5),
                );
                dayTextColor = StubClubPalette.canvas;
                dateTextColor = StubClubPalette.canvas.withValues(alpha: 0.85);
              } else if (showTodayBg && t.style == AppDesignStyle.lilacBento) {
                cellDecor = BoxDecoration(
                  color: LilacBentoPalette.lime,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: t.cardStrokeColor, width: 2.0),
                );
                dayTextColor = LilacBentoPalette.ink;
                dateTextColor = LilacBentoPalette.ink.withValues(alpha: 0.82);
              } else if (showTodayBg && t.isNativeChrome) {
                cellDecor = null;
                dayTextColor = LiquidChromePalette.rimBright;
                dateTextColor =
                    LiquidChromePalette.rimBright.withValues(alpha: 0.84);
              } else {
                cellDecor = BoxDecoration(
                  color: showTodayBg
                      ? context.actionColor.withValues(alpha: 0.05)
                      : Colors.transparent,
                );
                dayTextColor = isToday ? accent : (ink ?? t.inkSecondary);
                dateTextColor = isToday
                    ? accent.withValues(alpha: .9)
                    : (ink?.withValues(alpha: .82) ?? t.inkSecondary);
              }

              final dayColumn = FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      S.tr(courseDayLabels[weekday - 1]),
                      style: TextStyle(
                        fontSize: t.isAiry ? 12.5 : AppTheme.fontBody,
                        height: 1.1,
                        fontWeight: isToday
                            ? (isStomp ? FontWeight.w900 : FontWeight.bold)
                            : FontWeight.w500,
                        color: dayTextColor,
                      ),
                    ),
                    if (!display.hideDateRow) ...[
                      const SizedBox(height: 1),
                      Text(
                        '${firstDay.add(Duration(days: i)).month}/${firstDay.add(Duration(days: i)).day}',
                        style: TextStyle(
                          fontSize: AppTheme.fontCaption,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: dateTextColor,
                        ),
                      ),
                    ],
                  ],
                ),
              );

              if (showTodayBg && t.isNativeChrome) {
                return Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                  child: LiquidChromeMetalBox(
                    tone: LiquidChromeMetalTone.solid,
                    borderRadius: 14,
                    elevated: true,
                    child: dayColumn,
                  ),
                );
              }

              return Container(
                padding:
                    t.isAiry ? const EdgeInsets.symmetric(horizontal: 2) : null,
                margin: t.isAiry
                    ? const EdgeInsets.symmetric(horizontal: 1, vertical: 3)
                    : (!t.style.isClassic && !isStomp && showTodayBg)
                        ? const EdgeInsets.symmetric(horizontal: 2, vertical: 1)
                        : EdgeInsets.zero,
                decoration: cellDecor,
                child: dayColumn,
              );
            }),
          ),
      ],
    );

    return Container(
      // v1.6.4：日期栏高度可调（课表布局滑杆，默认 56）
      height: display.dateRowHeight,
      decoration: BoxDecoration(
        color: hasFullBg ? Colors.transparent : surfaceColor,
        border: Border(
          bottom: BorderSide(
            color: isStomp ? t.cardStrokeColor : context.borderColor,
            width: isStomp ? 2.2 : t.dividerThickness,
          ),
        ),
      ),
      child: floatingWeek
          ? Stack(
              children: [
                row,
                // 时间列隐藏时，周次按钮浮在日期栏左上角：44 宽命中区，
                // 带半透明底色以免与「周一」文字糊在一起。
                Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: 44,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color:
                          surfaceColor.withValues(alpha: hasFullBg ? 0.72 : 1),
                    ),
                    child: _weekButton(context),
                  ),
                ),
              ],
            )
          : row,
    );
  }

  /// 「第 N 周 ▾」按钮（点击打开周次 / 开学日期面板）。
  Widget _simpleDates(BuildContext context, DateTime firstDay) {
    final display = CourseDisplayScope.of(context);
    final ink = courseBackgroundInk(context) ?? context.textPrimary;
    final muted = ink.withValues(alpha: .59);
    final showDate = !display.hideDateRow;
    final anchor = firstDay
        .add(Duration(days: display.columnOf(todayWeekday, todayWeekday)));
    return SizedBox(
        height: display.dateRowHeight,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (display.activeTimeColWidth > 0)
            SizedBox(
                width: display.activeTimeColWidth,
                child: InkWell(
                    onTap: preview ? null : () => pickWeek(context),
                    child: Center(
                        child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                                AppLocale.current == AppLanguage.en
                                    ? '${anchor.month}'
                                    : '${anchor.month}\n月',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.3,
                                    color: ink,
                                    fontWeight: FontWeight.w600)))))),
          for (var i = 0; i < 7; i++)
            Expanded(child: Builder(builder: (context) {
              final date = firstDay.add(Duration(days: i));
              final current = isCurrentWeek &&
                  display.highlightToday &&
                  date.weekday == todayWeekday;
              final label = courseDayLabels[date.weekday - 1];
              final title = AppLocale.current == AppLanguage.en
                  ? S.tr(label)
                  : label.substring(1);
              return Center(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title,
                              style: TextStyle(
                                  fontSize: 12,
                                  height: 1.2,
                                  fontWeight: current
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: current ? ink : muted)),
                          if (showDate) ...[
                            const SizedBox(height: 2),
                            Container(
                                width: 22,
                                height: 22,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: current
                                        ? ink.withValues(alpha: .9)
                                        : null,
                                    borderRadius: BorderRadius.circular(4)),
                                child: Text('${date.day}',
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: current
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: current
                                            ? AppTheme.foregroundOn(ink)
                                            : muted))),
                          ],
                        ],
                      )));
            })),
        ]));
  }

  Widget _weekButton(BuildContext context) {
    final t = context.tokens;
    if (t.isNativeChrome) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: LiquidChromeMetalButton(
          onTap: preview ? null : () => pickWeek(context),
          tone: LiquidChromeMetalTone.silver,
          borderRadius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          elevated: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  S.trArgs('第{n}周', {'n': selectedWeek}),
                  style: TextStyle(
                    fontSize: AppTheme.fontCaption,
                    fontWeight: FontWeight.w700,
                    color: t.ink,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 14,
                color: t.ink,
              ),
            ],
          ),
        ),
      );
    }
    return InkWell(
      onTap: preview ? null : () => pickWeek(context),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              S.trArgs('第{n}周', {'n': selectedWeek}),
              style: TextStyle(
                  fontSize: AppTheme.fontCaption,
                  fontWeight: FontWeight.bold,
                  color: courseBackgroundInk(context) ?? context.actionColor),
              textAlign: TextAlign.center,
            ),
          ),
          if (!preview)
            Icon(Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: courseBackgroundInk(context) ?? context.actionColor),
        ],
      ),
    );
  }

  Widget _weekList(BuildContext context, GlobalKey? selected,
      IndexedWidgetBuilder buildWeek) {
    final count = CourseStorage.weekPageCount(todayWeekday);
    if (selected == null) {
      return ListView.builder(
          shrinkWrap: true, itemCount: count, itemBuilder: buildWeek);
    }
    // 教学周有明确上限。首帧就构建所选周，按实际行高定位，兼容大字和学期末。
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [for (var i = 0; i < count; i++) buildWeek(context, i)],
      ),
    );
  }

  void pickWeek(BuildContext context) {
    final ink = context.textPrimary;
    final sub = context.textSecondary;
    final currentWeek =
        CourseStorage.teachingWeek(DateTime.now(), semesterStart);
    final startStr =
        '${semesterStart.year}-${semesterStart.month.toString().padLeft(2, '0')}-${semesterStart.day.toString().padLeft(2, '0')}';
    final selected = context.tokens.isAiry ? GlobalKey() : null;
    if (selected != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final row = selected.currentContext;
        if (row != null && row.mounted) {
          Scrollable.ensureVisible(row, alignment: .5);
        }
      });
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: context.surfaceColor,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTheme.radiusLg),
          side: BorderSide(color: context.borderColor),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // 标题行 + 右上角 ×（UI 死律：居中 Dialog 必须可关）
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(S.tr('选择周数'),
                          style: TextStyle(
                              fontSize: AppTheme.fontTitle,
                              fontWeight: FontWeight.bold,
                              color: ink)),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(Icons.close_rounded, size: 20, color: sub),
                      tooltip: S.tr('关闭'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  S.tr('点击「调整」可修改开学日期，周次随之变化'),
                  style: TextStyle(fontSize: AppTheme.fontCaption, color: sub),
                ),
                const SizedBox(height: 12),
                // 开学日期卡片
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: context.actionColor.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                    border: Border.all(
                        color: context.actionColor.withValues(alpha: 0.15)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: context.actionColor.withValues(alpha: 0.12),
                          borderRadius:
                              BorderRadius.circular(AppTheme.radiusSm),
                        ),
                        child: Icon(Icons.event_rounded,
                            size: 17, color: context.actionColor),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(S.tr('开学日期（第 1 周周一）'),
                                style: TextStyle(
                                    fontSize: AppTheme.fontSmall,
                                    fontWeight: FontWeight.w600,
                                    color: ink)),
                            const SizedBox(height: 2),
                            Text(
                              startStr,
                              style: TextStyle(
                                  fontSize: AppTheme.fontSmall, color: ink),
                            ),
                          ],
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await showCourseDatePicker(
                            context: ctx,
                            initialDate: semesterStart,
                            firstDate: DateTime(2020, 1, 1),
                            lastDate: DateTime(2035, 12, 31),
                            helpText: S.tr('选择开学日期（用于计算教学周）'),
                          );
                          if (picked != null && ctx.mounted) {
                            onSemesterStartChanged(picked);
                            Navigator.of(ctx).pop();
                          }
                        },
                        icon: const Icon(Icons.edit_calendar_rounded, size: 16),
                        label: Text(S.tr('调整')),
                        style: TextButton.styleFrom(
                            foregroundColor: context.actionColor),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 4),
                Flexible(
                  child: _weekList(
                    ctx,
                    selected,
                    (_, i) {
                      final week = i + 1;
                      final isCurrent = week == currentWeek;
                      final isSelected = week == selectedWeek;
                      // 该周日期范围（周一 ~ 周日）
                      final wm = CourseStorage.firstVisibleDay(
                          semesterStart, week, todayWeekday);
                      final dateText =
                          '${wm.month}/${wm.day} - ${wm.add(const Duration(days: 6)).month}/${wm.add(const Duration(days: 6)).day}';
                      return ListTile(
                        key: isSelected ? selected : null,
                        selected: selected != null && isSelected,
                        dense: true,
                        contentPadding:
                            const EdgeInsets.symmetric(horizontal: 8),
                        leading: isCurrent
                            ? Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Theme.of(ctx).colorScheme.primary,
                                  borderRadius:
                                      BorderRadius.circular(AppTheme.radiusSm),
                                ),
                                child: Text(S.tr('本周'),
                                    style: TextStyle(
                                        fontSize: AppTheme.fontCaption,
                                        color:
                                            Theme.of(ctx).colorScheme.onPrimary,
                                        fontWeight: FontWeight.w600)),
                              )
                            : null,
                        title: Text(
                          week > CourseStorage.weekCountCache
                              ? S.tr('学期末')
                              : S.trArgs('第{n}周', {'n': week}),
                          style: TextStyle(
                            fontSize: AppTheme.fontBody,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            color: isSelected ? context.actionColor : ink,
                          ),
                        ),
                        subtitle: Text(
                          dateText,
                          style: TextStyle(
                              fontSize: AppTheme.fontCaption, color: sub),
                        ),
                        trailing: isSelected
                            ? Icon(Icons.check_circle_rounded,
                                color: context.actionColor, size: 20)
                            : null,
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppTheme.radiusSm)),
                        selectedTileColor:
                            context.actionColor.withValues(alpha: 0.08),
                        onTap: () {
                          onWeekChanged(week);
                          Navigator.of(ctx).pop();
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
