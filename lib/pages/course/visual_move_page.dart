import '../../services/ui_prefs.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/course_model.dart';
import '../../services/course_storage.dart';
import '../../theme/app_theme.dart';
import '../../widgets/course_day_header.dart';
import '../../widgets/course_grid_widgets.dart';
import '../../widgets/style_chrome.dart';
import '../tools/exam_query_page.dart';

/// 这里只做预览。返回选中的单次课后，由原课表页按快照校验并写入。
class VisualMovePage extends StatefulWidget {
  const VisualMovePage(
      {super.key,
      required this.source,
      required this.week,
      required this.day,
      required this.courses,
      required this.blocks,
      required this.monday,
      required this.exams});
  final Course source;
  final int week, day;
  final List<Course> courses;
  final List<CourseBlock> blocks;
  final DateTime monday;
  final List<Map<String, dynamic>> exams;
  @override
  State<VisualMovePage> createState() => _VisualMoveState();
}

class _VisualMoveState extends State<VisualMovePage> {
  late int week = widget.week;
  Course? preview;
  String? message;
  int get length => widget.source.endSlot - widget.source.startSlot + 1;
  DateTime date(int w, int day) =>
      DateUtils.addDaysToDate(widget.monday, 7 * (w - 1) + day - 1);
  String when(int w, int day, int slot) {
    final d = date(w, day);
    final range = length == 1 ? '$slot' : '$slot–${slot + length - 1}';
    return '${d.month} 月 ${d.day} 日 周${'一二三四五六日'[day - 1]} · 第 $range 节';
  }

  void pick(int day, int slot) {
    final c = widget.source;
    setState(() {
      preview = null;
      if (slot + length - 1 > widget.blocks.last.end) {
        message = '这节之后放不下连续 $length 节课，请选更早的节次';
      } else if (week == widget.week &&
          day == widget.day &&
          slot == c.startSlot) {
        message = '这是原位置，请选择其他节次';
      } else {
        message = null;
        preview = c.copyWith(
            id: 'once_${DateTime.now().microsecondsSinceEpoch}',
            weekday: day,
            weeks: '$week',
            startSlot: slot,
            endSlot: slot + length - 1,
            pattern: CoursePattern.fixed,
            weekType: CourseWeekType.every,
            source: CourseSource.manual,
            exceptions: const [],
            moved: const []);
      }
    });
  }

