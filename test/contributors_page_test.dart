import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:xiyuan_pocket/pages/contributors_page.dart';

void main() {
  testWidgets('贡献者页列出豆泡和盐泡，并自动向上滚动', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ContributorsPage(contributors: [
        Contributor(name: '豆泡'),
        Contributor(name: '盐泡'),
      ]),
    ));

    expect(find.text('掌上锡院'), findsOneWidget);
    expect(find.text('豆泡'), findsOneWidget);
    expect(find.text('盐泡'), findsOneWidget);

    final list = tester.widget<ListView>(find.byType(ListView));
    final controller = list.controller!;
    final before = controller.offset;
    // 第一帧只建立 ticker 起点，再走 2 秒才会产生位移。
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(controller.offset, greaterThan(before));

    // 卸载页面，停掉循环动画，避免留下 pending ticker。
    await tester.pumpWidget(const SizedBox());
  });
}
