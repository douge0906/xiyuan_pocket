import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/models/service_group.dart';
import 'package:xiyuan_pocket/pages/tools/doudizhu_page.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/tool_navigator.dart';

void main() {
  test('五子棋与斗地主进入休闲娱乐，好友斗地主可离线打开', () {
    final games =
        mainServices.where((tool) => tool.group == ServiceGroup.recreation);
    expect(games.map((tool) => tool.id), ['gomoku', 'doudizhu']);
    expect(ServiceGroup.titleOf(ServiceGroup.recreation), '休闲娱乐');
    expect(ToolNavigator.loginRequired, isNot(contains('doudizhu')));
  });

  testWidgets('小屏深色大字体可打开加入房间并校验邀请地址', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 620);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.4)),
        child: child!,
      ),
      home: const DoudizhuPage(),
    ));
    await tester.tap(find.text('局域网联机'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(2));
    await tester.enterText(fields.first, '测试玩家');
    await tester.enterText(fields.last, '格式错误');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('请粘贴完整的局域网邀请地址'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('在线房间默认打开，加入时校验房间码', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DoudizhuPage()));
    await tester.tap(find.text('加入房间'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '甲');
    await tester.enterText(fields.last, '1234');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('请输入 8 位房间码'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