  void shift(int delta) => setState(() {
        week += delta;
        preview = null;
        message = null;
      });
  @override
  Widget build(BuildContext context) {
    final c = widget.source;
    final p = preview;
    final blocks = widget.blocks;
    final exams = WeekExam.forWeek(widget.exams, widget.monday, week)
        .map((e) => e.inGrid(blocks, week))
        .whereType<Course>()
        .toList();
    final rest = [
      for (final row in widget.courses)
        if (row.id == c.id)
          row.copyWith(
              exceptions: [...row.exceptions, widget.week * 10 + widget.day])
        else
          row,
      ...exams
    ];
    final clashes = <String>{
      if (p != null)
        for (final v in rest)
          if (v.occursOn(p.weekday, week) &&
              v.startSlot <= p.endSlot &&
              p.startSlot <= v.endSlot)
            v.name
    };
    final color = context.actionColor;
    final line = CourseStorage.showGridLinesCache
        ? CourseStorage.gridLineWidthCache
        : 0.0;
    final origin = when(widget.week, widget.day, c.startSlot);
    final target = p == null ? null : when(week, p.weekday, p.startSlot);
    return StyledPageScaffold(
        appBar: AppBar(
            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: SafeArea(
            child: Column(children: [
          Row(children: [
            IconButton(
                tooltip: '上一周',
                onPressed: week > 1 ? () => shift(-1) : null,
                icon: const Icon(Icons.chevron_left)),
            Expanded(
                child: Text('第 $week 周 · 选择新的开始节次',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14))),
            IconButton(
                tooltip: '下一周',
                onPressed:
                    week < CourseStorage.weekCountCache ? () => shift(1) : null,
                icon: const Icon(Icons.chevron_right))
          ]),
          Row(children: [
            SizedBox(width: activeTimeColWidth),
            for (var d = 1; d <= 7; d++)
              Expanded(
                  child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                          '周${'一二三四五六日'[d - 1]}\n${date(week, d).month}/${date(week, d).day}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: p?.weekday == d
                                  ? color
                                  : context.textSecondary,
                              fontWeight: FontWeight.w600))))
          ]),
          Expanded(child: LayoutBuilder(builder: (ctx, box) {
            final w = (box.maxWidth - activeTimeColWidth) / 7;
            final h = math.max(48.0,
                (box.maxHeight - (blocks.length - 1) * line) / blocks.length);
            Widget mark(Course item, int day, bool original) {
              final i = blocks.indexWhere((b) => b.start == item.startSlot);
              if (i < 0) return const SizedBox.shrink();
              return Positioned(
                  top: i * (h + line),
                  left: activeTimeColWidth + (day - 1) * w,
                  width: w,
                  height: length * (h + line) - line,
                  child: Container(
                      key: ValueKey(original ? 'move-origin' : 'move-target'),
                      decoration: BoxDecoration(
                          border: Border.all(
                              color: original ? context.textSecondary : color,
                              width: original ? 1 : 2),
                          borderRadius: BorderRadius.circular(10)),
                      child: Opacity(
                          opacity: original ? .32 : .72,
                          child: CourseCardWidget(course: item))));
            }

            return SingleChildScrollView(
                child: SizedBox(
                    height: blocks.length * (h + line) - line,
                    child: Stack(fit: StackFit.expand, children: [
                      IgnorePointer(
                          child: CourseWeekGrid(
                              blocks: blocks,
                              todayWeekday: 7,
                              selectedWeek: week,
                              courses: rest,
                              examIds: {for (final e in exams) e.id},
                              isDark:
                                  Theme.of(ctx).brightness == Brightness.dark,
                              surfaceColor: Theme.of(ctx).colorScheme.surface,
                              useFixedRowHeight: false,
                              animateConflicts: false,
                              activeOnly: true,
                              onOpenAdd: (_, __, ___) {},
                              onOpenDetail: (_) {},
                              onResolveConflict: (_) {})),
                      if (week == widget.week) mark(c, widget.day, true),
                      if (p != null) mark(p, p.weekday, false),
                      for (var day = 1; day <= 7; day++)
                        for (var i = 0; i < blocks.length; i++)
                          Positioned(
                              top: i * (h + line),
                              left: activeTimeColWidth + (day - 1) * w,
                              width: w,
                              height: h,
                              child: Semantics(
                                  button: true,
                                  label: when(week, day, blocks[i].start),
                                  child: GestureDetector(
                                      key: ValueKey(
                                          'move-$day-${blocks[i].start}'),
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => pick(day, blocks[i].start),
                                      child: DecoratedBox(
                                          decoration: BoxDecoration(
                                              border: Border.all(
                                                  color: ctx.borderColor
                                                      .withValues(alpha: .4),
                                                  width: .5)))))),
                    ])));
          })),
          ConstrainedBox(
              constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .32),
              child: SingleChildScrollView(
                  child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                      child: AnimatedSize(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : UiPrefs.dur(const Duration(milliseconds: 160)),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('原课 · $origin',
                                    style: TextStyle(
                                        fontSize: 13,
                                        color: context.textSecondary)),
                                if (target == null)
                                  Text(message ?? '点选课表中的位置预览，仅移动本次课。')
                                else ...[
                                  Text('调至 $target？',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  if (clashes.isNotEmpty)
                                    Text('时间冲突 · ${clashes.join('、')}',
                                        style: TextStyle(
                                            color: context.dangerColor)),
                                  Row(children: [
                                    TextButton(
                                        onPressed: () =>
                                            setState(() => preview = null),
                                        child: const Text('重选')),
                                    const SizedBox(width: 8),
                                    Expanded(
                                        child: FilledButton(
                                            onPressed: () =>
                                                Navigator.pop(context, p),
                                            child: Text(clashes.isEmpty
                                                ? '确认调课'
                                                : '仍然调课')))
                                  ])
                                ]
                              ]))))),
        ])));
  }
}
