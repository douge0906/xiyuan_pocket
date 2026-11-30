import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/tool_model.dart';
import 'package:xiyuan_pocket/pages/home/home_cards.dart';
import 'package:xiyuan_pocket/pages/home_page.dart';
import 'package:xiyuan_pocket/services/login_sync_progress.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/login_sync_dialog.dart';
import 'package:xiyuan_pocket/widgets/service_tile.dart';

Widget _host(Widget child) => MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  group('概览卡数字', () {
    testWidgets('待办有总数时画进度弧，数字变化会换新值', (tester) async {
      await tester.pumpWidget(_host(HomeTodayOverview(
        isDark: false,
        loaded: true,
        todayCourseCount: 3,
        todoDone: 2,
        todoTotal: 5,
        nextExam: null,
      )));
      expect(find.text('2/5'), findsOneWidget);
      // 三个指标里只有待办有弧 → 恰好一个 CustomPaint 由 _MiniArc 提供
      expect(
        find.descendant(
          of: find.byType(HomeTodayOverview),
          matching: find.byType(CustomPaint),
        ),
        findsAtLeastNWidgets(1),
      );

      await tester.pumpWidget(_host(HomeTodayOverview(
        isDark: false,
        loaded: true,
        todayCourseCount: 3,
        todoDone: 3,
        todoTotal: 5,
        nextExam: null,
      )));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      expect(find.text('3/5'), findsOneWidget);
      expect(find.text('2/5'), findsNothing);
    });

    testWidgets('没加载完时整块不渲染（避免闪 0）', (tester) async {
      await tester.pumpWidget(_host(const HomeTodayOverview(
        isDark: false,
        loaded: false,
        todayCourseCount: 0,
        todoDone: 0,
        todoTotal: 0,
        nextExam: null,
      )));
      expect(find.byType(SizedBox), findsWidgets);
      expect(find.text('0/0'), findsNothing);
    });
  });

  testWidgets('待办骨架能跑满一个扫光周期且不抛', (tester) async {
    await tester.pumpWidget(_host(const SizedBox(width: 360, child: TodoSkeleton())));
    expect(find.byType(TodoSkeleton), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 700));
    expect(tester.takeException(), isNull);
  });

  testWidgets('服务卡点一下会回调，按下时整卡缩一点', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(_host(SizedBox(
      width: 320,
      child: ServiceTile(
        tool: const ToolModel(
          id: 'demo',
          name: '示例服务',
          icon: Icons.apps_rounded,
          color: Color(0xFF1F2937),
        ),
        onTap: () => tapped++,
      ),
    )));

    final gesture = await tester.startGesture(
        tester.getCenter(find.byType(ServiceTile)));
    // TapGestureRecognizer 要等到 kPressTimeout（100ms）才认这一下按下，
    // 所以先空转一帧，再跨过阈值，最后让收缩动画走一段。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 80));
    // 整卡那层的 Transform.scale 是第一个；按下时它的 0,0 项应当小于 1。
    final scales = tester
        .widgetList<Transform>(find.byType(Transform))
        .map((t) => t.transform.storage[0])
        .toList();
    expect(scales.reduce((a, b) => a < b ? a : b), lessThan(1.0));

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tapped, 1);
  });

  testWidgets('同步框跑完后不会自己关，必须点完成', (tester) async {
    LoginSyncProgress.notifier.value = [
      for (final s in LoginSyncStep.values)
        LoginSyncItem(step: s, status: LoginSyncStatus.done, note: '好了'),
    ];
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => LoginSyncDialog.show(context),
              child: const Text('开'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // show() 会把进度重置成全 pending；这里手动把它推到「全跑完」。
    LoginSyncProgress.notifier.value = [
      for (final s in LoginSyncStep.values)
        LoginSyncItem(step: s, status: LoginSyncStatus.done, note: '好了'),
    ];
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // 原来这里有 1.6 秒自动关；留足 4 秒，框必须还在。
    await tester.pump(const Duration(seconds: 4));
    expect(find.byType(LoginSyncDialog), findsOneWidget);
    expect(find.text('完成'), findsOneWidget);

    await tester.tap(find.text('完成'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoginSyncDialog), findsNothing);

    LoginSyncProgress.notifier.value = [
      for (final s in LoginSyncStep.values) LoginSyncItem(step: s),
    ];
  });
}
