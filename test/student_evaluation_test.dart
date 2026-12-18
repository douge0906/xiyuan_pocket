import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/student_evaluation.dart';
import 'package:xiyuan_pocket/services/tool_navigator.dart';

void main() {
  const counselor = [5, 8, 6, 8, 8, 5, 6, 6, 7, 6, 6, 7, 7, 5, 5, 5];
  const adviser = [4, 4, 4, 4, 5, 5, 4, 5, 5, 10, 6, 6, 6, 4, 10, 6, 6, 6];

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

  test('不把空表、越界分数或错误上限当成可提交的评分表', () {
    for (final rows in [
      [],
      [
        {'title': '示例', 'max': 0}
      ],
      [
        {'title': '示例', 'max': 5, 'current': 6}
      ],
      [
        {'title': '示例', 'max': 1001}
      ]
    ]) {
      expect(
          () => EvaluationForm.fromJson({
                'signature': 'test',
                'kind': 'adviser',
                'term': '测试',
                'target': '测试',
                'canSubmit': true,
                'criteria': rows
              }),
          throwsFormatException);
    }
  });

  test('评分表缺少保存许可时仅填入，不能自动提交', () {
    final snapshot = {
      'signature': 'sample',
      'kind': 'adviser',
      'term': '请核对学期',
      'target': '当前班主任',
      'criteria': [
        for (final max in adviser) {'title': '示例', 'max': max}
      ]
    };
    final local = EvaluationForm.fromJson(snapshot);
    expect(local.canSubmit, isFalse);
    expect(local.distribute(local.maximum), adviser);
    expect(EvaluationForm.fromJson({...snapshot, 'canSubmit': true}).canSubmit,
        isTrue);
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
