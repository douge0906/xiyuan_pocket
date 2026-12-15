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
    List<Course> original, List<Course> next) async {
  final changes = CourseStorage.changes(original, next);
  if (changes.isEmpty) return false;
  final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
              title: const Row(
                  children: [Expanded(child: Text('核对课表变动')), CloseButton()]),
              content: SingleChildScrollView(child: Text(changes.join('\n\n'))),
              actions: [
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('确认修改'))
              ]));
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
  final chosen = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
          title: const Row(
              children: [Expanded(child: Text('课表历史')), CloseButton()]),
          content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (versions.isEmpty) const Text('课表变动后自动保留最近 8 个课程版本'),
                for (final (i, v) in versions.indexed)
                  ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(v.at),
                      initiallyExpanded: i == 0,
                      subtitle: Text('${v.table.courses.length} 条课程 · 对比当前'),
                      children: [
                        Text(
                            CourseStorage.changes(v.table.courses, snap.courses)
                                .join('\n')),
                        TextButton(
                            onPressed: () => Navigator.pop(ctx, i),
                            child: const Text('恢复这个版本'))
                      ])
              ])))));
  if (chosen == null || !context.mounted) return false;
  return applySchedule(
      context, snap.id, snap.courses, versions[chosen].table.courses);
}

Future<void> courseActions(BuildContext context, Course course, int week,
    int day, Future<void> Function() reload) async {
  final target = CampusMapPage.classroomTarget(course.classroom);
  final snap = await CourseStorage.activeTable();
  if (!context.mounted) return;
  final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
              title: Row(children: [
                Expanded(child: Text(course.name)),
                const CloseButton()
              ]),
              children: [
                for (final label in [
                  if (course.occursOn(day, week)) ...['仅本次调课', '仅本次停课'],
                  '临时加课',
                  if (target != null) '教室地图',
                  '添加待办',
                  '查看教材',
                  '查找资料',
                  '添加考试',
                  '课程笔记',
                  '课表历史'
                ])
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, label),
                      child: Text(label))
              ]));
  if (choice == null || !context.mounted) return;
  void open(Widget w) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => w));
  final name = course.name;
  switch (choice) {
    case '教室地图':
      open(CampusMapPage(initialBuilding: target!));
    case '添加待办':
      await openTodoDraft(context, course: name);
    case '查看教材':
      open(TextbookPage(courseName: name));
    case '查找资料':
      open(ResourceCenterPage(courseName: name));
    case '添加考试':
      open(ExamQueryPage(courseName: name));
    case '课程笔记':
      await openNoteDraft(context, course: name);
    case '课表历史':
      if (await courseHistory(context)) await reload();
    default:
      final old = snap.courses;
      final i = old.indexWhere(
          (c) => c.id == course.id && c.name == name && c.occursOn(day, week));
      if (i < 0 && choice != '临时加课') return;
      Future<void> commit(Course? replacement) async {
        if (!context.mounted) return;
        final next = [...old];
        if (choice != '临时加课') {
          next[i] = old[i]
              .copyWith(exceptions: [...old[i].exceptions, week * 10 + day]);
        }
        if (replacement != null) {
          next.add(replacement.copyWith(
              weeks: '$week',
              weekType: CourseWeekType.every,
              pattern: CoursePattern.fixed,
              weekday: replacement.weekday.clamp(1, 7),
              source: CourseSource.manual,
              exceptions: const []));
        }
        if (await applySchedule(context, snap.id, old, next)) await reload();
      }
      if (choice == '仅本次停课') {
        await commit(null);
        return;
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
