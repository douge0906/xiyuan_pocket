import '../services/course_storage.dart';
import '../services/app_locale.dart';
import '../services/storage_service.dart';
import 'course_table_home_page.dart';
import 'package:flutter/material.dart';
import '../repositories/todo_repository.dart';
import 'add_todo_dialog.dart';
import 'tools/notebook_page.dart';

final todoChanges = ValueNotifier(0);
Future<void> openTodoDraft(BuildContext context,
    {String? course,
    String courseRef = '',
    String? title,
    DateTime? date,
    String? note,
    ValueChanged<DateTime>? onSaved}) async {
  final account = StorageService.accountRevision.value;
  final t = await AddTodoDialog.show(context,
      initialTitle: title ?? course,
      initialDate: date,
      initialDescription: note);
  if (t == null ||
      !context.mounted ||
      account != StorageService.accountRevision.value) {
    return;
  }
  final repo = TodoRepository.instance;
  if (t.reminderTime != null) await repo.ensureNotificationPermission();
  if (!context.mounted || account != StorageService.accountRevision.value) {
    return;
  }
  await repo.add(t.copyWith(
      linkedCourse: course,
      courseRef:
          t.linkedCourse.isEmpty || course == t.linkedCourse ? courseRef : ''));
  if (account != StorageService.accountRevision.value) return;
  todoChanges.value++;
  if (context.mounted) {
    onSaved?.call(t.date);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.tr('已加入待办'))));
  }
}

Future<void> openNoteDraft(BuildContext context, {String? course}) =>
    openNotebookEditor(context, course: course);

/// 首页概览和校历按相同的学期边界打开所选日期，避免把假期跳到首周。
Future<void> openCourseWeek(BuildContext context, DateTime date) async {
  final epoch = StorageService.accountRevision.value;
  final start = await CourseStorage.loadSemesterStart() ??
      CourseStorage.defaultSemesterStart(DateTime.now());
  if (!context.mounted || epoch != StorageService.accountRevision.value) return;
  final n = date.difference(CourseStorage.mondayOf(start)).inDays;
  if (n < 0 || n >= 7 * CourseStorage.weekCountCache) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('日期不在当前课表范围，请先切换学期')));
    return;
  }
  await Navigator.push(
      context,
      MaterialPageRoute(
          builder: (_) => Scaffold(
              appBar: AppBar(title: Text('第 ${n ~/ 7 + 1} 周')),
              body: CourseTableHomePage(initialDate: date))));
}
