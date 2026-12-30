import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/todo.dart';

void main() {
  final day = DateTime(2026, 12, 31);
  test('重复任务按当天的钟点排序，保留提醒优先与完成位置', () {
    final recurring = Todo(
        id: '1',
        title: '复盘',
        date: DateTime(2026, 11, 1),
        repeatType: 'daily',
        dueAt: DateTime(2026, 11, 1, 20, 15));
    final early = Todo(
        id: '2',
        title: '提交',
        date: day,
        reminderTime: DateTime(2026, 12, 31, 8, 15),
        dueAt: DateTime(2026, 12, 31, 21));
    final done = Todo(
        id: '3',
        title: '晨读',
        date: day,
        dueAt: DateTime(2026, 12, 31, 9),
        completed: true);
    final all = Todo(id: '4', title: '全天', date: day);
    final items = [recurring, all, done, early]
      ..sort((a, b) => a.compareTimeOn(b, day));
    expect(items, [early, done, recurring, all]);
    expect(recurring.dueAt, DateTime(2026, 11, 1, 20, 15));
    expect(early.displayTimeOn(day), early.reminderTime);
  });
  test('跨日作业只在截止日显示钟点，同分钟顺序可复现', () {
    final work = Todo(
        id: '${Todo.learningPrefix}1',
        title: '实验',
        date: day,
        dueAt: DateTime(2027, 1, 2, 15));
    expect(work.displayTimeOn(day), isNull);
    expect(work.displayTimeOn(DateTime(2027, 1, 2)), work.dueAt);
    final first = Todo(
        id: 'a',
        title: '练习',
        date: day,
        dueAt: DateTime(2026, 12, 31, 8, 0, 30));
    final second =
        Todo(id: 'b', title: '练习', date: day, dueAt: DateTime(2026, 12, 31, 8));
    expect(first.compareTimeOn(second, day), isNegative);
    expect(first.compareTimeOn(first, day), 0);
  });
}
