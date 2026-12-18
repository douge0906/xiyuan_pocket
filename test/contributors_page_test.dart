import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xiyuan_pocket/pages/contributors_page.dart';
import 'package:xiyuan_pocket/services/control_service.dart';

void main() {
  test('旧名单保留内置署名，控制台新名单仍然优先', () {
    final items = [
      {'name': '贡献者'}
    ];
    expect(
        ControlService.contributorItems(
            {'version': '4f783f4d', 'items': items}),
        isNull);
    expect(ControlService.contributorItems({'version': 'next', 'items': items}),
        items);
  });

  testWidgets('贡献者页列出四位贡献者及分工，并自动向上滚动', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ContributorsPage(contributors: Contributor.defaults),
    ));

    expect(find.text('掌上锡院'), findsOneWidget);
    expect(find.text('dddouge'), findsOneWidget);
    expect(find.text('主要开发'), findsOneWidget);
    final list = tester.widget<ListView>(find.byType(ListView));
    final controller = list.controller!;
    final before = controller.offset;
    // 第一帧只建立 ticker 起点，再走 2 秒才会产生位移。
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(controller.offset, greaterThan(before));

    for (final label in ['盐泡', '项目建议与资金支持', 'JOKER文', '三种 UI 风格方案的开发',
        'ALLIN_Jing', '3d校园地图精细化升级']) {
      await tester.scrollUntilVisible(find.text(label), 100);
      expect(find.text(label), findsOneWidget);
    }

    // 卸载页面，停掉循环动画，避免留下 pending ticker。
    await tester.pumpWidget(const SizedBox());
  });
}
