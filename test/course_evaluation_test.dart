import 'dart:async';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/services/course_journal.dart';
import 'package:xiyuan_pocket/services/campus/campus_session.dart';
import 'package:xiyuan_pocket/services/campus/jwgl_client.dart'
    show CampusException;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/course_evaluation.dart';
import 'package:xiyuan_pocket/services/course_flow.dart';
import 'package:xiyuan_pocket/services/course_portal.dart';
import 'package:xiyuan_pocket/pages/tools/course_evaluation_page.dart';
import 'package:xiyuan_pocket/pages/tools/evaluation_hub_page.dart';

void main() {
  const options = [
    [1040, 884, 728, 572, 416],
    [350, 298, 245, 193, 140],
    [690, 587, 483, 380, 276],
    [550, 468, 385, 303, 220],
    [840, 714, 588, 462, 336],
    [280, 238, 196, 154, 112],
    [820, 697, 574, 451, 328],
    [1250, 1063, 870, 688, 500],
    [430, 366, 301, 237, 172],
    [3750, 3188, 2625, 2063, 1500]
  ];
  test('16 门，含两个已评分数，精确还原选择并避开档位上界', () {
    final used = {10000, 9936};
    for (var i = 0; i < 14; i++) {
      final band = i < 6 ? '90-100' : '80-90';
      final plan = ScorePlan.best(options, band, used)!;
      expect(
          plan.total,
          [
            9958,
            9948,
            9918,
            9916,
            9906,
            9897,
            8999,
            8998,
            8997,
            8996,
            8995,
            8994,
            8993,
            8992
          ][i]);
      expect(
          List.generate(10, (j) => options[j][plan.indices[j]])
              .reduce((a, b) => a + b),
          plan.total);
      expect(used.add(plan.total), isTrue);
    }
  });
  test('同档前两名互换保留满分，按依赖次序写入且不使用临时分数', () async {
    final form = <String, dynamic>{
      'sig': 'sample',
      'options': [
        for (final q in options)
          [
            for (final n in q) <String, dynamic>{'points': n}
          ]
      ]
    };
    final batch = await CourseScoreBatch.prepare(
        [(form, '90-100'), (form, '90-100'), (form, '80-90')]);
    expect(batch.options(form, '80-90').first.total, 8999);
    final pool = batch.options(form, '90-100');
    expect(identical(pool, batch.options(form, '90-100')), isTrue);
    final owners = {for (var i = 0; i < 8; i++) pool[i].total: '$i'};
    final rows = [
      for (final i in [1, 0, 2, 3, 4, 5, 6, 7])
        <String, dynamic>{
          'key': '$i',
          'raw': {'pjcoursetype': 'test'}
        }
    ];
    final plans = batch.regrade(rows, {'test': form}, '90-100', owners);
    expect(plans.first.total, 10000);
    expect(plans[1].total, 9948);
    final ordered = CourseScoreBatch.writeOrder([
      for (final (i, r) in rows.indexed) CourseDraft(r, form, plans[i], '测试')
    ], owners)!;
    expect(ordered.length, 8);
    for (final d in ordered) {
      owners.removeWhere((_, owner) => owner == d.row['key']);
      expect(owners.containsKey(d.plan.total), isFalse);
      owners[d.plan.total] = d.row['key'];
    }
    expect(owners[10000], '1');
  });

  test('最高分合计少一百分之一按真实分值生成，学校字数过长明确提示', () {
    expect(
        ScorePlan.best(
                [
                  [9999]
                ],
                '90-100',
                {})!
            .total,
        9999);
    expect(CourseDraft.suggestions(minLength: 25).every((s) => s.length >= 25),
        isTrue);
    expect(
        () => CourseDraft.suggestions(minLength: 200), throwsA(isA<String>()));
  });

  test('锁定手动选项和评语后再分配，不偷偷改动或重复使用手填分数', () async {
    final p = _Portal()..count = 2;
    p.scores.clear();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final first = (await flow.preview(list)).first;
    final key = first.row['key'] as String;
    final fixed = CourseDraft(
        first.row, first.form, const ScorePlan(9999, [1]), '保留我写的评语');
    final drafts = await flow.preview(list, locked: {key: fixed});
    expect(drafts.map((d) => d.plan.total), [9999, 9998]);
    expect(drafts.first.comment, fixed.comment);
    expect(p.sends, 0);
  });

  test('已排名的占位零分仍待评，真实提交的零分保留', () async {
    final p = _Portal()
      ..count = 1
      ..overrides = {'totalscore': 0, 'hassubmit': '0'};
    final flow = CourseFlow(p);
    final task = (await flow.tasks()).first;
    expect((await flow.load(task)).done, 0);
    p.overrides['hassubmit'] = '1';
    expect((await flow.load(task)).done, 1);
  });

  test('首次提交逐题核验，评语未保存后停止，绝不重放', () async {
    final p = _Portal();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.preview(list);
    p.mode = 'ignoredComment';
    await expectLater(
        flow.submit(list, drafts, () => true, (_, __) => fail('未确认')),
        throwsA(contains('评语不一致')));
    expect(p.sends, 1);
    expect(p.details, 1);
  });

  test('十六门混合课程一次提交的请求预算包括逐门回读与校验', () async {
    final p = _Portal()
      ..count = 16
      ..optionCount = 8
      ..mixed = true
      ..scores.clear();
    // Two bands of eight with distinct attainable scores in each.
    p.split = true;
    p.quota = 8;
    for (var i = 1; i <= 16; i++) {
      p.ranks[i] = (i - 1) % 8 + 1;
      p.bands[i] = i <= 8 ? '90-100' : '80-90';
    }
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.preview(list);
    expect(drafts.map((d) => d.plan.total).toSet(), hasLength(16));
    final calls = <String>[];
    p.beforeRead = (endpoint, _) async {
      calls.add(endpoint);
    };
    var confirmed = 0;
    await flow.submit(list, drafts, () => true, (_, __) {
      confirmed++;
    });
    expect(confirmed, 16);
    expect(p.sends, 16);
    expect(calls.where((c) => c == 'getevaluateResultId'), hasLength(16));
    expect(calls.where((c) => c == 'getXspjTindexSystem'), hasLength(3));
    expect(calls.length + p.sends, 56);
  });

  test('一次批次只重查一次分档及待排名列表，逐门复核学校答案', () async {
    final p = _Portal();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.preview(list);
    final calls = <String>[];
    p.beforeRead = (endpoint, _) async {
      calls.add(endpoint);
    };
    await flow.submit(list, drafts, () => true, (_, __) {});
    expect(calls.where((c) => c == 'getXspjRankGrad').length, 1);
    expect(calls.where((c) => c == 'getXspjRankGradCourses').length, 1);
    expect(calls.where((c) => c == 'getAlreadyRankGradCourses').length, 3);
    expect(calls.where((c) => c == 'getevaluateResultId').length, 2);
    expect(p.sends, 2);
  });

  test('重评断线后仅正在发送的记录待核对，重启后可恢复未发草稿且账号隔离', () async {
    SharedPreferences.setMockInitialValues({'user_username': 'sample'});
    final p = _Portal()..scores[2] = '99.99';
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final plan = list.ranking..allowRegrade = true;
    final generated = await flow.regenerate(list, plan);
    final store = await CourseJournal.open(list);
    p.mode = 'interrupted';
    await expectLater(
        flow.overwrite(
            list, plan, generated, () => true, (_, __) => fail('不应确认'),
            checkpoint: (source, items) async {
          for (final d in items) {
            store.record(d, '草稿',
                baseline:
                    source.rows.singleWhere((r) => r['key'] == d.row['key']));
          }
          await store.persist();
        }, beforeSave: (d) async {
          store.record(d, '待核对');
          await store.persist();
        }),
        throwsA(contains('连接中断')));
    final reopened = await CourseJournal.open(list);
    expect(reopened.entries.values.map((s) => s['state']), ['待核对', '草稿']);
    for (final row in list.rows.take(2)) {
      final saved = reopened.entries[row['key']];
      expect(CourseJournal.unchanged(row, saved), isTrue);
      expect(CourseJournal.sameForm(saved, generated.first.form), isTrue);
      expect(saved['sig'], isNot(generated.first.form['sig']));
    }
    reopened.clearDrafts();
    await reopened.persist();
    expect((await CourseJournal.open(list)).entries, isEmpty);
    await (await SharedPreferences.getInstance())
        .setString('user_username', 'different');
    await expectLater(CourseJournal.open(list), throwsA(isA<String>()));
  });

  test('网关、校内认证跳转可重新认证，外站跳转不跟随且不暴露地址', () {
    void decode(String location) => CourseResponse.decode(
        CampusResponse(statusCode: 302, body: '', url: '', location: location),
        session: true);
    for (final location in [
      '/',
      '/sso/redirect',
      'https://webvpn.cwxu.edu.cn/redirect',
      'https://wxcas.cwxu.edu.cn/lyuapServer/login',
      'https://jxzlbz.cwxu.edu.cn/cas/toUrl'
    ]) {
      expect(() => decode(location), throwsA(isA<CourseSessionExpired>()));
    }
    for (final location in [
      '//outside.test/login',
      'https://webvpn.cwxu.edu.cn.outside.test/login',
      'http://webvpn.cwxu.edu.cn/login',
      'https://user@webvpn.cwxu.edu.cn/login'
    ]) {
      expect(() => decode(location), throwsA(isA<CourseReadError>()));
    }
  });

  testWidgets('读取时会话已断开，重新认证一次后恢复任务并且不写入', (tester) async {
    SharedPreferences.setMockInitialValues({'user_username': 'sample'});
    FlutterSecureStorage.setMockInitialValues(
        {'secure_school_password': 'mock-password'});
    final p = _ReconnectingPortal();
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    expect(p.logins, 1);
    expect(p.taskAttempts, 2);
    expect(find.text('继续评价'), findsOneWidget);
    expect(p.sends, 0);
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('填写多个草稿时有一门绑定错误，应在第一门写入前终止', () async {
    final p = _Portal();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.preview(list);
    final last = drafts.last;
    drafts.last = CourseDraft({
      ...last.row,
      'raw': {...last.row['raw'] as JsonMap, 'id': 600}
    }, last.form, last.plan, last.comment);
    await expectLater(
        flow.submit(list, drafts, () => true, (_, __) => fail('未确认')),
        throwsA(isA<String>()));
    expect(p.sends, 0);
  });

  testWidgets('任务跳转只恢复一次，连续跳转有明确提示', (tester) async {
    final p = _Portal();
    var attempts = 0;
    p.beforeRead = (endpoint, _) async {
      attempts++;
      throw const CourseSessionExpired(redirected: true);
    };
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    expect(attempts, 2);
    expect(find.textContaining('学校仍在跳转'), findsOneWidget);
    expect(find.text('打开学校原站'), findsOneWidget);
    expect(p.sends, 0);
  });

  testWidgets('已发送请求遇到认证跳转不会重放', (tester) async {
    final p = _Portal();
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    for (final label in ['继续评价', '一键教评', '提交所选（2）']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    p.beforeRead = (endpoint, _) async {
      if (p.sends > 0) throw const CourseSessionExpired(redirected: true);
    };
    await tester.tap(find.text('确认提交'));
    await tester.pumpAndSettle();
    expect(p.sends, 1);
    expect(find.text('刷新学校记录'), findsOneWidget);
    p.beforeRead = null;
    await tester.tap(find.text('刷新学校记录'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('核对结果'));
    await tester.tap(find.text('核对结果'));
    await tester.pumpAndSettle();
    expect(p.sends, 1);
    expect(find.textContaining('无需重复提交'), findsOneWidget);
  });

  test('上界、无解、异常权重及已评未知分均不越界', () {
    expect(scoreBand('0-60').upper, 5999);
    expect(scoreBand('60-80').upper, 7999);
    expect(
        ScorePlan.best(
                [
                  [10000, 9000, 8000]
                ],
                '80-90',
                {})!
            .total,
        8000);
    expect(
        ScorePlan.best(
            [
              [10000, 9000]
            ],
            '90-100',
            {9000, 10000}),
        isNull);
    expect(
        ScorePlan.best(
            [
              [9900]
            ],
            '90-100',
            {}),
        isNull);
    expect(
        () => CourseFlow.existing([
              {'done': true, 'score': ''}
            ]),
        throwsA(isA<String>()));
    expect(() => scoreBand('90-80'), throwsFormatException);
  });
  test('只接受指定教学系统及其认证回调', () {
    const base = CoursePortal.origin + CoursePortal.root;
    expect(CoursePortal.allows(Uri.parse('$base/xssy/')), isTrue);
    expect(
        CoursePortal.allows(Uri.parse(
            '${base.replaceFirst('/https/', '/https-443/')}/cas/toUrl?type=pc')),
        isTrue);
    for (final url in [
      'http://webvpn.cwxu.edu.cn${CoursePortal.root}/xssy/',
      '${base}abc/xssy/',
      '${CoursePortal.origin}/other',
      'https://a@webvpn.cwxu.edu.cn${CoursePortal.root}/pmdfpj'
    ]) {
      expect(CoursePortal.allows(Uri.parse(url)), isFalse);
    }
  });
  JsonMap row(String id, {bool done = false}) => {
        'key': id,
        'teacher': '示例老师',
        'title': '示例课程 $id',
        'done': done,
        'score': done ? '100' : '',
        'rank': 1,
        'band': '90-100'
      };
  RankPlan rank(int max) => RankPlan({
        'sig': 'sample',
        'bands': [
          {'name': '优秀', 'range': '90-100', 'max': 2},
          {'name': '良好', 'range': '80-90', 'max': max}
        ],
        'lists': [
          [row('b'), row('c'), row('d')],
          [row('a', done: true)],
          <JsonMap>[]
        ]
      });
  test('自动排名服从名额，满档可交换，已评保持原档', () {
    final plan = rank(2);
    expect(plan.ready, isFalse);
    expect(plan.assign(), isTrue);
    expect(plan.ready, isTrue);
    expect(plan.move(1, 0, 2), isFalse);
    expect(plan.move(2, 0, 1), isTrue);
    expect(plan.ids, [
      ['a', 'c'],
      ['b', 'd']
    ]);
    final limited = rank(1);
    expect(limited.assign(), isFalse);
    expect(limited.groups.first.length, 3);
  });
  test('评语批次内不重复', () {
    final suggestions = CourseDraft.suggestions();
    expect(suggestions.toSet().length, suggestions.length);
    expect(suggestions.length, greaterThanOrEqualTo(16));
  });
  test('原生读表合并同类问卷，跳过已评，核对分值和学校提交字段', () async {
    final p = _Portal();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.preview(list);
    expect(p.forms, 1);
    expect(p.sends, 0);
    expect(drafts.map((d) => d.plan.total), [9999, 9998]);
    final body = CourseFlow.commentPayload(drafts.first);
    expect(body['tevaluateResultid'], 2);
    expect(body['evaluateResult'][0]['option_id'], 11);
    expect(body['evaluateResult'][1]['tmid'], drafts.first.comment);
    expect(CourseFlow.rankPayload(list.ranking).first['totalscore'], '100');
  });
  for (final mode in [
    'ok',
    'stale',
    'interrupted',
    'cancel',
    'changed',
    'mismatch'
  ]) {
    test('逐门提交前后均核对学校结果，禁止重复写入 $mode', () async {
      final p = _Portal();
      final flow = CourseFlow(p);
      final list = await flow.load((await flow.tasks()).first);
      final drafts = await flow.preview(list);
      p.mode = mode;
      if (mode == 'changed') p.scores[2] = '99';
      var received = 0;
      final f = flow.submit(
          list, drafts, () => mode != 'cancel', (_, key) => received++);
      if (mode == 'ok') {
        await f;
        expect(received, 2);
        expect(p.sends, 2);
        expect((await flow.tasks()).first.status, '已完成');
      } else {
        await expectLater(f, throwsA(isA<String>()));
        expect(p.sends, ['interrupted', 'mismatch'].contains(mode) ? 1 : 0);
        expect(received, 0);
      }
    });
  }
  test('未分档任务保存一次并核对学校回读的顺序', () async {
    final p = _Portal()..mode = 'unranked';
    p.scores.clear();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final plan = list.ranking..assign();
    expect(plan.changedFrom(list.ranking), isTrue);
    final saved = await flow.saveRank(list, plan, () => true);
    expect(saved.ranking.ready, isTrue);
    expect(saved.ranking.changedFrom(plan), isFalse);
    expect(p.sends, 1);
  });

  test('0/12 首次排名按当前任务创建记录，不能把选课 id 用作评价 id', () async {
    final p = _Portal()
      ..mode = 'unranked'
      ..count = 12
      ..overrides = {'taskid': null, 'totalscore': 0};
    final flow = CourseFlow(p);
    final task = (await flow.tasks()).first;
    final list = await flow.load(task);
    expect(list.done, 0);
    expect(list.ranking.groups.first.length, 12);
    final plan = list.ranking..assign();
    final rows = CourseFlow.rankPayload(plan);
    expect(rows.map((r) => r['tevaluateResultid']), everyElement(0));
    expect(rows.map((r) => r['delezt']), everyElement(''));
    expect(rows.map((r) => r['taskid']), everyElement(1));
    expect(rows.map((r) => r['totalscore']), everyElement(''));
    expect(p.sends, 0);
  });
  test('新旧课程来源均拒绝学号缺失或冲突、任务冲突及无法区分的重复行', () async {
    for (final mode in ['', 'unranked']) {
      final p = _Portal()..mode = mode;
      final flow = CourseFlow(p);
      final task = (await flow.tasks()).first;
      for (final bad in [
        {'studentid': ''},
        {'studentid': 'other'},
        {'taskid': 2},
        if (mode.isEmpty) {'taskid': null},
        {'coursecode': 'same'},
      ]) {
        p.overrides = bad;
        await expectLater(flow.load(task), throwsA(isA<String>()));
      }
      expect(p.sends, 0);
    }
  });
  test('未排名可一键分配，禁止跨账号读取', () async {
    final p = _Portal()..mode = 'unranked';
    final flow = CourseFlow(p);
    final task = (await flow.tasks()).first;
    final list = await flow.load(task);
    final plan = list.ranking;
    expect(task.action, '开始评价');
    expect(plan.ready, false);
    expect(plan.assign(), true);
    expect(CourseFlow.rankPayload(plan).map((r) => r['course_ranking']),
        [1, 2, 3]);
    p.owner = 'other';
    await expectLater(flow.load(task), throwsA(isA<String>()));
  });
  testWidgets('首次进入 0/12 任务可打开课程列表并一键排名', (tester) async {
    final p = _Portal()
      ..mode = 'unranked'
      ..count = 12
      ..overrides = {'taskid': null};
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    expect(find.textContaining('已完成 0 / 12'), findsOneWidget);
    for (final label in ['开始评价', '开始排名', '一键排名']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(find.text('保存排名'), findsOneWidget);
    expect(p.sends, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('原生任务、排名、预览逐级返回，保留草稿与列表，不重复请求', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final p = _Portal();
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    Future<void> tap(String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }

    expect(find.textContaining('已完成 1 / 3'), findsOneWidget);
    await tap('继续评价');
    expect(find.text('重新教评'), findsOneWidget);
    expect(find.text('一键教评'), findsOneWidget);
    await tap('调整排名');
    await tap('一键排名');
    await back();
    expect(find.text('课程列表'), findsOneWidget);
    await tap('一键教评');
    expect(find.text('核对评价'), findsOneWidget);
    await tap('取消全选');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('课程列表'), findsOneWidget);
    await back();
    await tap('继续评价');
    await tap('继续核对草稿');
    expect(find.text('提交所选（0）'), findsOneWidget);
    expect(p.tasks, 1);
    expect(p.forms, 1);
    expect(p.lists, 1);
    expect(p.sends, 0);
    expect(tester.takeException(), isNull);
  });

  test('空闲教评连接一次取出，换账号、退出和超时均不复用', () {
    final slot = CourseSessionSlot();
    final p = _Portal();
    slot.put(p, 1);
    expect(slot.take('sample', 1), same(p));
    expect(slot.take('sample', 1), isNull);
    slot.put(p, 1);
    expect(slot.take('other', 1), isNull);
    slot.put(p, 1);
    expect(slot.take('sample', 2), isNull);
    expect(p.disposals, 2);
  });

  testWidgets('空闲连接三分钟自动关闭', (tester) async {
    final slot = CourseSessionSlot();
    final p = _Portal();
    slot.put(p, 1);
    await tester.pump(const Duration(minutes: 3));
    expect(slot.take('sample', 1), isNull);
    expect(p.disposals, 1);
  });

  test('重评并行取回后按排名展示，复用原始答卷，刷新和写入强制回源', () async {
    final p = _Portal()..scores.addAll({2: '99.99', 3: '99.98'});
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final gate = Completer<void>();
    p.beforeRead = (name, q) async {
      if (name == 'getevaluateResultId' && q['id'] == '2') await gate.future;
    };
    final out = <String>[];
    final pending =
        flow.revise(list, onDraft: (d, _) => out.add(d.row['title']));
    await Future<void>.delayed(Duration.zero);
    expect(p.details, 3);
    expect(out, ['课程 1']);
    gate.complete();
    final first = await pending;
    expect(out, ['课程 1', '课程 2', '课程 3']);
    first.first.comment = '编辑';
    final original = await flow.manual(list, list.rows.first['key']);
    expect(original.comment, '原评语');
    await flow.revise(list);
    expect(p.forms, 1);
    expect(p.details, 3);
    flow.clearPreview();
    await flow.revise(list);
    expect(p.details, 6);
    p.owner = 'other';
    await expectLater(flow.revise(list), throwsA(isA<String>()));
    expect(p.details, 6);
    expect(p.sends, 0);
  });

  test('并行读取中的过期错误可识别，重新连接后不复用失败请求', () async {
    final p = _Portal()..count = 8;
    for (var i = 2; i <= 8; i++) {
      p.scores[i] = (100 - (i - 1) / 100).toStringAsFixed(2);
    }
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    p.beforeRead = (name, q) async {
      if (name == 'sysparam') throw const CourseSessionExpired();
    };
    await expectLater(flow.revise(list), throwsA(isA<CourseSessionExpired>()));
    p.beforeRead = null;
    final original = await flow.manual(list, list.rows.first['key']);
    expect(original.comment, '原评语');
    expect(p.sends, 0);
  });

  test('并发不超过六个，取消后不再发起剩余请求', () async {
    final p = _Portal()..count = 10;
    for (var i = 2; i <= 10; i++) {
      p.scores[i] = (100 - (i - 1) / 100).toStringAsFixed(2);
    }
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final gate = Completer<void>();
    var started = 0;
    var active = true;
    p.beforeRead = (name, q) async {
      started++;
      await gate.future;
    };
    final pending = flow.revise(list,
        active: () => active, onDraft: (_, __) => fail('已取消'));
    await Future<void>.delayed(Duration.zero);
    expect(started, 6);
    active = false;
    gate.complete();
    await expectLater(pending, throwsA(isA<String>()));
    expect(started, 6);
    expect(p.sends, 0);
  });

  testWidgets('重评先排序，无需原答卷，取消和返回均不写入', (tester) async {
    final p = _Portal()..scores.addAll({2: '99.99', 3: '99.98'});
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('重新教评');
    expect(find.byType(RankEditor), findsOneWidget);
    expect(find.text('保存排名'), findsNothing);
    await tap('一键重排');
    final plan = tester.widget<RankEditor>(find.byType(RankEditor)).plan;
    expect(plan.canUndo, isTrue);
    await tester.tap(find.byTooltip('撤销上一步'));
    await tester.pumpAndSettle();
    await tap('重新生成并覆盖');
    expect(find.text('确认覆盖'), findsOneWidget);
    expect(p.details, 0);
    expect(p.forms, 1);
    expect(p.sends, 0);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('课程列表'), findsOneWidget);
    expect(find.text('继续核对草稿'), findsNothing);
    expect(p.sends, 0);
    expect(tester.takeException(), isNull);
  });

  test('学校网关拥堵、非 JSON 与认证过期明确区分', () {
    JsonMap decode(int code, String body,
            {String? location, bool session = true}) =>
        CourseResponse.decode(
            CampusResponse(
                statusCode: code, body: body, url: '', location: location),
            session: session);
    for (final status in [200, 429, 502, 503, 504]) {
      expect(() => decode(status, '<html>error</html>'),
          throwsA(isA<CourseReadError>()));
    }
    expect(() => decode(302, '', location: '/login?cas_login=true'),
        throwsA(isA<CourseSessionExpired>()));
    expect(() => decode(401, ''), throwsA(isA<CourseSessionExpired>()));
    expect(
        () => decode(401, '', session: false), throwsA(isA<CourseReadError>()));
    expect(() => decode(200, '{"code":"21327"}'),
        throwsA(isA<CourseSessionExpired>()));
    expect(decode(200, '{"code":200}')['code'], 200);
    expect(CourseResponse.describe(CampusException('网络不可达：sensitive'), '正在登录'),
        isNot(contains('sensitive')));
  });

  testWidgets('短暂故障只补读一次，不重放登录、限流和写入', (tester) async {
    var calls = 0;
    Future<JsonMap> failOnce() async {
      if (++calls == 1) throw const CourseReadError('busy', transient: true);
      return {'done': true};
    }

    final pending = CourseResponse.read('getXspjtask', failOnce);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect((await pending)['done'], true);
    expect(calls, 2);
    for (final name in [
      'saveStudentComment',
      'saveStudentRankGrad',
      'doLogin'
    ]) {
      calls = 0;
      await expectLater(
          CourseResponse.read(name, failOnce), throwsA(isA<CourseReadError>()));
      expect(calls, 1);
    }
    calls = 0;
    await expectLater(
        CourseResponse.read('getXspjtask', () async {
          calls++;
          throw const CourseReadError('访问过于频繁');
        }),
        throwsA(isA<CourseReadError>()));
    expect(calls, 1);
  });

  testWidgets('第 33 秒超时显示对应阶段，可重读任务且不重新登录', (tester) async {
    final gate = Completer<void>();
    final p = _Portal()..beforeRead = (name, q) => gate.future;
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 33));
    expect(find.textContaining('已用 33 秒'), findsOneWidget);
    gate.completeError(CampusException('连接学校系统超时'));
    await tester.pumpAndSettle();
    expect(find.textContaining('读取教评任务失败，学校网页响应超时'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    p.beforeRead = null;
    await tester.tap(find.text('重新读取任务'));
    await tester.pumpAndSettle();
    expect(find.text('继续评价'), findsOneWidget);
    expect(p.sends, 0);
  });

  testWidgets('课程预读与点击合并，失败时不叠加长时间等待', (tester) async {
    final gate = Completer<void>();
    final p = _Portal();
    var requests = 0;
    p.beforeRead = (name, q) async {
      if (name == 'getAlreadyRankGradCourses') {
        requests++;
        await gate.future;
      }
    };
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    expect(requests, 1);
    await tester.tap(find.text('继续评价'));
    await tester.pump();
    expect(find.text('正在读取课程与分档'), findsOneWidget);
    gate.completeError(TimeoutException('network'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(find.textContaining('读取课程与分档失败'), findsOneWidget);
    p.beforeRead = null;
    await tester.tap(find.text('继续评价'));
    await tester.pumpAndSettle();
    expect(find.text('课程列表'), findsOneWidget);
    expect(p.sends, 0);
  });

  testWidgets('慢请求显示阶段和秒数，完成后停止计时', (tester) async {
    final gate = Completer<void>();
    final p = _Portal()..beforeRead = (name, q) => gate.future;
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pump();
    expect(find.text('正在读取教评任务'), findsOneWidget);
    expect(find.textContaining('已用 0 秒'), findsOneWidget);
    expect(find.text('学校网页加载较慢，请耐心等待。'), findsOneWidget);
    final spinner = tester.getCenter(find.byType(CircularProgressIndicator));
    final center = tester.getCenter(find.byType(Scaffold));
    expect(spinner.dx, closeTo(center.dx, 1));
    expect(spinner.dy, closeTo(center.dy, 85));
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('玩命加载中....  ·  已用 4 秒'), findsOneWidget);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.textContaining('已用'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('确认一次即可覆盖，省去勾选和保存排名页', (tester) async {
    final p = _Portal()..count = 1;
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    for (final label in ['重新教评', '重新生成并覆盖', '确认覆盖']) {
      expect(p.sends, 0);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(p.sends, 1);
    expect(p.comments.keys, [1]);
    expect(find.text('重新教评完成，学校已核对 1 门。'), findsOneWidget);
  });

  test('重新排序按新档生成，换档回读并用新记录写入，保留待评课程', () async {
    final p = _Portal()..split = true;
    p.scores[2] = '89';
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final plan = list.ranking..allowRegrade = true;
    expect(plan.move(2, 0, 1, at: 0), isTrue);
    final generated = await flow.regenerate(list, plan);
    expect(generated.map((d) => d.row['title']), ['课程 2', '课程 1']);
    expect(generated.map((d) => d.plan.total), [10000, 8900]);
    expect(p.details, 0);
    expect(p.sends, 0);
    final keys = <String>[];
    await flow.overwrite(
        list, plan, generated, () => true, (_, key) => keys.add(key));
    expect(p.sends, 3);
    expect(p.scores.keys, unorderedEquals([1, 2]));
    expect(p.scores[2], '100.0');
    expect(p.scores[1], '89.0');
    expect(keys, generated.map((d) => d.row['key']));
  });
  for (final mode in [
    'closed',
    'stale',
    'changed',
    'cancel',
    'interrupted',
    'ignoredComment',
    'stop'
  ]) {
    test('直接覆盖检查并停止 $mode', () async {
      final p = _Portal()..scores[2] = '99.99';
      final flow = CourseFlow(p);
      final list = await flow.load((await flow.tasks()).first);
      final plan = list.ranking..allowRegrade = true;
      final generated = await flow.regenerate(list, plan);
      if (mode == 'closed') p.closed = true;
      if (mode == 'changed') plan.move(1, 0, 1, at: 1);
      p.mode = mode;
      var count = 0;
      await expectLater(
          flow.overwrite(
              list,
              plan,
              generated,
              () => mode != 'cancel' && !(mode == 'stop' && count > 0),
              (_, __) => count++),
          throwsA(isA<String>()));
      expect(count, mode == 'stop' ? 1 : 0);
      expect(p.sends,
          {'stop', 'ignoredComment', 'interrupted'}.contains(mode) ? 1 : 0);
    });
  }

  test('已评原答卷按题号还原，仅修改评语也回读逐项结果', () async {
    final p = _Portal();
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final d = await flow.manual(list, list.rows.first['key']);
    expect(d.changed, isFalse);
    expect(d.plan.indices, [0]);
    expect(d.comment, '原评语');
    expect(() => CourseFlow.commentPayload(d), throwsA(isA<String>()));
    d.comment = '修改评语';
    final payload = CourseFlow.commentPayload(d);
    expect(payload['tevaluateResultid'], 1);
    expect(maps(payload['evaluateResult']).map((x) => x['id']), [41, 42]);
    var seen = 0;
    await flow.submit(list, [d], () => true, (_, key) => seen++);
    expect(seen, 1);
    expect(p.sends, 1);
    expect(p.comments, {1: '修改评语'});
  });

  for (final mode in [
    'closed',
    'staleComment',
    'ignoredComment',
    'cancelled'
  ]) {
    test('重评前后校验 $mode', () async {
      final p = _Portal();
      final flow = CourseFlow(p);
      final list = await flow.load((await flow.tasks()).first);
      final drafts = await flow.revise(list);
      if (mode == 'closed') p.closed = true;
      if (mode == 'staleComment') p.comments[1] = '已在其他设备修改';
      p.mode = mode;
      await expectLater(
          flow.submit(list, drafts, () => mode != 'cancelled',
              (_, key) => fail('不应确认')),
          throwsA(isA<String>()));
      expect(p.sends, mode == 'ignoredComment' ? 1 : 0);
    });
  }
  test('全部评完可生成新草稿，单独提交不会占用其他课程分数', () async {
    final p = _Portal();
    p.scores.addAll({2: '99.99', 3: '99.98'});
    final flow = CourseFlow(p);
    final list = await flow.load((await flow.tasks()).first);
    final drafts = await flow.revise(list);
    expect(drafts.map((d) => d.plan.total), [10000, 9999, 9998]);
    await flow.submit(list, [drafts.last], () => true, (_, key) {});
    expect(p.comments.keys, [3]);
    expect(p.sends, 1);
  });
  test('已评换档需主动开启，满档落点交换后可以复原', () {
    final plan = rank(2)..assign();
    expect(plan.move(2, 0, 1, at: 0), isFalse);
    plan.allowRegrade = true;
    expect(plan.move(2, 0, 1, at: 0), isTrue);
    expect(plan.affected.single['key'], 'a');
    expect(plan.canUndo, isTrue);
    plan.undo();
    expect(plan.ids.first, ['a', 'b']);
    expect(plan.affected, isEmpty);
  });

  testWidgets('已完成任务只显示重新教评入口、手动修改和覆盖确认', (tester) async {
    tester.view.physicalSize = const Size(320, 730);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final p = _Portal()..count = 1;
    await tester.pumpWidget(MaterialApp(
        theme: ThemeData.dark(), home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    expect(find.text('一键教评'), findsNothing);
    await tap('重新教评');
    expect(find.text('重新教评'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap('查看结果');
    expect(find.text('重新教评'), findsOneWidget);
    await tap('课程 1');
    expect(find.text('恢复原答卷'), findsOneWidget);
    expect(find.text('原评语'), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), '另一条评价');
    await tap('核对评价');
    await tap('重新提交（1）');
    expect(find.text('确认覆盖所选评价'), findsOneWidget);
    expect(p.sends, 0);
    await tap('确认覆盖所选评价');
    expect(p.comments[1], '另一条评价');
    expect(find.text('一键教评'), findsNothing);
    await tap('重新教评');
    expect(find.text('重新教评'), findsOneWidget);
    expect(p.sends, 1);
    expect(tester.takeException(), isNull);
  });
  testWidgets('待评课程可从空白手填，重复分数不可提交', (tester) async {
    final p = _Portal()..count = 2;
    await tester.pumpWidget(MaterialApp(home: CourseEvaluationPage(portal: p)));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('继续评价');
    await tap('课程 2');
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tap('选项 0 · 100.00 分');
    expect(find.textContaining('同分'), findsOneWidget);
    await tap('选项 0 · 100.00 分');
    await tap('选项 1 · 99.99 分');
    await tester.enterText(find.byType(TextField), '手填评语');
    await tap('核对评价');
    expect(find.text('提交所选（1）'), findsOneWidget);
    expect(p.sends, 0);
    expect(tester.takeException(), isNull);
  });
  testWidgets('长按拖动可在同档排序', (tester) async {
    final plan = rank(2)..assign();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RankEditor(plan: plan, changed: () {})))));
    final gesture =
        await tester.startGesture(tester.getCenter(find.text('1. 示例课程 c')));
    await tester.pump(const Duration(milliseconds: 330));
    await gesture.moveTo(tester.getCenter(find.text('2. 示例课程 d')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(plan.ids.last, ['d', 'c']);
    plan.undo();
    expect(plan.ids.last, ['c', 'd']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字下搜索教师、进入排名并滚动到末尾', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final p = _Portal()
      ..count = 12
      ..overrides = {'coursename': '一门较长的课程名称（平台课）'};
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(
                size: Size(320, 720), textScaler: TextScaler.linear(1.4)),
            child: CourseEvaluationPage(portal: p))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续评价'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '教师 12');
    await tester.pumpAndSettle();
    expect(find.textContaining('教师 12 ·'), findsOneWidget);
    expect(find.textContaining('教师 11 ·'), findsNothing);
    await tester.ensureVisible(find.text('调整排名'));
    await tester.tap(find.text('调整排名'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -2600));
    await tester.pumpAndSettle();
    expect(find.text('教师 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏入口和分档可用', (tester) async {
    tester.view.physicalSize = const Size(320, 730);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: EvaluationHubPage()));
    for (final label in ['班主任评价', '辅导员评价', '课程评价', '同学互评']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    final plan = rank(2)..assign();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RankEditor(plan: plan, changed: () {})))));
    await tester.tap(find.byTooltip('调整排名').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('调至优秀'));
    await tester.pumpAndSettle();
    expect(plan.ids.first, ['a', 'd']);
    expect(tester.takeException(), isNull);
  });
}

class _Portal implements CoursePortal {
  int count = 3, optionCount = 3;
  bool mixed = false;
  int quota = 1;
  bool split = false;
  final bands = <int, String>{1: '90-100', 2: '80-90', 3: '80-90'};
  final ranks = <int, int>{1: 1, 2: 1, 3: 2};
  int details = 0, disposals = 0;
  Future<void> Function(String, Map<String, String>)? beforeRead;
  final comments = <int, String>{};
  bool closed = false;
  JsonMap overrides = {};
  int forms = 0, tasks = 0, lists = 0, sends = 0;
  String mode = '';
  @override
  String owner = 'sample';
  @override
  bool get connected => true;
  @override
  void close() {
    disposals++;
  }

  @override
  Future<void> login(String account, String password,
          {void Function(String)? onStage}) async =>
      fail('重复登录');
  final scores = <int, String>{1: '100'};
  @override
  Future<JsonMap> read(String endpoint,
      [Map<String, String> query = const {}]) async {
    if (endpoint == 'getevaluateResultId') details++;
    await beforeRead?.call(endpoint, query);
    JsonMap row(int i) => {
          'id': i,
          'taskid': 1,
          'studentid': 'sample',
          'coursecode': 'demo$i',
          'coursename': '课程 $i',
          'teachername': '教师 $i',
          'pjcoursetype': mixed ? '类型${i % 3}' : '理论课',
          'course_ranking': split ? ranks[i].toString() : '$i',
          if (mode != 'unranked')
            'course_ranking_interval': split ? bands[i] : '90-100',
          if (mode != 'unranked') 'totalscore': scores[i] ?? '',
          ...overrides
        };
    switch (endpoint) {
      case 'getXspjtask':
        tasks++;
        return {
          'pageData': [
            {
              'taskid': 1,
              'taskname': '示例任务',
              'pjfs': '排名打分',
              'currentStatus': closed ? '已结束' : '进行中',
              'evalcoursesnumber': count.toString(),
              'sl': mode == 'unranked' ? 0 : scores.length,
              'starttime': '2026-12-01',
              'endtime': '2026-12-31',
              'indexid': '1'
            }
          ]
        };
      case 'getAlreadyRankGradCourses':
        lists++;
        return {
          'pageData': mode == 'unranked'
              ? <JsonMap>[]
              : [for (int i = 1; i <= count; i++) row(i)]
        };
      case 'getXspjRankGradCourses':
        return {
          'pageData': mode == 'unranked'
              ? [for (int i = 1; i <= count; i++) row(i)]
              : <JsonMap>[]
        };
      case 'getXspjRankGrad':
        return {
          'pageData': [
            {'id': 1, 'FSDMC': '优秀', 'JSFS': '100', 'QSFS': '90'},
            if (split) {'id': 2, 'FSDMC': '良好', 'QSFS': '80', 'JSFS': '90'}
          ],
          'pjjsrc': [
            {'tpj_rank_grad_id': 1, 'quota': split ? quota : count},
            if (split) {'tpj_rank_grad_id': 2, 'quota': count}
          ]
        };
      case 'sysparam':
        return {
          'pageData': {'records': <JsonMap>[]}
        };
      case 'getevaluateResultId':
        final id = int.parse(query['id']!);
        final loss = (10000 - double.parse(scores[id]!) * 100).round();
        return {
          'pageData': [
            {'indexid': 22, 'id': 42, 'index_title': comments[id] ?? '原评语'},
            {
              'indexid': 21,
              'id': 41,
              'option_id': 10 + (mixed ? loss % 1100 : loss)
            },
            if (mixed)
              {'indexid': 23, 'id': 43, 'option_id': loss >= 1100 ? 51 : 50}
          ]
        };
      case 'getXspjTindexSystem':
        forms++;
        return {
          'pageData': [
            {
              'indexid': 21,
              'weight': 1.0,
              'score': mixed ? 89 : 100,
              'type': '单选题',
              'title': mode == 'stale' ? '变更' : '示例',
              'optionarr': [
                if (split && !mixed) {'score': 89, 'id': 1110, 'title': '良好'},
                for (int i = 0; i < optionCount; i++)
                  {
                    'score': (mixed ? 89 : 100) - i * 0.01,
                    'id': 10 + i,
                    'title': '选项 $i'
                  }
              ]
            },
            if (mixed)
              {
                'indexid': 23,
                'weight': 1,
                'score': 11,
                'type': '单选题',
                'title': '示例二',
                'optionarr': [
                  {'score': 11, 'id': 50, 'title': '选项一'},
                  {'score': 0, 'id': 51, 'title': '选项二'}
                ]
              },
            {'indexid': 22, 'type': '问答题', 'title': '评语', 'score': 0}
          ]
        };
      default:
        throw StateError(endpoint);
    }
  }

  @override
  Future<void> save(List<JsonMap> body, {required bool ranking}) async {
    sends++;
    if (mode == 'interrupted') throw '连接中断';
    if (ranking && split) {
      for (final item in body) {
        final id = item['tevaluateResultid'] as int;
        ranks[id] = item['course_ranking'];
        bands[id] = item['course_ranking_interval'];
        if (item['delezt'] == '1') scores.remove(id);
      }
      return;
    }
    if (ranking) {
      expect(body.map((r) => r['course_ranking']), [1, 2, 3]);
      expect(body.every((r) => r['course_ranking_interval'] == '90-100'), true);
      mode = '';
      return;
    }
    if (mode != 'mismatch') {
      if (mode != 'ignoredComment') {
        comments[body.single['tevaluateResultid']] =
            body.single['evaluateResult'].last['index_title'];
      }
      scores[body.single['tevaluateResultid']] =
          body.single['totalscore'].toString();
    }
  }
}

class _ReconnectingPortal extends _Portal {
  bool online = true;
  int logins = 0, taskAttempts = 0;
  @override
  bool get connected => online;
  @override
  Future<void> login(String account, String password,
      {void Function(String)? onStage}) async {
    expect(account, owner);
    expect(password, 'mock-password');
    logins++;
    online = true;
  }

  @override
  Future<JsonMap> read(String endpoint,
      [Map<String, String> query = const {}]) async {
    if (endpoint == 'getXspjtask' && ++taskAttempts == 1) {
      online = false;
      throw const CourseSessionExpired(redirected: true);
    }
    expect(online, isTrue);
    return super.read(endpoint, query);
  }
}
