import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/pages/message/inbox_settings.dart';
import 'package:xiyuan_pocket/services/inbox_prefs.dart';
import 'package:xiyuan_pocket/services/message_channel_service.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/widgets/feature_tip.dart';
import 'package:xiyuan_pocket/widgets/service_intro_overlay.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('默认优先每日与公告，保留自定义排序及退订', () {
    const ids = ['jwc', 'control_notice', 'daily'];
    expect(MessageChannelService.orderedIds(ids, []),
        ['daily', 'control_notice', 'jwc']);
    expect(
        MessageChannelService.orderedIds(
            ids, ['gone', 'jwc', 'control_notice']),
        ['daily', 'jwc', 'control_notice']);
    expect(
        MessageChannelService.orderedIds(['jwc'], ['control_notice']), ['jwc']);
  });

  testWidgets('栏目顺序写入偏好，不影响铃铛', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: InboxSettings()));
    await tester.pumpAndSettle();
    final list = find.byType(ReorderableListView);
    await tester.ensureVisible(list);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.drag_indicator_rounded), findsWidgets);
    tester.widget<ReorderableListView>(list).onReorder(0, 2);
    await tester.pumpAndSettle();
    final prefs = await InboxPrefs.load();
    expect(prefs.list('order')[1], 'control_notice');
    expect(prefs.list('mute'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('服务卡片窄屏大字，按钮与左右滑动方向一致', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final results = <bool>[];
    for (final action in ['启用', '不启用', 'left', 'right']) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: MediaQuery(
        data: const MediaQueryData(
            size: Size(320, 568), textScaler: TextScaler.linear(1.35)),
        child: ServiceIntroOverlay(
            key: ValueKey(action),
            tools: [mainServices.firstWhere((e) => e.id == 'exam_query')],
            onDecided: (_, enabled) => results.add(enabled),
            onAcceptAll: () {},
            onFinished: () {}),
      ))));
      await tester.pumpAndSettle();
      expect(find.textContaining('查看考试时间'), findsOneWidget);
      if (action == 'left' || action == 'right') {
        await tester.drag(find.textContaining('查看考试时间'),
            Offset(action == 'left' ? -144 : 144, 0));
      } else {
        await tester.tap(find.text(action));
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(results, [true, false, true, false]);
  });

  testWidgets('首页指引等待公告结束，关闭后不再展示', (tester) async {
    Widget app(bool enabled) => MaterialApp(
            home: Scaffold(
                appBar: AppBar(actions: [
          FeatureTip(FeatureHelp.home,
              enabled: enabled,
              child: IconButton(
                  icon: const Icon(Icons.settings), onPressed: () {})),
        ])));
    await tester.pumpWidget(app(false));
    await tester.pumpAndSettle();
    expect(find.text('定制你的首页'), findsNothing);
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(find.text('定制你的首页'), findsOneWidget);
    expect(tester.getTopLeft(find.text('定制你的首页')).dy,
        greaterThan(tester.getBottomRight(find.byIcon(Icons.settings)).dy));
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(true));
    await tester.pumpAndSettle();
    expect(find.text('定制你的首页'), findsNothing);
  });
}
