import 'package:xiyuan_pocket/services/login_sync_progress.dart';
import 'package:xiyuan_pocket/services/login_prefetch_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/providers/grade_provider.dart';
import 'package:xiyuan_pocket/pages/tools/grade_query_page.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/widgets/card_spending_chart.dart';

void main() {
  testWidgets(
      'cached grade after switching account without a successful new sync',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    await StorageService.saveUserConfig(
        const UserConfig(username: 'fixture-A'));
    final c = ProviderContainer();
    await c.read(gradeProvider.notifier).ensureLoaded();
    await c.read(gradeProvider.notifier).save(semesters: [
      {
        'name': '2025-2026-1',
        'courses': [
          {'kcmc': 'FixtureAOnly', 'cj': '88', 'xf': '2', 'jd': '3.8'}
        ]
      }
    ], student: {
      'name': 'fixture-A'
    });
    c.dispose();
    await StorageService.clearCredentials();
    await StorageService.saveUserConfig(
        const UserConfig(username: 'fixture-B'));
    expect((await StorageService.loadUserConfig()).username, 'fixture-B');
    await t.pumpWidget(
        const ProviderScope(child: MaterialApp(home: GradeQueryPage())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(GradeQueryPage), findsOneWidget);
    expect(await StorageService.loadGradeCache(), isNull);
    expect(find.textContaining("FixtureAOnly"), findsNothing);
  });

  test('同进程换号时忽略迟到的成绩，原账号仍可读取自身缓存', () async {
    SharedPreferences.setMockInitialValues(
        {'grade_cache_v1': '{"semesters":["old"]}'});
    FlutterSecureStorage.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await StorageService.saveUserConfig(
        const UserConfig(username: 'fixture-A'));
    final grades = c.read(gradeProvider.notifier);
    final a = await StorageService.gradeOwner();
    expect((await grades.ensureLoaded()).isEmpty, isTrue);
    await grades.save(semesters: ['A']);
    await StorageService.saveUserConfig(
        const UserConfig(username: 'fixture-B'));
    expect((await grades.ensureLoaded()).isEmpty, isTrue);
    await grades.save(semesters: ['B']);
    await grades.save(semesters: ['late-A'], expectedOwner: a);
    expect((await grades.ensureLoaded()).semesters, ['B']);
    await StorageService.saveUserConfig(
        const UserConfig(username: 'fixture-A'));
    expect((await grades.ensureLoaded()).semesters, ['A']);
  });

  testWidgets('未加载完整时不展示七日总额', (t) async {
    CardTxn row(int days, double amount) => CardTxn(
        time: DateTime.now().subtract(Duration(days: days)).toIso8601String(),
        title: 'sample',
        place: '',
        amountYuan: amount,
        isIncome: false,
        balanceYuan: 10);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CardSpendingChart(
                items: [row(0, 10), row(1, 5)], hasMore: true))));
    expect(find.textContaining('已加载 ¥15.00'), findsOneWidget);
    expect(find.textContaining('共 ¥'), findsNothing);
  });

  testWidgets('course failure status when continuing other steps', (t) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final c = ProviderContainer();
    LoginSyncProgress.reset();
    LoginSyncProgress.failed(LoginSyncStep.courses, note: 'fixture fail');
    final task = LoginPrefetchService.run(c);
    final observed = LoginSyncProgress.notifier.value.first;
    await t.pump(const Duration(seconds: 2));
    await task;
    c.dispose();
    expect(observed.status, LoginSyncStatus.failed);
  });
}
