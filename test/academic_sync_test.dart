import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_chaoxing/flutter_chaoxing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/tools/exam_query_page.dart';
import 'package:xiyuan_pocket/pages/recharge_webview_page.dart';
import 'package:xiyuan_pocket/pages/tools/campus_map_page.dart';
import 'package:xiyuan_pocket/pages/widget_hub_page.dart';
import 'package:xiyuan_pocket/pages/widget_settings_page.dart';
import 'package:xiyuan_pocket/repositories/todo_repository.dart';
import 'package:xiyuan_pocket/services/chaoxing/chaoxing_sync_service.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/services/net_mode.dart';
import 'package:xiyuan_pocket/services/widget_prefs.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = TodoRepository.instance;
  final due = DateTime(2099, 12, 30, 11);
  const data = {
    'name': '概率统计',
    'date': '2026年12月30日',
    'start_time': '09:00',
    'end_time': '11:00',
    'classroom': '思源楼 201',
  };
  ChaoxingTaskItem item(String id,
          {String type = 'work', int status = 0, DateTime? end}) =>
      ChaoxingTaskItem(
        id: id,
        title: '任务$id',
        courseName: '课程',
        type: type,
        status: status,
        openTime: due.subtract(const Duration(hours: 2)),
        endTime: end ?? due,
      );

  Future<ChaoxingSyncResult> sync(List<ChaoxingTaskItem> tasks,
          {bool partial = false}) =>
      ChaoxingSyncService.applyBatch((items: tasks, partial: partial));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ChaoxingSyncService.debugResetCaches();
    for (final todo in await repository.getAll()) {
      await repository.delete(todo);
    }
  });

  test('考试只投影到实际日期，节次随作息变化，跨年不重复', () {
    final start = DateTime(2026, 12, 21);
    final exam = WeekExam.forWeek([data], start, 2).single;
    final slot = exam.inGrid(kDefaultCourseBlocks, 2)!;
    expect(slot.weekday, DateTime.wednesday);
    expect(slot.startSlot, 2);
    expect(slot.endSlot, 3);
    expect(slot.isActiveOnWeek(2), isTrue);
    expect(slot.isActiveOnWeek(3), isFalse);
    expect(WeekExam.forWeek([data], start, 1), isEmpty);
    expect(WeekExam.forWeek([data], start, 3), isEmpty);
    expect(
        WeekExam.forWeek([
          {...data, 'date': '2027/01/03'}
        ], start, 2),
        hasLength(1));
    expect(
        WeekExam.forWeek([
          {...data, 'date': '2026/12/33'}
        ], start, 2),
        isEmpty);
    expect(
        WeekExam.forWeek([
          {...data, 'start_time': ''}
        ], start, 2)
            .single
            .inGrid(kDefaultCourseBlocks, 2),
        isNull);
  });

  testWidgets('同日多考和课间考试可从周栏查看完整时间教室', (tester) async {
    final rows = WeekExam.forWeek([
      data,
      {...data, 'name': '课间考试', 'start_time': '12:15', 'end_time': '13:00'}
    ], DateTime(2026, 12, 28), 1);
    expect(rows.last.inGrid(kDefaultCourseBlocks, 1), isNull);
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: WeekExamBar(exams: rows))));
    await tester.tap(find.byType(WeekExamBar));
    await tester.pumpAndSettle();
    expect(find.text('课间考试'), findsOneWidget);
    expect(find.textContaining('思源楼 201'), findsNWidgets(2));
    expect(find.byIcon(Icons.map_outlined), findsNWidgets(2));
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  test('教务、手动、学习通并发写入与多次刷新互不覆盖', () async {
    await Future.wait([
      ExamStorage.saveExams([data]),
      ExamStorage.addManualExam({...data, 'name': '手动'}),
      sync([item('31', type: 'exam')]),
    ]);
    await sync([item('31', type: 'exam')]);
    await ExamStorage.saveExams([data, data]);
    final rows = await ExamStorage.loadExams();
    expect(rows, hasLength(3));
    expect(rows.map((row) => row['source']).toSet(),
        {'manual', 'server', 'chaoxing'});
    await sync([item('31', type: 'exam', status: 1)]);
    expect(await ExamStorage.loadExams(), hasLength(2));
  });

  test('修复旧版重复手动记录并识别旧版学习通考试', () async {
    final prefs = await SharedPreferences.getInstance();
    final manual = {...data, 'source': 'manual', 'id': 'manual_1'};
    await prefs.setString(
        'exam_cache_list',
        jsonEncode([
          manual,
          manual,
          {...data, 'source': 'server', 'id': 'chaoxing|1'}
        ]));
    await ExamStorage.saveExams([data]);
    expect(await ExamStorage.loadExams(), hasLength(3));
  });

  test('部分失败时保留旧列表和待办，不错误更新成功时间', () async {
    await sync([item('1'), item('2')]);
    final last = await ChaoxingSyncService.lastSyncAt();
    final result = await sync([item('1')], partial: true);
    expect(result.addedTodos, 0);
    expect(result.summary, contains('保留'));
    expect(await ChaoxingSyncService.works(), hasLength(2));
    expect(await repository.getAll(), hasLength(2));
    expect(await ChaoxingSyncService.lastSyncAt(), last);
    final changed = await sync([item('2', status: 1)]);
    expect(changed.removedTodos, 1);
    expect((await repository.getAll()).single.title, '【学习通】任务1');
  });

  test('延期替换旧日期，完成与抑制优先于重复同步', () async {
    await sync([item('5')]);
    await sync([item('5', end: due.add(const Duration(days: 1)))]);
    final todo = (await repository.getAll()).single;
    expect(todo.dayKey, Todo.dayKeyOf(DateTime.now()));
    expect(todo.dueAt?.day, 31);
    await repository.addMany([todo.copyWith(completed: true)]);
    await sync([item('5', status: 1)]);
    expect((await repository.getAll()).single.completed, isTrue);
    await expectLater(LearningPlan.setCompleted(todo, false, DateTime.now()),
        throwsStateError);
    await ChaoxingSyncService.suppress('chaoxing_6_20991230', due);
    await sync([item('6')]);
    expect(await repository.getAll(), hasLength(1));
  });

  test('单条作业按天出现，区间可缩短，首页与学习通共享完成、撤销和平台状态', () async {
    final today = DateUtils.dateOnly(DateTime.now());
    final first = today.add(const Duration(days: 1));
    final end = today.add(const Duration(days: 3));
    final after = end.add(const Duration(days: 1));
    await sync([item('abc')]);
    final todo = (await repository.getAll()).single;
    expect(todo.occursOn(today), isTrue);
    expect(todo.occursOn(due), isTrue);
    expect(todo.occursOn(due.add(const Duration(days: 1))), isFalse);
    await LearningPlan.reschedule(todo, first, end);
    await sync([item('abc', end: due.add(const Duration(days: 1)))]);
    expect(await repository.getByDate(today), isEmpty);
    expect(await repository.getByDate(first), hasLength(1));
    expect(await repository.getByDate(end), hasLength(1));
    expect(await repository.getByDate(after), isEmpty);
    await LearningPlan.setCompleted(todo, true, first);
    await sync([item('abc')]);
    expect((await ChaoxingSyncService.works()).single.locallyDone, isTrue);
    expect((await repository.getByDate(first)).single.isDoneOn(first), isTrue);
    expect(await repository.getByDate(end), isEmpty);
    await LearningPlan.setCompleted(todo, false, first);
    expect((await ChaoxingSyncService.works()).single.isTodo, isTrue);
    expect(await repository.getByDate(end), hasLength(1));
    await sync([item('abc', status: LearningTasks.reviewing)]);
    expect(await repository.getByDate(end), isEmpty);
    expect((await ChaoxingSyncService.works()).single.isTodo, isFalse);
  });

  test('无期限只默认展示七个自然日，不伪造截止时间，缺项和未知状态不丢失计划', () async {
    final missing = DateTime.fromMillisecondsSinceEpoch(0);
    await sync([item('weekly', end: missing)]);
    final todo = (await repository.getAll()).single;
    expect(todo.hasEstimatedEnd, isTrue);
    expect(todo.dueAt, isNull);
    final first = todo.date;
    final last = first.add(const Duration(days: 6));
    expect(todo.occursOn(last), isTrue);
    expect(todo.occursOn(last.add(const Duration(days: 1))), isFalse);
    await sync([]);
    await sync([item('weekly', status: -1)]);
    expect((await ChaoxingSyncService.works()).single.isTodo, isTrue);
    await LearningPlan.reschedule(
        todo, first, last.add(const Duration(days: 4)));
    expect(
        (await repository.getAll()).single.description, isNot(contains('暂定')));
    await sync([item('weekly', end: missing)]);
    expect((await repository.getAll()).single.lastLearningDay,
        last.add(const Duration(days: 4)));
    await sync([item('weekly', end: last)]);
    expect((await repository.getAll()).single.lastLearningDay, last);
    await expectLater(
        LearningPlan.reschedule(todo, first, due), throwsArgumentError);
  });

  test('平台截止精确到时刻，暂定提醒保留至当天结束', () {
    final date = DateTime(2026, 12, 30);
    final end = date.add(const Duration(hours: 11));
    final todo = Todo(
        id: '${Todo.learningPrefix}demo|1',
        title: '报告',
        date: date,
        dueAt: end);
    expect(todo.occursOn(date, now: end.subtract(const Duration(seconds: 1))),
        isTrue);
    expect(todo.occursOn(date, now: end), isFalse);
    final provisional = Todo(id: todo.id, title: todo.title, date: date);
    expect(provisional.occursOn(date, now: end), isTrue);
  });

  test('移除周练不会误删同名新一期', () async {
    ChaoxingTaskItem weekly(String id, DateTime end) => ChaoxingTaskItem(
          id: id,
          title: '周练',
          courseName: '同一门课',
          type: 'work',
          status: 0,
          openTime: due.subtract(const Duration(days: 1)),
          endTime: end,
        );
    final original = weekly('first', due);
    await sync([original]);
    await LearningPlan.removeWork((await repository.getAll()).single);
    await sync([original, weekly('second', due.add(const Duration(days: 7)))]);
    expect((await ChaoxingSyncService.works()).single.deadline,
        due.add(const Duration(days: 7)));
    expect(await repository.getAll(), hasLength(1));
  });

  test('永久移除按来源、账号及类型隔离，重启、延期和并发同步都不恢复', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('chaoxing_account_v1', 'demo-a');
    final batch = [item('one'), item('one', type: 'exam')];
    await sync(batch);
    await ExamStorage.addManualExam({...data, 'name': '手动'});
    final todo = (await repository.getAll()).single;
    await Future.wait([LearningPlan.removeWork(todo), sync(batch)]);
    expect(await repository.getAll(), isEmpty);
    expect(await ChaoxingSyncService.works(), isEmpty);
    final exam = (await ChaoxingSyncService.exams()).single;
    await LearningPlan.remove(exam);
    ChaoxingSyncService.debugResetCaches();
    await sync(
        [item('one', end: due.add(const Duration(days: 1))), batch.last]);
    expect(await ChaoxingSyncService.works(), isEmpty);
    expect(await ChaoxingSyncService.exams(), isEmpty);
    expect((await ExamStorage.loadExams()).single['source'], 'manual');
    await prefs.setString('chaoxing_account_v1', 'demo-b');
    await sync(batch);
    expect(await repository.getAll(), hasLength(1));
    expect(await ChaoxingSyncService.exams(), hasLength(1));
  });

  test('离线迁移旧版按截止日导入的待办，不影响个人待办和重复待办', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        'chaoxing_lists_v2',
        jsonEncode({
          'work': [
            CxTaskRow(
                    id: '7',
                    title: '作业',
                    courseName: '课',
                    type: 'work',
                    status: 0,
                    deadline: due)
                .toJson()
          ],
          'exam': [],
        }));
    await repository.addMany([
      Todo(id: 'chaoxing_7_20991230', title: '作业', date: due, dueAt: due),
      Todo(id: 'daily', title: '个人', date: DateTime.now(), repeatType: 'daily'),
    ]);
    await ChaoxingSyncService.prepareLocal();
    final all = await repository.getByDate(DateTime.now());
    expect(all, hasLength(2));
    expect(all.singleWhere((entry) => entry.isLearningWork).dueAt, due);
    expect(all.singleWhere((entry) => entry.id == 'daily').isRepeating, isTrue);
  });

  test('时间区间、跨年、非法日期及秒级时间戳', () {
    final times = LearningTasks.times('2026-12-30 08:00 至 2027-01-02 18:30');
    expect(times.start, DateTime(2026, 12, 30, 8));
    expect(times.end, DateTime(2027, 1, 2, 18, 30));
    expect(
        LearningTasks.times('12月30日 9:00-11:30', today: DateTime(2026, 12, 1))
            .end,
        DateTime(2026, 12, 30, 11, 30));
    expect(LearningTasks.times('2026-02-30 12:00').start, isNull);
    expect(
        ChaoxingTaskItem.fromJson(
            {'taskendtime': due.millisecondsSinceEpoch ~/ 1000}).endTime,
        due);
  });

  test('学习通课程页识别状态、单双引号和大小写，分开截止与开考', () {
    final work = ChaoxingApiService.parseWorkList(
        "<DT data = '/work' status=3><H3>作业</H3><span>待批阅</span></DT>");
    expect(work.single.status, 3);
    expect(work.single.statusText, '待批阅');
    expect(work.single.title, '作业');
    final exam =
        ChaoxingApiService.parseExamList('<tr><td data="/other">表头</td></tr>'
            '<tr data="/exam" status="5"><td>考试</td><td>---</td>'
            '<td>截止时间：2026/12/26 19:30</td></tr>');
    final deadline = LearningTasks.times(exam.single.statusText, exam: true);
    expect(deadline.start, isNull);
    expect(deadline.end, DateTime(2026, 12, 26, 19, 30));
    final opening = LearningTasks.times('开考 2026年12月30日 08:00', exam: true);
    expect(opening.start, DateTime(2026, 12, 30, 8));
    expect(opening.end, isNull);
    expect(LearningTasks.times('2026-12-30', exam: true).start, isNull);
    expect(LearningTasks.times('95.0 / 100.0', exam: true).start, isNull);
  });

  test('跨日考试只标开考节次，详情保留结束日期', () async {
    await sync([item('32', type: 'exam', end: DateTime(2099, 12, 31, 18))]);
    final rows = await ExamStorage.loadExams();
    final exam = WeekExam.forWeek(rows, due, 1).single;
    expect(exam.time, '09:00–12/31 18:00');
    final grid = exam.inGrid(kDefaultCourseBlocks, 1)!;
    expect(grid.endSlot, 2);
  });

  const group = (courseId: '1', classId: '2', courseName: '示例');

  test('按课表分区去重，单页失败保留其他状态，异常页不得当空列表', () async {
    var requests = 0;
    final batch =
        await LearningTasks.collect([group, group], (course, type) async {
      requests++;
      if (type == 'exam') throw StateError('offline');
      return ChaoxingApiService.parseWorkList(
          '<dt status="1"><h3>实验作业</h3><span>未提交</span>'
          '<p>发布日期 2025-11-01 12:00</p></dt>'
          '<dt status="1"><h3>实验作业</h3><span>已完成</span></dt>');
    });
    expect(requests, 2);
    expect(batch.partial, isTrue);
    expect(batch.items.single.status, LearningTasks.finished);
    expect(() => ChaoxingApiService.parseExamList('<html>登录</html>'),
        throwsFormatException);
    expect(ChaoxingApiService.parseExamList('暂无考试'), isEmpty);
    await expectLater(
        LearningTasks.collect([group], (course, type) async {
          throw StateError('offline');
        }),
        throwsFormatException);
  });

  test('剩余整小时、跨日、明确截止时间优先于倒计时', () {
    final reference = DateTime(2026, 12, 30, 21, 10);
    DateTime convert(String label) {
      final row = ChaoxingApiService.parseWorkList(
              '<dt><h3>报告</h3><span>未提交</span><p>$label</p></dt>')
          .single;
      return LearningTasks.convert(group, row, now: reference).endTime;
    }

    expect(convert('剩余30小时'), DateTime(2027, 1, 1, 3, 10));
    expect(convert('剩余2天3小时20分钟'), DateTime(2027, 1, 2, 0, 30));
    expect(convert('截止时间 2026-12-31 18:00 剩余2天'), DateTime(2026, 12, 31, 18));
  });

  test('不同班同编号分开；提交后链接消失仅清除原班待办', () async {
    const another = (courseId: '1', classId: '3', courseName: '示例');
    Future<TaskBatch> collect(bool submitted) =>
        LearningTasks.collect([group, another], (course, type) async {
          if (type == 'exam') return [];
          return ChaoxingApiService.parseWorkList(
            submitted && course == group
                ? '<dt><h3>实验报告</h3><span>待批阅</span></dt>'
                : '<dt data="/work?workId=53"><h3>实验报告</h3><span>未提交</span></dt>',
          );
        });
    await ChaoxingSyncService.applyBatch(await collect(false));
    expect(await repository.getAll(), hasLength(2));
    await ChaoxingSyncService.applyBatch(await collect(true));
    final tasks = await repository.getAll();
    expect(tasks.single.id, contains('remote_1_3_53'));
    expect((await ChaoxingSyncService.works()).map((row) => row.statusLabel),
        unorderedEquals(['待批阅', '未提交']));
  });

  test('已完成优先于待考编码和倒计时；待批阅不回流，发布时间不冒充截止', () async {
    final batch = await LearningTasks.collect(
        [group],
        (course, type) async => type == 'exam'
            ? ChaoxingApiService.parseExamList(
                '<table><tr status="5"><td>期中考试</td><td>剩余365小时28分钟</td><td>已完成</td></tr></table>')
            : ChaoxingApiService.parseWorkList(
                '<dt><h3>报告一</h3><span>未提交</span><p>发布时间 2025-01-01</p></dt>'
                '<dt><h3>报告二</h3><span>待批阅</span><p>剩余30小时</p></dt>'));
    await sync(batch.items);
    expect((await repository.getAll()).single.dueAt, isNull);
    expect(await ExamStorage.loadExams(), isEmpty);
    expect((await ChaoxingSyncService.exams()).single.statusLabel, '已完成');
    expect((await ChaoxingSyncService.works()).last.statusLabel, '待批阅');
  });

  test('开机立刻充值先等待网络与登录；网络切换废弃旧链接', () async {
    final networkReady = Completer<void>();
    final loggedIn = Completer<String?>();
    var mode = CampusNetMode.direct;
    var attempts = 0;
    final launch = prepareRecharge(
      ensureNetwork: () => networkReady.future,
      network: () => mode,
      prepare: () async {
        if (await loggedIn.future != null) return null;
        attempts++;
        mode = CampusNetMode.webvpn;
        return 'warm$attempts';
      },
      destination: () => 'target',
    );
    networkReady.complete();
    await Future<void>.delayed(Duration.zero);
    expect(attempts, 0);
    loggedIn.complete(null);
    expect(await launch, (warmup: 'warm2', target: 'target'));
    expect(
        await prepareRecharge(
          ensureNetwork: () async {},
          network: () => CampusNetMode.webvpn,
          prepare: () async => null,
          destination: () => fail('不得跳转'),
        ),
        isNull);
  });

  test('中转参数不能冒充目标，登录页、跨域和旧回调不推进', () {
    const warm = 'https://school.example/plat/?targetUrl=%2FcardRecharge';
    const target = 'https://school.example/campus-card/cardRecharge';
    const login = 'https://other.example/plat/';
    expect(rechargeStep(warm, warm, warm, target), RechargeStep.openTarget);
    expect(rechargeStep(login, login, warm, target), RechargeStep.wait);
    expect(rechargeStep(warm, login, warm, target), RechargeStep.wait);
    expect(rechargeStep(target, target, warm, target), RechargeStep.ready);
  });

  test('离线地图按学校平面图核对楼名与实地轮廓，支持考场定位', () {
    final html = File('assets/map/campus3d.html').readAsStringSync();
    expect(utf8.encode(html).length, lessThan(65000));
    expect(html, isNot(contains('base64,')));
    expect(html, isNot(contains('<script src')));
    expect(html, isNot(contains('100vw - 284px')));
    expect(html, isNot(contains('.numbers')));
    expect(html, isNot(contains('canvas.onclick')));
    for (final control in ['openRoute', 'from', 'to', 'swap', 'confirmRoute']) {
      expect(html, contains('id="$control"'));
    }
    final raw =
        html.split('const buildings = ').last.split('const lake = ').first;
    final buildings = jsonDecode(raw) as List;
    expect(buildings, hasLength(44));
    expect(buildings.map((row) => row['name']).toSet(),
        hasLength(buildings.length));
    const controls = {
      '勤学楼': [964233583, 81, 166],
      '笃学楼': [964233583, 164, 165],
      '敏学楼': [964233584, 237, 119],
      '思源楼': [964234392, -71, -156],
      '思泉楼': [964234393, -6, -175],
      '思贤楼': [964234395, -71, -252],
      '思齐楼': [964234396, -1, -258],
      '尚美楼': [964235210, 148, -157],
      '尚诚楼': [964527269, 211, -176],
      '尚真楼': [964527267, 153, -258],
      '尚善楼': [964527268, 219, -252],
    };
    final teaching = buildings.where((row) => row['cat'] == 'teach');
    expect(teaching.map((row) => row['name']), unorderedEquals(controls.keys));
    for (final row in teaching) {
      final name = row['name'] as String;
      final expected = controls[name]!;
      expect(row['osm'], expected.first);
      expect(row['c'][0], closeTo(expected[1], 6), reason: name);
      expect(row['c'][1], closeTo(expected[2], 6), reason: name);
      expect(CampusMapPage.teachingBuilding('$name 201'), name);
    }
    final gates = jsonDecode(
            html.split('const gates = ').last.split('const places = ').first)
        as List;
    final south = gates.singleWhere((row) => row['name'] == '南门')['c'];
    final hall = buildings.singleWhere((row) => row['name'] == '滨江大礼堂')['c'];
    expect(south[0], closeTo(hall[0], 5));
    expect(south[1], lessThan(hall[1]));
    expect(CampusMapPage.teachingBuilding('思贤-201'), '思贤楼');
    expect(CampusMapPage.teachingBuilding('线上考试'), isNull);
    expect(CampusMapPage.teachingBuilding('思齐楼、尚诚楼'), isNull);
    final places = jsonDecode(
            html.split('const places = ').last.split('const categories').first)
        as List;
    final roads = jsonDecode(
            html.split('const roads = ').last.split('const gates = ').first)
        as List;
    for (final shortcut in ['思字楼', '尚字楼', '北区教学楼']) {
      expect(html, isNot(contains(shortcut)));
    }
    final restaurant = buildings.singleWhere((row) => row['name'] == '桃园餐厅');
    final tenant = places.singleWhere((row) => row['name'] == '桃园肯德基');
    expect(tenant['cat'], 'dining');
    expect(tenant['inside'], restaurant['name']);
    expect(tenant['alias'], contains('KFC'));
    expect(tenant['sub'], '桃园餐厅一层');
    expect(tenant['c'], restaurant['c']);
    expect(tenant['stop'], restaurant['stop']);
    expect(tenant.containsKey('pts'), isFalse);
    final facilities = places.where((item) => item['cat'] == 'service');
    expect({
      for (final place in facilities) place['name']: place['model']
    }, {
      '菜鸟驿站': 'parcel',
      '大德福超市': 'shop',
      '李园外卖柜': 'locker',
      '梅园外卖柜': 'locker',
    });
    for (final place in facilities) {
      final corners = place['pts'] as List;
      expect(corners, hasLength(4));
      for (final axis in [0, 1]) {
        final sum = corners.fold<int>(
            0, (total, point) => total + (point[axis] as int));
        expect(sum / corners.length, closeTo(place['c'][axis], 1));
      }
    }
    final lockers = places.where((place) => place['name'].endsWith('外卖柜'));
    expect(lockers.map((place) => place['name']),
        unorderedEquals(['李园外卖柜', '梅园外卖柜']));
    expect(
        lockers.every(
            (place) => place['cat'] == 'service' && place['approx'] == true),
        isTrue);
    final neighbors = <String, Set<String>>{};
    for (final path in roads) {
      String? previous;
      for (final position in path[1] as List) {
        final point = jsonEncode(position);
        neighbors.putIfAbsent(point, () => <String>{});
        if (previous != null) {
          neighbors[previous]!.add(point);
          neighbors[point]!.add(previous);
        }
        previous = point;
      }
    }
    final visited = <String>{};
    final queue = [jsonEncode(south)];
    while (queue.isNotEmpty) {
      final key = queue.removeLast();
      if (visited.add(key)) queue.addAll(neighbors[key]!);
    }
    for (final item in [...places, ...buildings, ...gates]) {
      expect(visited, contains(jsonEncode(item['stop'])), reason: item['name']);
    }
    for (final (name, first, last) in [
      ('菜鸟驿站', '李园伍号', '教师公寓'),
      ('大德福超市', '桃园叁号', '桃园肆号')
    ]) {
      Offset position(List point) =>
          Offset((point[0] as num).toDouble(), (point[1] as num).toDouble());
      final place = places.singleWhere((item) => item['name'] == name);
      final center = position(place['c']);
      final road = position(place['stop']);
      final low =
          position(buildings.singleWhere((item) => item['name'] == first)['c']);
      final high =
          position(buildings.singleWhere((item) => item['name'] == last)['c']);
      final midpoint = (low + high) / 2;
      final front = position(place['pts'][1]) - position(place['pts'][0]);
      final gap = high - low;
      expect((center - low).distance, closeTo((center - high).distance, 5),
          reason: name);
      expect((center - road).distance,
          greaterThan((midpoint - road).distance + 10),
          reason: name);
      expect((front.dx * gap.dy - front.dy * gap.dx).abs(),
          lessThan(front.distance * gap.distance * .1),
          reason: name);
      final apron = place['apron'] as List;
      expect(apron, hasLength(2));
      for (final index in [0, 1]) {
        final edge = position(apron[index]);
        final door = position(place['pts'][index]);
        expect((edge - road).distance, lessThan(14), reason: name);
        expect((edge - door).distance, greaterThan(25), reason: name);
      }
    }
  });

  test('明日课表开关独立存储，旧版小号设置不会覆盖中号和大号', () async {
    await WidgetPrefs.setShowTomorrow(false);
    expect(await WidgetPrefs.showTomorrow(), isFalse);
    expect(await WidgetPrefs.showTomorrow('medium'), isTrue);
    expect(await WidgetPrefs.showTomorrow('large'), isTrue);
    await WidgetPrefs.setShowTomorrow(false, 'medium');
    final prefs = await WidgetPrefs.toJson();
    expect(prefs['showTomorrow'], isFalse);
    expect(prefs['showTomorrowMedium'], isFalse);
    expect(prefs['showTomorrowLarge'], isTrue);
  });

  test('同日多场按起止时间选择，而非只保留当天第一场', () {
    final exams = [
      {...data, 'name': '下午场', 'start_time': '15:00', 'end_time': '17:00'},
      data,
    ];
    final morning = ExamStorage.upcoming(exams, DateTime(2026, 12, 30, 10));
    expect(morning.map((item) => item.name), ['概率统计', '下午场']);
    expect(ExamStorage.upcoming(exams, DateTime(2026, 12, 30, 11)).single.name,
        '下午场');
    expect(ExamStorage.upcoming(exams, DateTime(2026, 12, 30, 17)), isEmpty);
  });

  test('考试小组件按日期排序并保留后续日期供跨日切换', () async {
    await ExamStorage.saveExams([
      {...data, 'date': '2099-12-31'},
      {...data, 'date': '2000-01-01'},
      {...data, 'date': '2099-12-30'},
      {...data, 'date': '2099-12-30', 'name': '同日另一场'},
    ]);
    final days = await ExamStorage.upcomingExamDays();
    expect(days.map((exam) => exam.date), [
      DateTime(2099, 12, 30),
      DateTime(2099, 12, 30),
      DateTime(2099, 12, 31)
    ]);
    expect((await ExamStorage.nextExam())?.date, days.first.date);
  });

  testWidgets('小屏大字下按尺寸修改示例，教师开关只影响对应尺寸', (tester) async {
    tester.view.physicalSize = const Size(340, 840);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Widget wrap(Widget page) => MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: page));
    await tester.pumpWidget(wrap(const WidgetHubPage()));
    await tester.pumpAndSettle();
    expect(find.text('如何添加'), findsOneWidget);
    await tester.tap(find.text('如何添加'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2×2').first);
    await tester.pumpAndSettle();
    expect(find.text('中号 2×2 选项'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pumpWidget(wrap(const WidgetSettingsPage()));
    await tester.pumpAndSettle();
    expect(find.text('概率统计'), findsOneWidget);
    expect(find.text('使用我的课表'), findsOneWidget);
    await tester.tap(find.text('使用我的课表'));
    await tester.pumpAndSettle();
    expect(find.text('明日示例'), findsNothing);
    await tester.tap(find.text('查看示例'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('中号 2×2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('陈老师'), findsOneWidget);
    await tester.tap(find.text('明日示例'));
    await tester.pumpAndSettle();
    expect(find.text('明日 · 周二'), findsOneWidget);
    expect(find.text('概率统计'), findsNothing);
    expect(find.text('大学英语'), findsOneWidget);
    await tester.tap(find.text('今日示例'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(Switch).first);
    await tester.tap(find.byType(Switch).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('陈老师'), findsNothing);
    expect(await WidgetPrefs.showTeacherMedium(), isFalse);
    await tester.drag(find.byType(ListView), const Offset(0, 780));
    await tester.pumpAndSettle();
    await tester.tap(find.text('大号 4×2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('陈老师'), findsOneWidget);
    expect(find.text('大学物理'), findsOneWidget);
    await tester.tap(find.text('明日示例'));
    await tester.pumpAndSettle();
    expect(find.text('明日 · 周二'), findsOneWidget);
    expect(find.text('概率统计'), findsNothing);
    expect(find.text('大学物理'), findsOneWidget);
    await tester.ensureVisible(find.text('课表来源'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('课表来源'));
    await tester.pumpAndSettle();
    expect(find.text('显示哪份课表'), findsOneWidget);
    await tester.tap(find.text('外观'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -760));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
