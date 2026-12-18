import 'move_mode.dart';
import 'visual_move_page.dart';
import '../../widgets/course_grid_widgets.dart';
import 'lesson_overview.dart';
import '../../theme/app_theme.dart';
import '../../widgets/style_chrome.dart';
import '../../widgets/app_card.dart';
import '../../services/course_link.dart';
import '../tools/notebook_page.dart';
import '../../widgets/action_panel.dart';
import '../../widgets/settings_rows.dart';
import 'package:flutter/material.dart';
import '../../models/course_model.dart';
import '../../services/course_storage.dart';
import '../../services/course_reminder_service.dart';
import '../study_links.dart';
import '../tools/campus_map_page.dart';
import '../tools/textbook_page.dart';
import '../tools/resource_center_page.dart';
import '../tools/exam_query_page.dart';
import 'course_form_sheet.dart';

Future<bool> applySchedule(BuildContext context, String table,
    List<Course> original, List<Course> next,
    {bool confirmed = false, String? title, String? detail}) async {
  final changes = CourseStorage.changes(original, next);
  if (changes.isEmpty) return false;
  final clashes = <String>{};
  for (final c in next.where((n) => !original.any((o) => o.id == n.id))) {
    for (final v in next) {
      if (identical(v, c) ||
          v.startSlot > c.endSlot ||
          v.endSlot < c.startSlot) {
        continue;
      }
      if (c.occursOn(c.weekday, int.tryParse(c.weeks) ?? 0) &&
          v.occursOn(c.weekday, int.tryParse(c.weeks) ?? 0)) {
        clashes.add(v.name);
      }
    }
  }
  final yes = confirmed ||
      true ==
          await showDialog<bool>(
              context: context,
              builder: (ctx) => ActionPanel(
                  title: title ?? '核对课表变动',
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (clashes.isNotEmpty)
                          Text('时间冲突 · ${clashes.join('、')}，请核对后再继续',
                              style: TextStyle(color: ctx.dangerColor)),
                        Text(detail ?? changes.join('\n\n')),
                        const SizedBox(height: 16),
                        FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('确认修改'))
                      ])));
  if (yes != true || !context.mounted) return false;
  final ok =
      await CourseStorage.replaceTableCourses(table, next, expected: original);
  if (ok) {
    await CourseReminderService.rescheduleAll();
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(ok ? '课表已更新，可在课程管理查看历史' : '课表已变更，请刷新再试')));
  }
  return ok;
}

Future<bool> courseHistory(BuildContext context) async {
  final snap = await CourseStorage.activeTable();
  final versions = await CourseStorage.history(snap.id);
  if (!context.mounted) return false;
  final chosen = await Navigator.push<int>(
      context,
      MaterialPageRoute(
          builder: (ctx) => StyledPageScaffold(
              appBar: AppBar(title: const Text('课表历史')),
              body: SafeArea(
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                Text('${snap.name} · 自动保留最近 8 次变更前的课程。展开查看与当前课表的差异，恢复前还会请你核对。',
                    style: TextStyle(color: ctx.textSecondary)),
                if (versions.isEmpty)
                  const Padding(
                      padding: EdgeInsets.symmetric(vertical: 42),
                      child: Center(child: Text('还没有课程变动'))),
                for (final (i, v) in versions.indexed)
                  Builder(builder: (_) {
                    final changes =
                        CourseStorage.changes(snap.courses, v.table.courses);
                    return Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: AppCard(
                            radius: AppTheme.radiusLg,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text(v.at),
                                initiallyExpanded: i == 0,
                                subtitle: Text(
                                    '${v.table.courses.length} 条课程 · ${changes.isEmpty ? '与当前安排一致' : '恢复将有 ${changes.length} 项变化'}'),
                                children: [
                                  for (final line in changes)
                                    Align(
                                        alignment: Alignment.centerLeft,
                                        child: Padding(
                                            padding: const EdgeInsets.only(
                                                bottom: 8),
                                            child: Text(line))),
                                  if (changes.isNotEmpty)
                                    TextButton(
                                        onPressed: () => Navigator.pop(ctx, i),
                                        child: const Text('恢复这个版本'))
                                ])));
                  })
              ])))));
  if (chosen == null || !context.mounted) return false;
  return applySchedule(
      context, snap.id, snap.courses, versions[chosen].table.courses);
}

Future<void> restoreSuspended(BuildContext context, List<Course> group,
    int week, int day, String table, Future<void> Function() reload) async {
  final snap = await CourseStorage.activeTable();
  if (!context.mounted || snap.id != table) return;
  final id = group.length == 1
      ? group.first.id
      : await pickAction(context, '选择要恢复的课程', [
          for (final c in group)
            panelItem('${c.name} · ${c.startSlot}–${c.endSlot} 节',
                Icons.event_available_outlined,
                id: c.id)
        ]);
  if (!context.mounted || id == null) return;
  final row = snap.courses
      .where((c) => c.id == id && c.isSuspended(day, week))
      .firstOrNull;
  if (row == null) return;
  final next = [
    for (final c in snap.courses)
      if (c == row)
        c.copyWith(
            exceptions:
                c.exceptions.where((n) => n != week * 10 + day).toList())
      else
        c
  ];
  final clashes = snap.courses.where((c) =>
      c.occursOn(day, week) &&
      c.startSlot <= row.endSlot &&
      c.endSlot >= row.startSlot);
  final warning =
      clashes.isEmpty ? '' : '\n时间冲突 · ${clashes.map((c) => c.name).join('、')}';
  if (await applySchedule(context, table, snap.courses, next,
      title: '恢复本次课程',
      detail:
          '${row.name}\n第 $week 周 · 周${'一二三四五六日'[day - 1]} · 第 ${row.startSlot}–${row.endSlot} 节$warning')) {
    await reload();
  }
}

