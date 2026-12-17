import 'package:xiyuan_pocket/pages/home/home_cards.dart';
import 'package:xiyuan_pocket/pages/todo_calendar_page.dart';
import 'dart:typed_data';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:xiyuan_pocket/models/gomoku.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/course_table.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/course/lesson_overview.dart';
import 'package:xiyuan_pocket/pages/local_data_page.dart';
import 'package:xiyuan_pocket/pages/tools/notebook_archive.dart';
import 'package:xiyuan_pocket/pages/tools/xyl_calendar_page.dart';
import 'package:xiyuan_pocket/services/notebook_store.dart';
import 'package:xiyuan_pocket/services/brief_prefs.dart';
import 'package:xiyuan_pocket/services/study_agenda.dart';
import 'package:xiyuan_pocket/services/classroom_window.dart';
import 'package:xiyuan_pocket/services/course_link.dart';
import 'package:xiyuan_pocket/services/game_score.dart';
import 'package:xiyuan_pocket/services/todo_transfer.dart';
import 'package:xiyuan_pocket/services/settings_index.dart';
import 'package:xiyuan_pocket/services/campus/empty_classroom_fetcher.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/gomoku_replay.dart';
import 'package:xiyuan_pocket/widgets/game_feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({'user_username': 'one'}));
  final monday = DateTime(2026, 9, 7);
  const course = Course(
      id: 'a',
      name: '复变函数',
      teacher: '王老师',
      weekday: 1,
      startSlot: 1,
      endSlot: 2,
      colorValue: 1,
      weeks: '1-8周',
      exceptions: [11]);
  final todo = Todo(
      id: '1',
      title: '借书',
      date: monday,
      steps: const ['预约'],
      checked: const [0]);
  test('历史文本最多五份，备份隔离回收站，导入保留本地同编号', () async {
    var note = (await NotebookStore.save('内容', title: '第一篇')).single;
    for (int i = 0; i < 7; i++) {
      note = (await NotebookStore.save('修改$i', title: '第一篇', existing: note))
          .single;
    }
    expect(note.history, hasLength(5));
    expect(note.history.first.body, '修改5');
    final data =
        NotebookStore.decodeBackup(utf8.encode(NotebookStore.backup([note])));
    expect(data.single.history, isEmpty);
    await NotebookStore.batch([note]);
    expect(await NotebookStore.merge(data), 0);
    expect(await NotebookStore.read(), isEmpty);
    final hidden = (await NotebookStore.hidden()).single;
    await NotebookStore.batch([hidden]);
    await NotebookStore.batch([hidden], purge: true);
    expect((await NotebookStore.read()).single.history, hasLength(5));
    expect(() => NotebookStore.decodeBackup(utf8.encode('{"notes":[]}')),
        throwsFormatException);
  });
  test('导入待办使用复合键去重，跳过自动生成项和损坏备份', () async {
    final repo = TodoRepository.instance;
    final raw = TodoTransfer.encode([
      todo,
      todo.copyWith(date: monday.add(const Duration(days: 1))),
      Todo(id: 'course_A', title: '课', date: monday),
      Todo(id: 'chaoxing_v3|A', title: '作业', date: monday)
    ]);
    final rows = TodoTransfer.decode(utf8.encode(raw));
    expect(rows, hasLength(2));
    await repo.mergeMissing([todo.copyWith(title: '本地修改')]);
    expect(await repo.mergeMissing(rows), 1);
    expect(await repo.mergeMissing(rows), 0);
    final stored = await repo.getAll();
    expect(stored.where((t) => t.title == '本地修改'), hasLength(1));
    expect(stored.last.steps, ['预约']);
    expect(
        () => TodoTransfer.decode(
            utf8.encode(raw.replaceAll('2026-09-', 'invalid-'))),
        throwsFormatException);
  });
  test('课程关联区分老师和课表，兼容旧记录，跳过单次停课', () {
    final table = CourseTable(
        id: 'term',
        name: '测试',
        createdAt: monday,
        semesterStart: monday,
        courses: [course]);
    final ref = CourseLink.forLesson(table.id, course);
    expect(ref.matches(course.name, ''), isTrue);
    expect(ref.matches(course.name, CourseLink.forLesson('other', course).key),
        isFalse);
    expect(
        ref.matches(
            course.name,
            CourseLink.forLesson(table.id, course.copyWith(teacher: '许老师'))
                .key),
        isFalse);
    expect(nextLessons(table, course, monday).first.$1, DateTime(2026, 9, 14));
    final link = todo.copyWith(courseRef: ref.key);
    expect(Todo.fromJson(link.toJson()).courseRef, ref.key);
  });
  test('日程合并课程、考试、待办，不重复显示自动生成课程或已完成任务', () {
    final agenda = StudyAgenda(start: monday, courses: [
      course
    ], todos: [
      todo,
      Todo(id: 'course_2', title: '重复课', date: monday),
      Todo(id: 'done', title: '已完成', completed: true, date: monday)
    ], exams: const [
      {'date': '2026-09-07', 'name': '高数'}
    ]);
    expect(agenda.day(monday), ['考试 · 高数', '待办 · 借书']);
    expect(agenda.day(DateTime(2026, 9, 14)).single, contains('复变函数'));
  });
  test('锡小鹿稍后提醒仅影响当前事项和当前用户，到时恢复', () async {
    final p = await BriefPrefs.load();
    final end = monday.add(const Duration(hours: 1));
    await p.snooze('card', 'a', end);
    expect(p.hidden('card', 'a', monday), isTrue);
    expect(p.hidden('card', 'b', monday), isFalse);
    expect(p.hidden('card', 'a', end), isFalse);
    await p.prefs.setString('user_username', 'two');
    expect((await BriefPrefs.load()).hidden('card', 'a', monday), isFalse);
    await p.restore();
    expect(p.hidden('card', 'a', monday), isFalse);
  });
  test('空教室排除午休、无课、已结束及不连续选择', () {
    const slots = [
      EmptyClassroomSection(index: 3, period: '上午', time: '10:10-10:55'),
      EmptyClassroomSection(index: 4, period: '上午', time: '11:05-11:50'),
      EmptyClassroomSection(index: 5, period: '下午', time: '13:45-14:30')
    ];
    final now = DateTime(2026, 12, 16, 10, 40);
    expect(ClassroomWindow.select(slots, now, 2), [3, 4]);
    expect(ClassroomWindow.select(slots, now, 3), isEmpty);
    expect(ClassroomWindow.select(slots, DateTime(2026, 12, 16, 11), 1), [4]);
    expect(
        ClassroomWindow.select(slots, DateTime(2026, 12, 16, 15), 1), isEmpty);
    expect(ClassroomWindow.describe(slots, {3, 4}, today: now),
        contains('距结束 70 分钟'));
    expect(ClassroomWindow.describe(slots, {4, 5}), isNull);
    expect(ClassroomWindow.describe(slots, {3, 5}), isNull);
  });
  test('设置优先精确匹配，保持同优先级入口顺序，排除未注册功能', () {
    const list = ['外观', '语言', '五子棋', '斗地主'];
    const aliases = {
      '外观': '语言',
      '五子棋': '背景音乐 BGM',
      '斗地主': '背景音乐 BGM',
      '不存在': '语言'
    };
    expect(SettingsIndex.find('语言', list, aliases), ['语言', '外观']);
    expect(SettingsIndex.find(' Bgm ', list, aliases), ['五子棋', '斗地主']);
    expect(SettingsIndex.find('五子棋 音乐', list, aliases), ['五子棋']);
  });
  test('两款游戏配乐及动作音非静音、无削波且能放入原生缓冲区', () {
    for (final key in ['gomoku', 'ddz', ...GameScore.effects.keys]) {
      final bytes = GameScore.pcm(key);
      expect(bytes.length, lessThan(600000));
      final samples = Int16List.view(bytes.buffer);
      expect(samples.any((v) => v.abs() > 1000), isTrue);
      expect(samples.any((v) => v.abs() >= 32767), isFalse);
    }
  });
  testWidgets('仅在对局播放背景音乐，后台、退出停止，回到前台继续', (t) async {
    SharedPreferences.setMockInitialValues(
        {'gomoku_music': true, 'gomoku_volume': .25});
    final log = <MethodCall>[];
    const channel = MethodChannel('wxxy/game_sound');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (c) async {
      log.add(c);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(body: GameFeedback('gomoku', inMatch: true))));
    await t.pumpAndSettle();
    expect(log.single.method, 'clip');
    expect(log.single.arguments['loop'], true);
    expect(log.single.arguments['volume'], .25);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump();
    expect(log.last.method, 'stopMusic');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(log.last.method, 'clip');
    await t.pumpWidget(const SizedBox());
    expect(log.last.method, 'stopMusic');
  });
  Future<void> narrow(WidgetTester t, Widget page, {bool looping = false}) async {
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
            theme: AppTheme.darkTheme,
            home: page,
            builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: const TextScaler.linear(1.35)),
                child: child!))));
    if (looping) {
      await t.pump(const Duration(milliseconds: 300));
    } else {
      await t.pumpAndSettle();
    }
  }

  testWidgets('棋局复盘不影响原来的棋局', (t) async {
    final board = GomokuBoard()
      ..place(6, 6, GomokuBoard.black)
      ..place(8, 8, GomokuBoard.white);
    await narrow(
        t,
        Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => reviewBoard(c, board),
                    child: const Text('查看')))));
    await t.tap(find.text('查看'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byTooltip('上一手'));
    await t.tap(find.byTooltip('上一手'));
    await t.pumpAndSettle();
    expect(find.text('第 1 / 2 手'), findsOneWidget);
    expect(board.history, hasLength(2));
  });
  testWidgets('校历小屏大字可进出月视图并关闭日程', (t) async {
    await narrow(t, const XylCalendarPage(monthly: true));
    await t.tap(find.text('知道了'));
     await t.pumpAndSettle();
    expect(find.text('学期视图'), findsOneWidget);
    await t.ensureVisible(find.text('个人日程'));
    await t.pumpAndSettle();
    await t.tap(find.text('个人日程'));
    await t.pumpAndSettle();
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile).first).value,
        isFalse);
    await t.tap(find.text('学期视图'));
    await t.pumpAndSettle();
    expect(find.text('月视图'), findsOneWidget);
  });
  testWidgets('本机数据页直达回收站，预览不会自动恢复', (t) async {
    final note = (await NotebookStore.save('内容', title: '课程小记')).single;
    await NotebookStore.remove(note);
    await narrow(t, const LocalDataPage());
    await t.tap(find.text('知道了'));
     await t.pumpAndSettle();
    await t.ensureVisible(find.text('回收站'));
    await t.pumpAndSettle();
    await t.tap(find.text('回收站'));
    await t.pumpAndSettle();
    expect(find.byType(NotebookArchive), findsOneWidget);
    await t.tap(find.text('课程小记'));
    await t.pumpAndSettle();
    expect(await NotebookStore.read(), isEmpty);
    await t.tap(find.text('恢复笔记'));
    await t.pumpAndSettle();
    expect((await NotebookStore.read()).single.text, '内容');
  });

  for (final style in AppDesignStyle.values) {
    testWidgets('首页 $style 窄屏概览三个按钮均可触达', (t) async {
      AppTheme.setDesignStyle(style);
      addTearDown(() => AppTheme.setDesignStyle(AppDesignStyle.classic));
      final hits = <String>[];
      await narrow(
          t,
          Scaffold(
              body: HomeTodayOverview(
                  isDark: true,
                  loaded: true,
                  todayCourseCount: 3,
                  todoDone: 1,
                  todoTotal: 3,
                  nextExam: null,
                  onCourses: () => hits.add('课'),
                  onTodos: () => hits.add('待'),
                  onExam: () => hits.add('考'))),
          looping: style == AppDesignStyle.native);
      for (final name in ['查看该周课表', '查看当天待办', '查看考试安排']) {
        await t.tap(find.byTooltip(name));
        // Native 的液态铬会持续循环，直接验证本次点击的实际结果。
        if (style == AppDesignStyle.native) {
          await t.pump(const Duration(milliseconds: 300));
        } else {
          await t.pumpAndSettle();
        }
      }
      expect(hits, ['课', '待', '考']);
    });
  }
  testWidgets('首页选择日期打开待办，保留日期', (t) async {
    await narrow(
        t,
        Scaffold(
            body: Builder(
                builder: (c) => TextButton(
                    onPressed: () => TodoCalendarPage.open(c, date: monday),
                    child: const Text('查看当天')))));
    await t.tap(find.text('查看当天'));
    await t.pumpAndSettle();
    expect(
        t.widget<TodoCalendarPage>(find.byType(TodoCalendarPage)).initialDate,
        monday);
  });
}
