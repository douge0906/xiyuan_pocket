import 'package:xiyuan_pocket/widgets/game_feedback.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/models/study_models.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/pages/todo_manager_page.dart';
import 'package:xiyuan_pocket/pages/brief_settings_page.dart';
import 'package:xiyuan_pocket/pages/sync_settings_page.dart';
import 'package:xiyuan_pocket/pages/message/inbox_settings.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/daily_updates.dart';
import 'package:xiyuan_pocket/services/inbox_prefs.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/study_store.dart';
import 'package:xiyuan_pocket/services/textbook_storage.dart';
import 'package:xiyuan_pocket/services/notebook_store.dart';
import 'package:xiyuan_pocket/services/sync_policy.dart';
import 'package:xiyuan_pocket/services/brief_prefs.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({'user_username': 'demoA'});
    FlutterSecureStorage.setMockInitialValues({});
  });
  test('切换账号与学期时隔离教材、档案和迟到响应', () async {
    final rev = StorageService.accountRevision.value;
    await StudyStore.save(StudyArchive.unconfigured(notice: 'A'));
    expect(await StudyStore.isFresh(), true);
    final p = await SharedPreferences.getInstance();
    await p.setString(StorageService.scopedKey(p, 'study_archive_at_v1'),
        DateTime.now().subtract(const Duration(hours: 25)).toIso8601String());
    expect(await StudyStore.isFresh(), false);
    await TextbookStorage.saveBooks([
      {'name': 'A'}
    ], year: '2026', term: '3');
    expect(await TextbookStorage.loadBooks(year: '2026', term: '12'), isEmpty);
    await StorageService.saveUserConfig(UserConfig(username: 'demoB'));
    await TextbookStorage.saveBooks([
      {'name': '迟到'}
    ], year: '2026', term: '3', revision: rev);
    expect(await TextbookStorage.loadBooks(year: '2026', term: '3'), isEmpty);
    expect(await StudyStore.load(), isNull);
    expect(await StudyStore.save(StudyArchive.unconfigured(), revision: rev),
        false);
    await StorageService.saveUserConfig(UserConfig(username: 'demoA'));
    expect((await StudyStore.load())?.notice, 'A');
    expect(
        (await TextbookStorage.loadBooks(year: '2026', term: '3'))
            .single['name'],
        'A');
  });
  test('单次停课不影响同周其他日期或下周，教务重拉保留例外', () async {
    const c = Course(
        id: 'x',
        name: '电路',
        weekday: 1,
        startSlot: 1,
        endSlot: 2,
        colorValue: 0,
        source: CourseSource.server);
    final old = c.copyWith(exceptions: [31]);
    final back =
        CourseStorage.preserveExceptions([Course.fromJson(old.toJson())], [c])
            .single;
    expect(back.occursOn(1, 3), false);
    expect(back.occursOn(1, 4), true);
    final daily = back.copyWith(pattern: CoursePattern.daily);
    expect(daily.occursOn(2, 3), true);
    expect(CourseStorage.changes([c], [back.copyWith(classroom: 'A')]),
        hasLength(2));
    await CourseStorage.saveCourses([c]);
    final table = await CourseStorage.activeTable();
    expect(
        await CourseStorage.replaceTableCourses(table.id, [old], expected: [c]),
        true);
    expect(await CourseStorage.replaceTableCourses(table.id, [], expected: [c]),
        false);
    final v = (await CourseStorage.history(table.id)).first.table;
    expect(v.courses.single.exceptions, isEmpty);
    expect(
        await CourseStorage.replaceTableCourses(table.id, v.courses,
            expected: [old]),
        true);
  });
  test('多次提醒、去重与改期、完成撤铃及子任务保留', () {
    final now = DateTime(2026, 11, 10, 8), due = DateTime(2026, 11, 10, 14);
    final t = Todo(
        id: 'a',
        title: 't',
        date: now,
        dueAt: due,
        reminderTime: due.subtract(const Duration(minutes: 15)),
        extraLeads: const [60, 30, 15],
        steps: const ['查阅'],
        checked: const [0],
        tag: '紧急');
    final m = moveTodo(Todo.fromJson(t.toJson()), DateTime(2026, 11, 11));
    expect(m.checked, [0]);
    expect(m.tag, '紧急');
    final plans = TodoRepository.instance.planReminders(m, now);
    expect(plans.map((e) => e.id).toSet(), hasLength(3));
    expect(plans.first.when, DateTime(2026, 11, 11, 13));
    expect(
        TodoRepository.instance.planReminders(m.copyWith(completed: true), now),
        isEmpty);
  });
  test('个人提醒隐私分级与跨夜免打扰、恢复', () async {
    final prefs = await BriefPrefs.load();
    final n = GradeNotice(1, DateTime.now(), ['["A","物理",88.0]']);
    expect(n.describe(0), '');
    expect(n.describe(1), '物理');
    expect(n.describe(2), '物理 88');
    await prefs.set('start', 1320);
    await prefs.set('end', 420);
    expect(prefs.quiet(DateTime(2026, 1, 1, 23)), true);
    expect(prefs.quiet(DateTime(2026, 1, 2, 7)), false);
    await prefs.dismiss('x', '1');
    expect(prefs.dismissed('x', '1'), true);
    expect(prefs.dismissed('x', '2'), false);
    await prefs.restore();
    expect(prefs.dismissed('x', '1'), false);
  });
  test('草稿独立保存，回收站恢复笔记标签、课程及附件', () async {
    const img = 'cA==';
    final n = (await NotebookStore.save('内容',
            category: '电气', course: '电路', image: img))
        .single;
    await NotebookStore.autosave(PocketNote(
        id: 'draft:x', text: '未提交', updated: DateTime.now(), draft: true));
    expect((await NotebookStore.read()).single.text, '内容');
    await NotebookStore.remove(n);
    expect(await NotebookStore.hidden(), hasLength(2));
    expect((await NotebookStore.restore(n)).single.image, img);
    expect((await NotebookStore.read()).single.course, '电路');
  });
  test('同 ID 不同来源，收藏、关注与屏蔽分开', () async {
    final v = await InboxPrefs.load();
    Message m(String id, String title) =>
        Message(id: '1', sourceId: id, title: title, url: '', date: '');
    final rows = [m('a', '公告'), m('b', '考试'), m('c', '广告')];
    await v.put('block', ['广告']);
    await v.put('follow', ['考试']);
    expect(v.filter(rows, '全部', (_) => true).map((e) => e.title), ['考试', '公告']);
    await v.toggle('fav', rows.first);
    await v.toggle('pin', rows.first);
    expect(
        v.filter([], '收藏', (_) => true, channel: 'daily').single.sourceId, 'a');
    expect(v.filter(rows, '收藏', (_) => true).single.sourceId, 'a');
    expect(v.filter(rows, '未读', (e) => e.sourceId == 'b').single.title, '考试');
    expect(v.filter(rows, '全部', (_) => true).first.sourceId, 'a');
  });
  test('失败状态不覆盖成功时间，间隔和登录选择独立', () async {
    final p = await SyncPolicy.load();
    await p.toggle('login_study', false);
    expect(p.login('study'), false);
    await p.record('study', true);
    final at = p.last('study');
    await p.record('study', false);
    expect(p.failed('study'), true);
    expect(p.last('study'), at);
    expect(p.due('study', DateTime.now()), false);
    await StorageService.saveUserConfig(UserConfig(username: 'demoB'));
    expect(p.current, false);
    expect((await SyncPolicy.load()).last('study'), isNull);
  });
  testWidgets('游戏反馈开关独立保存，动画互不影响', (tester) async {
    await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: GameFeedback('ddz'))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('游戏反馈'));
    await tester.pumpAndSettle();
    for (final v in ['动画', '系统音效', '振动']) {
      await tester.tap(find.text(v));
      await tester.pumpAndSettle();
    }
    await GameFeedback.load('ddz');
    await GameFeedback.load('gomoku');
    expect(GameFeedback.motion('ddz'), false);
    expect(GameFeedback.motion('gomoku'), true);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('ddz_sound'), true);
    expect(p.getBool('ddz_haptic'), true);
  });
  testWidgets('窄屏深色与放大字体下可搜索提醒并进入设置', (tester) async {
    tester.view.physicalSize = const Size(340, 660);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(),
        home: SettingsPage(
            onLogout: ({bool wipe = false}) async {},
            themeMode: ThemeMode.dark,
            onThemeChanged: (_) async {},
            primaryColor: ValueNotifier(Colors.purple),
            onPrimaryChanged: (_) async {})));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '背景');
    await tester.pumpAndSettle();
    expect(find.text('日间背景'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '提醒');
    await tester.pumpAndSettle();
    await tester.tap(find.text('成绩更新提醒'));
    await tester.pumpAndSettle();
    expect(find.byType(BriefSettingsPage), findsOneWidget);
    for (final page in const [
      BriefSettingsPage(group: '校园生活'),
      SyncSettingsPage(),
      InboxSettings(),
      TodoManagerPage()
    ]) {
      await tester.pumpWidget(MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.25)),
              child: page)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
