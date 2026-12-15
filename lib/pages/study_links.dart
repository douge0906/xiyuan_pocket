import 'package:flutter/material.dart';
import '../repositories/todo_repository.dart';
import 'add_todo_dialog.dart';
import 'tools/notebook_page.dart';

final todoChanges = ValueNotifier(0);
Future<void> openTodoDraft(BuildContext context,
    {String? course, String? title, DateTime? date, String? note}) async {
  final t = await AddTodoDialog.show(context,
      initialTitle: title ?? course,
      initialDate: date,
      initialDescription: note);
  if (t == null) return;
  final repo = TodoRepository.instance;
  if (t.reminderTime != null) await repo.ensureNotificationPermission();
  await repo.add(t.copyWith(linkedCourse: course));
  todoChanges.value++;
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已加入待办')));
  }
}

Future<void> openNoteDraft(BuildContext context, {String? course}) =>
    openNotebookEditor(context, course: course);