Future<void> courseActions(BuildContext context, Course course, int week,
    int day, Future<void> Function() reload,
    {List<CourseBlock> blocks = kDefaultCourseBlocks,
    List<Map<String, dynamic>> exams = const [],
    String? table}) async {
  final target = CampusMapPage.classroomTarget(course.classroom);
  final snap = await CourseStorage.activeTable();
  if (!context.mounted) return;
  if (table != null && table != snap.id) return;
  final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => ActionPanel(
          title: course.name,
          caption: [
            '第 $week 周 · 周${'一二三四五六日'[day - 1]} · ${course.startSlot}–${course.endSlot} 节',
            if (course.classroom.isNotEmpty) course.classroom
          ].join(' · '),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ActionGrid([
              if (course.occursOn(day, week)) ...[
                panelItem('仅本次调课', Icons.edit_calendar_outlined),
                panelItem('仅本次停课', Icons.event_busy_outlined),
              ],
              panelItem('临时加课', Icons.post_add_rounded),
            ]),
            const SettingsSectionLabel('课程工具'),
            ActionGrid([
              if (target != null) panelItem('教室地图', Icons.map_outlined),
              panelItem('课程概览', Icons.dashboard_outlined),
              panelItem('添加待办', Icons.add_task_rounded),
              panelItem('课程笔记', Icons.edit_note_rounded),
              panelItem('查看教材', Icons.menu_book_rounded),
              panelItem('查找资料', Icons.folder_open_outlined),
              panelItem('添加考试', Icons.assignment_outlined),
            ]),
            const SizedBox(height: 8),
            SettingsEntryRow(
                icon: Icons.history_rounded,
                title: '课表历史',
                onTap: () => Navigator.pop(ctx, '课表历史'))
          ])));
  if (choice == null || !context.mounted) return;
  void open(Widget w) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => w));
  final name = course.name;
  final link = CourseLink.forLesson(snap.id, course);
  switch (choice) {
    case '课程概览':
      open(LessonOverview(course));
    case '教室地图':
      open(CampusMapPage(initialBuilding: target!));
    case '添加待办':
      final start = CourseStorage.mondayOf(snap.semesterStart ??
          CourseStorage.defaultSemesterStart(DateTime.now()));
      await openTodoDraft(context,
          course: name,
          courseRef: link.key,
          date: DateUtils.addDaysToDate(start, (week - 1) * 7 + day - 1));
    case '查看教材':
      open(TextbookPage(courseName: name));
    case '查找资料':
      open(ResourceCenterPage(courseName: name));
    case '添加考试':
      open(ExamQueryPage(courseName: name));
    case '课程笔记':
      await openNotebookEditor(context, course: name, courseRef: link.key);
    case '课表历史':
      if (await courseHistory(context)) await reload();
    default:
      final old = snap.courses;
      final i = old.indexWhere(
          (c) => c.id == course.id && c.name == name && c.occursOn(day, week));
      if (i < 0 && choice != '临时加课') return;
      Future<void> commit(Course? replacement, {bool visual = false}) async {
        if (!context.mounted) return;
        final next = [...old];
        if (choice != '临时加课') {
          next[i] = old[i].copyWith(exceptions: [
            ...old[i].exceptions,
            week * 10 + day
          ], moved: [
            ...old[i].moved,
            if (replacement != null) week * 10 + day
          ]);
        }
        if (replacement != null) {
          next.add(replacement.copyWith(
              weeks: visual ? replacement.weeks : '$week',
              weekType: CourseWeekType.every,
              pattern: CoursePattern.fixed,
              weekday: replacement.weekday.clamp(1, 7),
              source: CourseSource.manual,
              exceptions: const [],
              moved: const []));
        }
        if (await applySchedule(context, snap.id, old, next,
            confirmed: visual,
            title: replacement == null ? '仅本次停课' : null,
            detail: replacement == null
                ? '$name\n第 $week 周 · 周${'一二三四五六日'[day - 1]} · 第 ${course.startSlot}–${course.endSlot} 节\n\n停课后保留虚影，点它即可恢复。'
                : null)) {
          await reload();
        }
      }
      if (choice == '仅本次停课') {
        await commit(null);
        return;
      }
      if (choice == '仅本次调课') {
        final mode = await chooseMoveMode(context);
        if (!context.mounted || mode == null) return;
        if (mode == MoveMode.visual) {
          final moved = await Navigator.push<Course>(
              context,
              MaterialPageRoute(
                  builder: (_) => VisualMovePage(
                      source: old[i],
                      week: week,
                      day: day,
                      courses: old,
                      blocks: blocks,
                      exams: exams,
                      monday: CourseStorage.mondayOf(snap.semesterStart ??
                          CourseStorage.defaultSemesterStart(
                              DateTime.now())))));
          if (moved != null) await commit(moved, visual: true);
          return;
        }
      }
      showCourseFormSheet(context,
          course: choice == '临时加课'
              ? null
              : course.copyWith(
                  id: 'once_${DateTime.now().microsecondsSinceEpoch}',
                  pattern: CoursePattern.fixed,
                  weekday: day,
                  weeks: '$week',
                  weekType: CourseWeekType.every,
                  exceptions: const []),
          presetWeek: week,
          presetWeekday: day,
          presetStartSlot: course.startSlot,
          presetEndSlot: course.endSlot,
          onSave: commit,
          onDelete: (_) {});
  }
}
