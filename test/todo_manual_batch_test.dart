import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repo = TodoRepository.instance;
  final date = DateTime(2027, 1, 15);
  final tasks = [
    for (final i in [1, 2, 3]) Todo(id: 'task-$i', title: '实验 $i', date: date)
  ];
  const key = 'todo_list';
  String saved(List<Todo> list) =>
      jsonEncode(list.map((e) => e.toJson()).toList());
  final raw = saved(tasks);
  setUp(() => SharedPreferences.setMockInitialValues({key: raw}));
  bool current() => true;

  test('写入异常不会阻塞排队项，也不能让后来提交的修改插队', () async {
    final failed = repo.editManual(
        tasks, (_) => throw StateError('failed edit'),
        isCurrent: current);
    final a = tasks.first.copyWith(title: '第二项');
    final second = repo.editManual([tasks.first], (_) => a, isCurrent: current);
    final third = repo
        .editManual([a], (t) => t.copyWith(title: '第三项'), isCurrent: current);
    await expectLater(failed, throwsStateError);
    expect(await second, isTrue);
    expect(await third, isTrue);
    expect((await repo.getAll()).first.title, '第三项');
  });

  test('一次批量写入保留整批操作前的备份，未选中项和顺序不变', () async {
    expect(
        await repo.editManual([tasks[2], tasks[0]],
            (t) => t.copyWith(completed: true, completedDay: t.dayKey),
            isCurrent: current),
        isTrue);
    final list = await repo.getAll();
    expect(list.map((t) => t.id), tasks.map((t) => t.id));
    expect(list.map((t) => t.completed), [true, false, true]);
    expect((await SharedPreferences.getInstance()).getString('todo_list_bak'),
        raw);
    expect(
        await repo.editManual([list.first, list.last], (_) => null,
            isCurrent: current),
        isTrue);
    expect((await repo.getAll()).single.id, tasks[1].id);
    expect((await SharedPreferences.getInstance()).getString('todo_list_bak'),
        saved(list));
  });

  test('排队时更新或删除了其中一项，整批取消，不覆盖新记录', () async {
    final first = repo.editManual([tasks[1]], (t) => t.copyWith(title: '新版本'),
        isCurrent: current);
    final second = repo.editManual(tasks, (_) => null, isCurrent: current);
    expect(await first, isTrue);
    expect(await second, isFalse);
    expect((await repo.getAll()).map((t) => t.title), ['实验 1', '新版本', '实验 3']);
    await repo.delete(tasks[0]);
    expect(
        await repo
            .editManual([tasks[0], tasks[2]], (_) => null, isCurrent: current),
        isFalse);
    expect(await repo.getAll(), hasLength(2));
  });

  test('整批校验范围、账号、复合键和目标类型', () async {
    for (final other in [
      tasks.first.copyWith(repeatType: 'daily'),
      tasks.first.copyWith(id: 'course_1'),
      tasks.first.copyWith(id: '${Todo.learningPrefix}1')
    ]) {
      final rows = [tasks[2], other];
      SharedPreferences.setMockInitialValues({key: saved(rows)});
      expect(await repo.editManual(rows, (_) => null, isCurrent: current),
          isFalse);
      expect(saved(await repo.getAll()), saved(rows));
    }
    SharedPreferences.setMockInitialValues({key: raw});
    var allowed = true;
    expect(
        await repo.editManual(tasks, (t) {
          allowed = false;
          return null;
        }, isCurrent: () => allowed),
        isFalse);
    expect(await repo.editManual(tasks, (_) => null, isCurrent: () => false),
        isFalse);
    expect(
        await repo.editManual([tasks.first, tasks.first], (_) => null,
            isCurrent: current),
        isFalse);
    expect(
        await repo.editManual(tasks, (t) => t.copyWith(repeatType: 'daily'),
            isCurrent: current),
        isFalse);
    expect(
        await repo.editManual(tasks, (t) => t.copyWith(id: 'other'),
            isCurrent: current),
        isFalse);
    expect(saved(await repo.getAll()), raw);
    expect((await SharedPreferences.getInstance()).getString('todo_list_bak'),
        isNull);
  });

  test('损坏数据中复合键重复时不能掩盖其他项已被删除', () async {
    final rows = [tasks.first, tasks.first, tasks[2]];
    SharedPreferences.setMockInitialValues({key: saved(rows)});
    expect(
        await repo.editManual(tasks, (_) => null, isCurrent: current), isFalse);
    expect(saved(await repo.getAll()), saved(rows));
  });

  test('同 id 不同日期不互相覆盖，禁止改期到已占用日期', () async {
    final other = tasks.first
        .copyWith(date: date.add(const Duration(days: 1)), title: '另一日');
    final rows = [...tasks, other];
    SharedPreferences.setMockInitialValues({key: saved(rows)});
    expect(
        await repo.editManual(tasks, (t) => t.copyWith(date: other.date),
            isCurrent: current),
        isFalse);
    expect(saved(await repo.getAll()), saved(rows));
    expect(
        await repo.editManual([tasks.first], (_) => null, isCurrent: current),
        isTrue);
    expect((await repo.getAll()).last.title, '另一日');
  });
}
