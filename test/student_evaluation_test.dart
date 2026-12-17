import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:xiyuan_pocket/pages/tools/student_evaluation_page.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/student_evaluation.dart';
import 'package:xiyuan_pocket/services/tool_navigator.dart';

void main() {
  const counselor = [5, 8, 6, 8, 8, 5, 6, 6, 7, 6, 6, 7, 7, 5, 5, 5];
  const adviser = [4, 4, 4, 4, 5, 5, 4, 5, 5, 10, 6, 6, 6, 4, 10, 6, 6, 6];

  testWidgets('网页入口提供两个学校原站和复制地址，小屏大字体不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.4)),
            child: const StudentEvaluationPage())));
    await tester.pumpAndSettle();
    expect(find.text('课程评价'), findsOneWidget);
    expect(find.text('奥蓝学工测评'), findsOneWidget);
    expect(find.byIcon(Icons.copy_rounded), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  test('测评独立于统一认证，服务目录显示联网入口', () {
    final entry =
        mainServices.singleWhere((tool) => tool.id == 'student_evaluation');
    expect(entry.name, '一键教评');
    expect(entry.needsNetwork, isTrue);
    expect(ToolNavigator.loginRequired, isNot(contains(entry.id)));
  });

  test('两类表单的每个总分都能精确分配且不越界', () {
    for (final kind in StudentEvaluationKind.values) {
      final limits =
          kind == StudentEvaluationKind.counselor ? counselor : adviser;
      final form = EvaluationForm(
        signature: 'snapshot',
        kind: kind,
        term: '2026-2027-1',
        target: '测试对象',
        criteria: [
          for (final max in limits) (title: '测评项', max: max, current: null),
        ],
      );
      expect(form.distribute(0), List.filled(limits.length, 0));
      expect(form.distribute(form.maximum), limits);
      for (var total = 1; total < form.maximum; total++) {
        final scores = form.distribute(total);
        expect(scores.fold<int>(0, (a, b) => a + b), total);
        for (var i = 0; i < limits.length; i++) {
          expect(scores[i], inInclusiveRange(0, limits[i]));
        }
      }
      expect(() => form.distribute(-1), throwsRangeError);
      expect(() => form.distribute(form.maximum + 1), throwsRangeError);
    }
  });

  test('JS 仅接受奥蓝 HTTPS 源且兼容两端回传编码', () {
    expect(
        StudentEvaluationPortal.allows(StudentEvaluationPortal.home), isTrue);
    for (final url in [
      'http://wxstu.cwxu.edu.cn/mobile/login.aspx',
      'https://wxstu.cwxu.edu.cn.example.org/mobile/login.aspx',
      'https://wxstu.cwxu.edu.cn:8443/mobile/login.aspx',
      'https://fake@wxstu.cwxu.edu.cn/mobile/login.aspx',
    ]) {
      expect(StudentEvaluationPortal.allows(Uri.parse(url)), isFalse);
    }
    const response = {'page': 'menu'};
    expect(StudentEvaluationPortal.decode(jsonEncode(response)), response);
    expect(StudentEvaluationPortal.decode(jsonEncode(jsonEncode(response))),
        response);
  });

  test('保存奥蓝账号和忘记账号使用独立的安全存储', () async {
    FlutterSecureStorage.setMockInitialValues({'other_service': 'kept'});
    const storage = FlutterSecureStorage();
    expect(await EvaluationCredentials.load(), isNull);
    await const EvaluationCredentials('fixture', 'mock-password').save();
    final saved = await EvaluationCredentials.load();
    expect(saved?.account, 'fixture');
    expect(saved?.password, 'mock-password');
    await EvaluationCredentials.forget();
    expect(await EvaluationCredentials.load(), isNull);
    expect(await storage.read(key: 'other_service'), 'kept');
  });
}
