import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xiyuan_pocket/widgets/deer_art.dart';
import 'package:xiyuan_pocket/widgets/empty_state_art.dart';
import 'package:xiyuan_pocket/widgets/empty_todo_art.dart';
import 'package:xiyuan_pocket/widgets/home_todo_list.dart';
import 'package:xiyuan_pocket/widgets/state_views.dart';

/// 首页待办保留独立布局，所有空状态共享同一套小鹿插画。
void main() {
  test('天气小鹿区分阵雨、阵雪和雷暴，不把未知天气画成晴天', () {
    for (final code in [51, 56, 65, 80, 82]) {
      expect(DeerSky.fromCode(code), DeerSky.rain);
    }
    for (final code in [71, 77, 85, 86]) {
      expect(DeerSky.fromCode(code), DeerSky.snow);
    }
    expect(DeerSky.fromCode(95), DeerSky.storm);
    expect(DeerSky.fromCode(99), DeerSky.storm);
    expect(DeerSky.fromCode(0), DeerSky.sun);
    expect(DeerSky.fromCode(-1), DeerSky.unknown);
  });

  testWidgets('首页待办空状态显示清单小鹿', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: EmptyTodoArt(color: Color(0xFFB8BFC9)),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(EmptyTodoArt), findsOneWidget);
    expect(tester.widget<DeerArt>(find.byType(DeerArt)).variant,
        EmptyArtVariant.todo);
    expect(tester.takeException(), isNull);
  });

  testWidgets('待办列表为空时显示清单小鹿', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: HomeTodoList(
          todos: const [],
          date: DateTime(2026, 11, 1),
          restPhrase: '休息一下',
          onToggle: (_) {},
          onDelete: (_) {},
          onEdit: (_) {},
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(EmptyTodoArt), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('共享空状态渲染小鹿', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: EmptyState(
          message: '暂无内容',
          hint: '下拉可刷新',
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('暂无内容'), findsOneWidget);
    expect(find.text('下拉可刷新'), findsOneWidget);
    expect(find.byType(EmptyArt), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('🔴 各场景按自身属性配专属变体', (tester) async {
    for (final variant in EmptyArtVariant.values) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: AppEmptyState(variant: variant, title: '空'),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(EmptyArt), findsOneWidget, reason: '$variant 应能渲染');
      expect(tester.widget<DeerArt>(find.byType(DeerArt)).variant, variant);
      expect(tester.takeException(), isNull, reason: '$variant 不该抛异常');
    }
  });

  testWidgets('小空间和大字体下的空状态仍可滚动到操作按钮', (tester) async {
    var tapped = false;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: MediaQuery(
                data: const MediaQueryData(
                    textScaler: TextScaler.linear(1.6),
                    disableAnimations: true),
                child: SizedBox(
                    width: 240,
                    height: 130,
                    child: AppEmptyState(
                        variant: EmptyArtVariant.search,
                        title: '没有匹配的包裹',
                        subtitle: '换个关键词试试',
                        actionLabel: '清除搜索',
                        onAction: () => tapped = true))))));
    expect(find.byType(DeerArt), findsOneWidget);
    await tester.ensureVisible(find.text('清除搜索'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除搜索'));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('🔴 错误态渲染断网手绘图 + 重试按钮', (tester) async {
    var retried = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: ErrorState(
          message: '暂时无法获取',
          onRetry: () => retried++,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('暂时无法获取'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retried, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('🔴 AppEmptyState 支持副文案与动作', (tester) async {
    var acted = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AppEmptyState(
          variant: EmptyArtVariant.wallet,
          title: '暂无交易记录',
          subtitle: '有过消费记录后会显示在这里',
          actionLabel: '刷新',
          onAction: () => acted++,
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('暂无交易记录'), findsOneWidget);
    expect(find.text('有过消费记录后会显示在这里'), findsOneWidget);
    await tester.tap(find.text('刷新'));
    await tester.pump();
    expect(acted, 1);
  });
}
