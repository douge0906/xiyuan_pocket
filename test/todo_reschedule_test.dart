import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/add_todo_dialog.dart';
import 'package:xiyuan_pocket/pages/todo_manager_page.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';

void main() {
  final day = DateTime(2026, 12, 31);
  final target = DateTime(2027, 1, 3);
  final done = Todo(
      id: 'created',
      title: '小组讨论',
      date: day,
      dueAt: DateTime(2026, 12, 31, 0, 15),
      reminderTime: DateTime(2026, 12, 30, 23, 55),
      completedDay: Todo.dayKeyOf(day),
      completed: true,
      steps: const ['提纲'],
      checked: const [0],
      extraLeads: const [60]);
  test('归档待办改期后日历、列表与进度一致，跨天提醒同步平移', () {
    final moved = Todo.fromJson(moveTodo(done, target).toJson());
    expect(moved.completed, isTrue);
    expect(moved.isDoneOn(day), isFalse);
    expect(moved.isDoneOn(target), isTrue);
    expect(moved.dueAt, DateTime(2027, 1, 3, 0, 15));
    expect(moved.reminderTime, DateTime(2027, 1, 2, 23, 55));
    expect(moved.extraLeads, done.extraLeads);
    expect(moved.checked, done.checked);
    expect(moved.steps, done.steps);
    final legacy = moveTodo(done.copyWith(clearCompletedDay: true), target);
    expect(legacy.completedDay, isNull);
    expect(legacy.isDoneOn(target), isTrue);
    final pending = moveTodo(
        done.copyWith(completed: false, clearCompletedDay: true), target);
    expect(pending.isDoneOn(target), isFalse);
  });

  test('保留课程、重复和平台作业的独立完成日期', () {
    for (final other in [
      done.copyWith(id: 'course_1'),
      done.copyWith(id: '${Todo.learningPrefix}1'),
      done.copyWith(repeatType: 'daily', completedDates: [done.dayKey])
    ]) {
      expect(other.isManualOneOff, isFalse);
      expect(other.completedDayAfterMove(target), done.dayKey);
      expect(moveTodo(other, target).completedDates, other.completedDates);
    }
  });

  testWidgets('从普通编辑入口改日期同样保留归档状态', (t) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final first = DateTime(now.year, now.month + 1, 1);
    final second = DateTime(first.year, first.month, 2);
    final old = moveTodo(done, first);
    Todo? saved;
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () async {
                      saved = await AddTodoDialog.show(ctx, editTodo: old);
                    },
                    child: const Text('go'))))));
    for (final f in [
      find.text('go'),
      find.byKey(const ValueKey('task-change-date')),
      find.byKey(ValueKey('pick-day-${second.year}-${second.month}-2')),
      find.text('确定'),
      find.widgetWithText(FilledButton, '保存修改')
    ]) {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(saved!.date, second);
    expect(saved!.isDoneOn(second), isTrue);
    expect(saved!.isDoneOn(first), isFalse);
  });
}
