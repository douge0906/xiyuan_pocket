import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xiyuan_pocket/models/course_model.dart';
import 'package:xiyuan_pocket/pages/tools/course_table_settings_page.dart';
import 'package:xiyuan_pocket/services/course_storage.dart';
import 'package:xiyuan_pocket/services/storage_service.dart';
import 'package:xiyuan_pocket/theme/app_theme.dart';
import 'package:xiyuan_pocket/widgets/course_display_scope.dart';
import 'package:xiyuan_pocket/widgets/course_grid_widgets.dart';
import 'package:xiyuan_pocket/widgets/course_style_preview.dart';
import 'package:xiyuan_pocket/widgets/course_next_outline.dart';

Future<void> _openSettings(
  WidgetTester tester, {
  Size size = const Size(430, 960),
  bool dark = false,
  double scale = 1,
}) async {
  await StorageService.saveGuideSeen('course_export');
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
    builder: (context, child) => MediaQuery(
      data:
          MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
      child: child!,
    ),
    home: CourseTableSettingsPage(
      onAddCourse: () {},
      onEditTime: () {},
      onSyncTodos: () {},
      onClearAll: () {},
    ),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

const _lecture = Course(
  id: 'sample-1',
  name: '电路原理',
  classroom: '综合楼 B302',
  weekday: 3,
  startSlot: 5,
  endSlot: 6,
  weeks: '',
  colorValue: 0xFFD2E5F8,
);

Future<void> _tap(WidgetTester t, Finder item) async {
  await Scrollable.ensureVisible(t.element(item.first), alignment: .5);
  await t.pumpAndSettle();
  await t.tap(item.first);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppTheme.setAiryClassic(true);
    CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
  });
  tearDown(() {
    AppTheme.setAiryClassic(false);
    CourseStorage.applyDisplayToCache(CourseStorage.defaultDisplaySettings());
  });

  test('轻盈紫沿用旧的便携外观格式，局部不带背景，完整方案仅含 37 个外观选项', () {
    expect(AiryCoursePreset.cards.patch().keys.toSet(), {
      'blockRadius',
      'blockMargin',
      'blockPad',
      'blockBorderWidth',
      'blockOpacity'
    });
    final full = AiryCoursePreset.full.patch(includeBackground: true);
    expect(full.keys.toSet(), CourseStorage.appearanceKeys.toSet());
    expect(CourseStorage.appearanceOfDisplay(full), full);
    expect(
        AiryCoursePreset.full
            .patch()
            .keys
            .toSet()
            .intersection(AiryCoursePreset.background.keys.toSet()),
        isEmpty);
    expect(full['cardFieldOrder'], ['name', 'classroom', 'teacher']);
  });

  testWidgets('下节课用实际起始时间，跳过已开始和跨天课次，不拦截点击', (t) async {
    final day = DateTime(2026, 9, 7);
    final first = CourseBlock.fromJson({'time': '08:15\n09:00'}).startOn(day)!;
    final second = CourseBlock.fromJson({'time': '10:05\n10:50'}).startOn(day)!;
    final tomorrow = first.add(const Duration(days: 1));
    final starts = [second, tomorrow, first];
    expect(CourseBlock.fromJson({'time': '24:61'}).startOn(day), isNull);
    expect(CourseNextOutline.upcoming(starts, day), first);
    expect(CourseNextOutline.upcoming(starts, first), second);
    expect(CourseNextOutline.upcoming(starts, second), isNull);
    var count = 0;
    var current = first.subtract(const Duration(seconds: 1));
    await t.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Stack(fit: StackFit.expand, children: [
          GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: () => count++),
          CourseNextOutline(cells: {
            first: const Rect.fromLTWH(0, 0, 100, 100),
            second: null,
            tomorrow: const Rect.fromLTWH(50, 0, 100, 100),
          }, radius: 6, now: () => current)
        ])));
    final marker = find.byKey(const ValueKey('next-course-outline'));
    expect(marker, findsOneWidget);
    await t.tapAt(const Offset(20, 20));
    expect(count, 1);
    current = first;
    await t.pump(const Duration(seconds: 1));
    expect(marker, findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('两份整周预览对星期、背景、课程字段分别取值，不改变当前课表缓存', (t) async {
    final revision = CourseStorage.bgRevision.value;
    final source = CourseStorage.display;
    Widget side(String label, bool dark) => Expanded(
            child: CourseDisplayScope(
          key: ValueKey(label),
          display: CourseDisplay.fromMap({
            'backgroundColor': dark ? 0xff141424 : 0xffffffff,
            'todayLast': dark,
            'showNameOnCard': !dark,
            'showClassroomOnCard': true,
            'weekCount': 20,
            'blockRadius': dark ? 9 : 4,
          }),
          child: CourseStylePreview(
            courses: const [_lecture],
            week: 3,
            monday: DateTime(2026, 11, 16),
            todayWeekday: 3,
            fullWeek: true,
            maxHeight: 560,
          ),
        ));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body:
                Row(children: [side('original', false), side('new', true)]))));
    await t.pumpAndSettle();
    final grids = find.byType(CourseWeekGrid);
    expect(grids, findsNWidgets(2));
    final left = CourseDisplayScope.of(t.element(grids.first));
    final right = CourseDisplayScope.of(t.element(grids.last));
    expect(left.weekdayAt(0, 3), 1);
    expect(right.weekdayAt(0, 3), 4);
    expect(right.weekOfColumn(3, 5, 3), 2);
    expect(left.backgroundColor, 0xffffffff);
    expect(right.backgroundColor, 0xff141424);
    expect(find.descendant(of: grids.first, matching: find.text('电路原理')),
        findsOneWidget);
    expect(find.descendant(of: grids.last, matching: find.text('电路原理')),
        findsNothing);
    expect(CourseStorage.bgRevision.value, revision);
    expect(source.backgroundColor, isNull);
    expect(source.blockRadius, 6);
  });

  testWidgets('保留照片和单表绑定，只将五个卡片参数应用到当前课表', (t) async {
    final id =
        await CourseStorage.createTable(name: '本学期', courses: [_lecture]);
    final other = await CourseStorage.createTable(name: '另一份');
    await CourseStorage.switchTable(id);
    final presets = {
      '原外观': <String, dynamic>{
        'backgroundImage': 'sample-photo.jpg',
        'cardPriority': 'classroom',
        'showTeacherOnCard': false,
        'blockRadius': 4.0,
        'todayLast': true,
      }
    };
    await CourseStorage.saveAppearancePresets(presets);
    await CourseStorage.saveTableAppearance(id, '原外观',
        overrides: {'blockPad': 3.5, 'rowHeight': 71.0});
    final previous = await CourseStorage.loadDisplayForTable(id);
    final otherBefore = await CourseStorage.loadDisplayForTable(other);
    await _openSettings(t);
    await _tap(t, find.text('方案'));
    await _tap(t, find.text('仅改卡片'));
    expect(find.text('应用到本表'), findsOneWidget);
    expect(await CourseStorage.loadDisplayForTable(id), previous);
    await _tap(t, find.text('应用到本表'));
    final applied = await CourseStorage.loadDisplayForTable(id);
    expect(applied, {...previous, ...AiryCoursePreset.cards.patch()});
    final binding = await CourseStorage.loadTableAppearance(id);
    expect(binding.name, '原外观');
    expect(binding.overrides.keys.toSet(),
        {'rowHeight', ...AiryCoursePreset.cards.patch().keys});
    expect(await CourseStorage.loadAppearancePresets(), presets);
    expect(await CourseStorage.loadDisplayForTable(other), otherBefore);
    expect(
        (await CourseStorage.loadActiveSnapshot()).courses.single.name, '电路原理');
  });

  testWidgets('320 大字深色，整表对照与切换背景不改当前显示、取消不落盘', (t) async {
    final id =
        await CourseStorage.createTable(name: '课表一', courses: [_lecture]);
    await CourseStorage.switchTable(id);
    await CourseStorage.saveDisplaySettings({
      ...await CourseStorage.loadDisplaySettings(),
      'backgroundColor': 0xffabcdef,
      'gradientEnd': 0xffbbddff,
      'blockRadius': 18.0,
      'rowHeight': 80.0,
    });
    final original = await CourseStorage.loadDisplayForTable(id);
    await _openSettings(t, size: const Size(320, 640), dark: true, scale: 1.4);
    final revision = CourseStorage.bgRevision.value;
    await _tap(t, find.text('方案'));
    await _tap(t, find.text('完整外观'));
    final grid = find.byType(CourseWeekGrid);
    CourseDisplay values() => CourseDisplayScope.of(t.element(grid.last));
    expect(values().backgroundColor, 0xffabcdef);
    expect(values().blockRadius, 9);
    await _tap(t, find.byKey(const ValueKey('airy-course-background')));
    expect(values().backgroundColor, 0xfff8f7ff);
    await _tap(t, find.byTooltip('整表对照'));
    expect(t.widget<CourseWeekGrid>(grid.last).blocks.length, 12);
    await _tap(t, find.text('调整前'));
    expect(values().blockRadius, 18);
    expect(values().backgroundColor, 0xffabcdef);
    await _tap(t, find.text('调整后'));
    expect(values().blockRadius, 9);
    expect(values().backgroundColor, 0xfff8f7ff);
    expect(CourseStorage.blockRadiusCache, 18);
    expect(CourseStorage.bgRevision.value, revision);
    await _tap(t, find.byTooltip('关闭'));
    await _tap(t, find.byKey(const ValueKey('airy-course-background')));
    expect(values().gradientEnd, 0xffbbddff);
    await _tap(t, find.text('取消预览'));
    expect(CourseStorage.bgRevision.value, revision);
    expect(await CourseStorage.loadDisplayForTable(id), original);
    expect((await CourseStorage.loadTableAppearance(id)).overrides, isEmpty);
    expect(await CourseStorage.loadAppearancePresets(), isEmpty);
  });

  testWidgets('单独调整圆角也能先预览，返回后不保存，老经典仍沿用原流程', (t) async {
    final before = await CourseStorage.loadDisplaySettings();
    await _openSettings(t);
    await _tap(t, find.text('课程卡'));
    final slider = find.byType(Slider).first;
    await t.ensureVisible(slider);
    await t.pumpAndSettle();
    await t.tapAt(t.getCenter(slider));
    await t.pumpAndSettle();
    expect(find.text('取消预览'), findsOneWidget);
    expect(CourseStorage.blockRadiusCache, before['blockRadius']);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpAndSettle();
    expect(await CourseStorage.loadDisplaySettings(), before);
    AppTheme.setAiryClassic(false);
    await _openSettings(t);
    await _tap(t, find.text('方案'));
    expect(find.text('仅改卡片'), findsNothing);
    expect(find.byTooltip('整表对照'), findsNothing);
    for (final name in ['日常', '易读', 'wakeup']) {
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('完整方案显式替换本表背景，保留其他课表、开学日和学期长度', (t) async {
    final id =
        await CourseStorage.createTable(name: '第一份', courses: [_lecture]);
    final other = await CourseStorage.createTable(name: '第二份');
    await CourseStorage.switchTable(id);
    await CourseStorage.saveSemesterStart(DateTime(2026, 9, 7));
    await CourseStorage.saveDisplaySettings({
      ...await CourseStorage.loadDisplaySettings(),
      'weekCount': 21,
      'autoUpdateOnLaunch': false,
      'backgroundImage': 'demo-cover.png',
      'backgroundColor': null,
      'cardFieldOrder': ['teacher', 'name', 'classroom'],
    });
    final oldGlobal = await CourseStorage.loadDisplaySettings();
    final before = await CourseStorage.loadActiveSnapshot();
    await _openSettings(t);
    await _tap(t, find.text('方案'));
    await _tap(t, find.text('完整外观'));
    final day = find.byType(CourseWeekGrid);
    expect(CourseDisplayScope.of(t.element(day.last)).backgroundImage,
        'demo-cover.png');
    await _tap(t, find.byKey(const ValueKey('airy-course-background')));
    await _tap(t, find.text('应用到本表'));
    final display = await CourseStorage.loadDisplayForTable(id);
    expect(CourseStorage.appearanceOfDisplay(display),
        AiryCoursePreset.full.patch(includeBackground: true));
    expect(display['backgroundImage'], isEmpty);
    expect(display['weekCount'], 21);
    expect(display['autoUpdateOnLaunch'], isFalse);
    expect(await CourseStorage.loadDisplayForTable(other), oldGlobal);
    expect(await CourseStorage.loadDisplaySettings(), oldGlobal);
    final after = await CourseStorage.loadActiveSnapshot();
    expect(after.semesterStart, before.semesterStart);
    expect(after.courses.single.toJson(), before.courses.single.toJson());
  });

  testWidgets('仅改卡片明确选全局后只同步五项，绑定和照片都不替换', (t) async {
    final id = await CourseStorage.createTable(name: '本表', courses: [_lecture]);
    final other = await CourseStorage.createTable(name: '另一份');
    await CourseStorage.switchTable(id);
    final preset = <String, dynamic>{
      'backgroundImage': 'local-demo.png',
      'blockRadius': 19.0,
      'showTeacherOnCard': false
    };
    await CourseStorage.saveAppearancePresets({'我的方案': preset});
    await CourseStorage.saveTableAppearance(id, '我的方案',
        overrides: {'rowHeight': 79.0});
    final previous = await CourseStorage.loadDisplayForTable(id);
    final oldGlobal = await CourseStorage.loadDisplaySettings();
    await _openSettings(t);
    await _tap(t, find.text('方案'));
    await _tap(t, find.text('仅改卡片'));
    await _tap(t, find.text('仅用于这份课表'));
    expect(find.text('同步修改全局和本表'), findsOneWidget);
    await _tap(t, find.text('应用到全局'));
    expect(await CourseStorage.loadDisplayForTable(id),
        {...previous, ...AiryCoursePreset.cards.patch()});
    expect((await CourseStorage.loadTableAppearance(id)).name, '我的方案');
    expect(await CourseStorage.loadDisplayForTable(other),
        {...oldGlobal, ...AiryCoursePreset.cards.patch()});
    expect((await CourseStorage.loadAppearancePresets())['我的方案'], preset);
  });
}
