import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/todo.dart';
import 'package:xiyuan_pocket/pages/tools/notebook_page.dart';
import 'package:xiyuan_pocket/services/notebook_store.dart';
import 'package:xiyuan_pocket/widgets/learning_actions.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('并行保存、置顶和撤销仅作用于单条记事，保留更新后的内容', () async {
    await Future.wait([NotebookStore.save('班会'), NotebookStore.save('考试')]);
    final notes = await NotebookStore.read();
    expect(notes, hasLength(2));
    final meeting = notes.firstWhere((note) => note.text == '班会');
    final exam = notes.firstWhere((note) => note.text == '考试');
    await NotebookStore.togglePin(meeting);
    await NotebookStore.remove(exam);
    await NotebookStore.save('班会\n19:30', existing: meeting);
    await NotebookStore.restore(exam);
    await NotebookStore.restore(exam);
    final saved = await NotebookStore.read();
    expect(saved, hasLength(2));
    expect(saved.first.pinned, isTrue);
    expect(saved.first.text, '班会\n19:30');
    await expectLater(NotebookStore.save('  '), throwsArgumentError);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'notebook_items_v1'});
  });

  test('一条历史记事损坏时，其余记事仍能读取和保存', () async {
    SharedPreferences.setMockInitialValues({
      'notebook_items_v1': jsonEncode([
        {'id': 'broken', 'text': '旧内容', 'updated': '无法解析'},
        {'id': 'legacy', 'text': '班会\n带学生证', 'updated': '2026-12-11'},
        {'id': 'modern', 'title': '实验', 'text': '报告', 'updated': '2026-12-12'},
      ]),
    });
    final saved = await NotebookStore.read();
    expect(saved.map((e) => e.heading), ['实验', '班会']);
    expect(saved.last.body, '带学生证');
    final after = await NotebookStore.save('新记事');
    expect(after.map((e) => e.heading), containsAll(['新记事', '实验', '班会']));
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonDecode(prefs.getString('notebook_items_v1')!) as List;
    expect(raw.any((entry) => entry['id'] == 'broken'), isTrue);
  });

  testWidgets('窄屏键盘下记事、保留草稿、搜索、置顶和撤销删除', (tester) async {
    tester.view.physicalSize = const Size(340, 650);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
        MaterialApp(theme: ThemeData.dark(), home: const NotebookPage()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新建笔记'));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.enterText(find.byType(TextField).first, '班会');
    await tester.enterText(find.byType(TextField).last, '周五 18:30');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(
        (await NotebookStore.read()).map((item) => (item.heading, item.body)),
        [('班会', '周五 18:30')],
        reason: tester
            .widgetList<Text>(find.byType(Text))
            .map((item) => item.data)
            .join(' | '));
    expect(find.text('班会'), findsOneWidget);
    expect(find.text('周五 18:30'), findsOneWidget);
    await tester.tap(find.byTooltip('置顶'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('取消置顶'), findsOneWidget);
    await tester.tap(find.byTooltip('搜索记事'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '考试');
    await tester.pumpAndSettle();
    expect(find.text('没有找到相关记事'), findsOneWidget);
    await tester.tap(find.byTooltip('清空'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(find.text('班会'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('置顶和分类独立筛选，取消最后一条置顶后显示全部', (tester) async {
    SharedPreferences.setMockInitialValues({
      'guide_seen_notebook_page': true,
      'notebook_items_v1': jsonEncode([
        const {
          'id': '1',
          'text': '周五实验',
          'updated': '2026-12-12',
          'category': '课内',
          'pinned': true
        },
        const {
          'id': '2',
          'text': '还书',
          'updated': '2026-12-11',
          'category': '生活'
        },
      ]),
    });
    await tester.pumpWidget(const MaterialApp(home: NotebookPage()));
    await tester.pumpAndSettle();
    expect(find.text('2 篇笔记'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '生活'));
    await tester.pumpAndSettle();
    expect(find.text('周五实验'), findsNothing);
    expect(find.text('还书'), findsOneWidget);
    await tester.tap(find.text('置顶 1'));
    await tester.pumpAndSettle();
    expect(find.text('1 篇笔记'), findsOneWidget);
    expect(find.text('周五实验'), findsOneWidget);
    expect(find.text('还书'), findsNothing);
    await tester.tap(find.byTooltip('取消置顶'));
    await tester.pumpAndSettle();
    expect(find.text('置顶 1'), findsNothing);
    expect(find.text('2 篇笔记'), findsOneWidget);
    expect(find.text('还书'), findsOneWidget);
  });

  testWidgets('区间弹窗区分平台截止与暂定，删除必须再次确认', (tester) async {
    final todo = Todo(
        id: '${Todo.learningPrefix}demo|1',
        title: '报告',
        date: DateUtils.dateOnly(DateTime.now()));
    var removed = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => Column(children: [
                      TextButton(
                          onPressed: () => editLearningRange(context, todo),
                          child: Text(learningRange(todo))),
                      TextButton(
                          onPressed: () =>
                              confirmLearningRemoval(context, '报告', () async {
                                removed = true;
                              }),
                          child: const Text('移除')),
                    ])))));
    await tester.tap(find.textContaining('暂定提醒'));
    await tester.pumpAndSettle();
    expect(find.textContaining('默认提醒 7 天'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(removed, isFalse);
    await tester.tap(find.text('移除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('永久移除').last);
    await tester.pumpAndSettle();
    expect(removed, isTrue);
  });
}
