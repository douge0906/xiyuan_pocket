import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/services/net_mode.dart';
import 'package:xiyuan_pocket/services/dorm_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/app.dart';
import 'package:xiyuan_pocket/services/legal_consent.dart';
import 'package:xiyuan_pocket/services/service_catalog.dart';
import 'package:xiyuan_pocket/services/nav_prefs.dart';
import 'package:xiyuan_pocket/services/home_prefs.dart';
import 'package:xiyuan_pocket/services/message_archive.dart';
import 'package:xiyuan_pocket/models/message.dart';
import 'package:xiyuan_pocket/pages/settings_page.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';
import 'package:xiyuan_pocket/widgets/course_day_header.dart';

void main() {
  testWidgets('主导航往返保持我的栏目和自定义顺序，隐藏节次时间仍能选周', (t) async {
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    addTearDown(() {
      AppTheme.setAiryClassic(false);
      AppTheme.setMode(ThemeMode.system);
      CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
    });
    PackageInfo.setMockInitialValues(
        appName: '掌上锡院',
        packageName: 'demo',
        version: '1.2.0',
        buildNumber: '88',
        buildSignature: '');
    FlutterSecureStorage.setMockInitialValues({});
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('wxxy/widget_status'),
        (call) async => <String, bool>{});
    Future<void> wait() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
    }

    const dorm = DormInfo(
        feeitemid: 1, buildingValue: 'demo', buildingName: '示例公寓', room: '302');
    const elec = ElectricityInfo(
        text: '示例',
        balance: 36.8,
        kwh: 62.5,
        buildingName: '示例公寓',
        room: '302');
    await http.runWithClient(() async {
      const airy = true;
      SharedPreferences.setMockInitialValues({
        'user_username': 'DEMO2026',
        'student_name': '小鹿同学',
        'user_remember_password': false,
        'guide_seen_login_tip': true,
        'onboarding_done_v1': true,
        'course_welcome_shown': true,
        'guide_seen_feature_home': true,
        'guide_seen_home_reorder': true,
        'guide_seen_course_import': true,
      });
      await LegalConsentService.accept();
      await NavPrefs.applyPreset(NavPreset.full);
      await NavPrefs.setMode(NavBarMode.bottomBar);
      await StorageService.saveGuideSeen('course_import');
      await StorageService.saveGuideSeen('message_add');
      const note = '示例课程考试安排';
      await MessageArchive.save('jwc', [
        Message(
            id: 'sample',
            sourceId: 'jwc',
            title: note,
            date: DateTime.now().toIso8601String().substring(0, 10),
            url: 'https://example.invalid/demo'),
      ]);
      await StorageService.saveGuideSeen('feature_course');
      await DormStore.save(dorm);
      await NetMode.probe();
      NetMode.notifier.value = CampusNetMode.offline;
      await StorageService.saveServicesGrouped(false);
      await StorageService.saveServiceLayoutChosen();
      await StorageService.saveFavoriteServices(
          ['grade_push', 'exam_query', 'notebook']);
      await StorageService.saveServiceDecidedSeeded();
      await StorageService.saveServiceDecided(
          mainServices.map((x) => x.id).toSet());
      await DormService.saveCardCache(128.6);
      await DormService.saveElecCache(elec, dorm);
      AppTheme.setAiryClassic(airy);
      AppTheme.setMode(ThemeMode.light);
      await StorageService.saveAiryClassic(airy);
      await StorageService.saveGuideSeen('course_export');
      await StorageService.saveGuideSeen('course_long_press_closed');
      await CourseStorage.saveSemesterStart(
          CourseStorage.mondayOf(DateTime.now())
              .subtract(const Duration(days: 77)));

      await CourseStorage.saveCourses([
        const Course(
            id: 'sample',
            name: '高等数学',
            classroom: 'A201',
            weekday: 1,
            startSlot: 1,
            endSlot: 2,
            weeks: '1-20周',
            colorValue: 0xffeeeff6)
      ]);
      await CourseStorage.markSemesterStartConfirmed();
      final display = {
        ...await CourseStorage.loadDisplaySettings(),
        'hideSectionTime': true
      };
      await CourseStorage.saveDisplaySettings(display);
      CourseStorage.applyDisplayToCache(display);
      await NavPrefs.setOrder([
        NavPage.course,
        NavPage.service,
        ...NavPrefs.layout.order
            .where((p) => p != NavPage.course && p != NavPage.service)
      ]);
      final original = NavPrefs.visible.toList();
      await t.pumpWidget(ProviderScope(
          child:
              MaterialApp(theme: AppTheme.lightTheme, home: const MainApp())));
      await wait();
      await wait();
      Future<void> go(NavPage page) async {
        AppTabs.go(page);
        await wait();
        await wait();
        expect(AppTabs.currentPage, page);
      }

      Future<void> press(Finder target) async {
        await Scrollable.ensureVisible(t.element(target.first), alignment: .5);
        await wait();
        expect(target.first.hitTestable(), findsOneWidget);
        await t.tap(target.first);
        await wait();
      }

      await go(NavPage.course);
      expect(
          t.widget<CourseDayHeader>(find.byType(CourseDayHeader)).isCurrentWeek,
          isTrue);
      await press(find.byKey(const ValueKey('course-week-picker')));
      expect(find.text('选择周数'), findsOneWidget);
      expect(find.text('调整'), findsOneWidget);
      expect(find.text('第12周').last.hitTestable(), findsOneWidget);
      expect(find.text('第13周').hitTestable(), findsOneWidget);
      await press(find.text('第13周').last);
      expect(find.text('第13周'), findsOneWidget);
      expect(find.textContaining('当天 '), findsOneWidget);
      expect(
          t.widget<CourseDayHeader>(find.byType(CourseDayHeader)).isCurrentWeek,
          isFalse);
      expect(
          t
              .widget<CourseWeekGrid>(
                  find.byType(CourseWeekGrid).hitTestable().first)
              .isCurrentWeek,
          isFalse);
      await go(NavPage.user);
      final top = find.byKey(const ValueKey('profile-settings'));
      expect(top, findsOneWidget);
      final ordered = [
        '我的信息',
        '宿舍',
        '导航',
        '极简模式',
        '桌面小组件',
        '邀请同学',
        '关于',
        '版本号',
        'QQ内测交流群',
        '再看一遍快速开始',
        '设置'
      ];
      var y = t.getCenter(top).dy;
      for (final title in ordered) {
        final row = find.text(title);
        expect(row, findsWidgets, reason: title);
        final current = t.getCenter(row.first).dy;
        expect(current, greaterThan(y), reason: title);
        y = current;
      }
      for (final item in ['成绩查询', '考试安排', '校园卡', '菜鸟驿站', '一卡通余额', '电费余额']) {
        expect(find.text(item), findsNothing);
      }
      await press(top);
      expect(find.byType(SettingsPage), findsOneWidget);
      await t.pageBack();
      await wait();
      await press(find.text('设置').last);
      expect(find.byType(SettingsPage), findsOneWidget);
      await t.pageBack();
      await wait();
      await press(find.text('极简模式'));
      expect(NavPrefs.visible.toSet(), {NavPage.course, NavPage.user});
      await press(find.text('极简模式'));
      expect(NavPrefs.visible, original);
      await press(find.byTooltip('隐藏个人信息'));
      await go(NavPage.service);
      expect(find.text(dorm.display), findsNothing);
      await go(NavPage.user);
      await press(find.byTooltip('显示个人信息'));
      await go(NavPage.service);
      expect(find.text(dorm.display), findsOneWidget);
      await go(NavPage.home);
      final summary = find.byKey(const ValueKey('home-course-summary'));
      expect(summary, findsOneWidget);
      await HomePrefs.setShown(HomePrefs.idOverview, false);
      await wait();
      expect(summary, findsNothing);
      await HomePrefs.setShown(HomePrefs.idOverview, true);
      await wait();
      expect(summary, findsOneWidget);

      await go(NavPage.message);
      expect(find.text(note), findsOneWidget);
      await t.longPress(find.text(note));
      await wait();
      await press(find.text('收藏').last);
      await press(find.byTooltip('消息筛选'));
      await press(find.text('收藏').last);
      expect(find.text(note), findsOneWidget);
      await t.enterText(find.byType(TextField).first, '无匹配内容');
      await wait();
      expect(find.text(note), findsNothing);
      await press(find.byTooltip('清除搜索'));
      expect(find.text(note), findsOneWidget);
      await press(find.text('清除筛选  ×'));
      await press(find.text('教务处').first);
      expect(find.text(note), findsOneWidget);
      expect(await CourseStorage.loadDisplaySettings(), display);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 36));
    }, () => MockClient((_) async => http.Response('offline', 503)));
  });
}
