import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/tools/exam_query_page.dart';
import 'package:xiyuan_pocket/services/app_locale.dart';
import 'package:xiyuan_pocket/services/exam_storage.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/site_links.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final today = DateTime.now();
  String day(int n) => DateTime(today.year, today.month, today.day + n)
      .toIso8601String()
      .split('T')
      .first;
  Map<String, dynamic> exam(String name, String start, String end,
          {int? offset = 1, bool manual = false}) =>
      {
        'name': name,
        'id': name,
        'source': manual ? 'manual' : 'server',
        'date': offset == null ? '' : day(offset),
        'start_time': start,
        'end_time': end,
      };
  final conflict = [
    exam('电力电子技术', '08:00', '10:00'),
    exam('课程答辩', '09:30', '11:00', manual: true),
    exam('英语听力', '12:00', '13:00'),
  ];

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
  });
  tearDown(() async {
    AppTheme.setAiryClassic(false);
    await AppLocale.setLanguage(AppLanguage.zh);
  });

  Future<void> open(WidgetTester t, List<Map<String, dynamic>> rows,
      {double scale = 1, bool dark = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(scale > 1 ? 320 : 390, 1040);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'guide_seen_exam_manual': true,
      'exam_cache_list': jsonEncode(rows),
      'exam_cache_semester': '2026-2027 第 1 学期',
    });
    await t.pumpWidget(ProviderScope(
        child: MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: const SizedBox.shrink(),
      initialRoute: '/exams',
      routes: {'/exams': (_) => const ExamQueryPage()},
    )));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets('冲突筛选保留整学期统计和存储，删除撤销或改到相邻时段后恢复列表', (t) async {
    await open(t, conflict);
    final before = await ExamStorage.loadExams();
    await t.tap(find.text('只看冲突'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('删除此考试'));
    await t.pumpAndSettle();
    expect(find.text('课程答辩'), findsNothing);
    expect(find.text('英语听力'), findsOneWidget);
    expect(find.text('只看冲突'), findsNothing);
    await t.tap(find.text('撤销'));
    await t.pumpAndSettle();
    expect(find.text('只看冲突'), findsOneWidget);
    expect(find.text('英语听力'), findsOneWidget);
    expect(find.text('课程答辩'), findsOneWidget);
    expect(t.takeException(), isNull);

    await t.tap(find.text('只看冲突'));
    await t.pumpAndSettle();
    expect(find.text('英语听力'), findsNothing);
    expect(find.text('考试时间冲突'), findsNWidgets(2));
    expect(find.text('0/3 场已结束'), findsOneWidget);
    expect(await ExamStorage.loadExams(), before);
    await t.tap(find.text('全部考试'));
    await t.pumpAndSettle();
    expect(find.text('英语听力'), findsOneWidget);
    await t.tap(find.text('只看冲突'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('修改考试信息').last);
    await t.pumpAndSettle();
    final start = t
        .widgetList<TextField>(find.byType(TextField))
        .singleWhere((f) => f.decoration?.hintText == '开始时间');
    start.controller!.text = '10:00';
    await t.tap(find.text('保存修改'));
    await t.pumpAndSettle();
    expect(find.text('英语听力'), findsOneWidget);
    expect(find.text('考试时间冲突'), findsNothing);
    expect(find.text('全部考试'), findsNothing);
    expect(find.text('只看冲突'), findsNothing);
    expect(find.text('${day(1)} 10:00-11:00'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('缺时间、仅结束时间、原始说明与跨日时间不混淆', (t) async {
    await open(t, [
      exam('日期未知', '', '', offset: null),
      exam('日期已定', '', ''),
      exam('仅有结束时间', '', '13:30'),
      {...exam('夜间考试', '23:00', '00:30'), 'end_date': day(2)},
      {...exam('其他', '', '', offset: null), 'raw_time': '以学院通知为准'},
    ]);
    final endDate = DateTime.parse(day(2));
    expect(find.text('日期待定'), findsOneWidget);
    expect(find.text('${day(1)} 时间待定'), findsOneWidget);
    expect(find.text('${day(1)} 开始时间待定，13:30 结束'), findsOneWidget);
    expect(find.text('${day(1)} 23:00-${endDate.month}/${endDate.day} 00:30'),
        findsOneWidget);
    expect(find.text('以学院通知为准'), findsOneWidget);
    expect(find.text('考试时间冲突'), findsNothing);
  });

  testWidgets('英语大字小屏保留完整的短标题，全部冲突时不显示多余筛选', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    await open(t, conflict.take(2).toList(), scale: 1.4, dark: true);
    expect(find.text('Exams'), findsOneWidget);
    expect(find.text('Time conflict'), findsNWidgets(2));
    expect(find.text('Only conflicts'), findsNothing);
    expect(find.byTooltip('Edit exam'), findsNWidgets(2));
    expect(find.byTooltip('Delete this exam'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('成绩和考试共用站点入口在窄屏大字号下分行，目标地址不变', (t) async {
    await AppLocale.setLanguage(AppLanguage.en);
    final opened = <String>[];
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
              child: SizedBox(
                  width: 280,
                  child: SiteLinksRow(onOpen: (url) async {
                    opened.add(url);
                  }))),
        )));
    final cet = find.text('CET-4/6');
    final ncre = find.text('NCRE');
    expect(t.getCenter(cet).dy, lessThan(t.getCenter(ncre).dy));
    await t.tap(cet);
    await t.tap(ncre);
    expect(opened, [kCetUrl, kNcreUrl]);
    expect(t.takeException(), isNull);
  });
}
